// Isolated data and lifecycle checks for the Companion preview. No browser or Mac session.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const script = require.resolve('../Resources/Web/browser-preview.js');
const { parseFrame, readResponse } = require(script);
const id = '11111111-2222-4333-a444-000000000001';
const other = '11111111-2222-4333-a444-000000000002';
const start = Date.UTC(2026, 11, 28, 19);
const payload = (now = start) => ({
  source: 'agentChromium', workstreamId: id, port: 44141,
  capturedAt: new Date(now).toISOString(), expiresAt: new Date(now + 30000).toISOString(),
  milestones: ['link', 'opened'], jpeg: '/9j/AA=='
});

test('preview accepts only a bounded, current Chromium frame for the selected workstream', () => {
  const valid = payload();
  const result = parseFrame({ ...valid, title: 'secret', url: 'https://other.invalid/private' }, id, start);
  assert.deepEqual(result, {
    port: 44141, captured: start, expires: start + 30000, milestones: valid.milestones,
    src: 'data:image/jpeg;base64,' + valid.jpeg
  });
  for (const change of [
    { workstreamId: other }, { source: 'wkWebView' }, { source: null }, { reason: 'embeddedOnly' },
    { capturedAt: undefined }, { capturedAt: new Date(start + 6000).toISOString() },
    { expiresAt: new Date(start + 31000).toISOString() }, { expiresAt: 'bad' },
    { port: 0 }, { port: 65536 }, { port: '443?token=secret' },
    { milestones: [] }, { milestones: ['<script>'] }, { milestones: Array(7).fill('link') },
    { jpeg: 'https://other.invalid' }, { jpeg: '/9j/!!!!' }, { jpeg: '/9j/' + 'a'.repeat(524288) }
  ]) assert.equal(parseFrame({ ...valid, ...change }, id, start), null);
  assert.equal(parseFrame(valid, id, start + 30000), null);
  assert.equal(parseFrame(null, id, start), null);
});

test('preview limits declared and streamed response bytes before parsing', async () => {
  assert.deepEqual(await readResponse(Response.json(payload())), payload());
  await assert.rejects(readResponse(new Response('{}', { headers: { 'Content-Length': '600000' } })), RangeError);
  const chunks = new ReadableStream({
    start(controller) {
      controller.enqueue(new Uint8Array(300000));
      controller.enqueue(new Uint8Array(300000));
      controller.close();
    }
  });
  await assert.rejects(readResponse(new Response(chunks)), RangeError);
});

// Exercise the actual controller with deterministic timers and no DOM dependency.
// Image decoding and layout are covered in the mobile Playwright suite.
function fixture() {
  let now = start, clockOffset = 0;
  const timers = new Map(), nodes = new Map(), requests = [];
  function node() {
    return {
      classList: { toggle(name, on) { this[name] = on; } },
      setAttribute(key, value) { this[key] = value; },
      removeAttribute(key) { delete this[key]; },
      replaceChildren(...children) { this.children = children; },
      append(child) { this.children = [child]; },
      addEventListener(event, handler) { this[event] = handler; }
    };
  }
  function get(key) {
    if (!nodes.has(key)) nodes.set(key, node());
    return nodes.get(key);
  }
  const document = { ...node(), documentElement: { lang: 'en' }, getElementById: get, createElement: node };
  const ctx = {
    document, window: node(), AbortController, TextDecoder,
    Image: class { async decode() {} },
    Date: class extends Date { static now() { return now + clockOffset; } },
    performance: { now: () => now - start },
    setTimeout(fn, ms) { timers.set(fn, now + ms); return fn; },
    clearTimeout(fn) { timers.delete(fn); }
  };
  vm.runInNewContext(fs.readFileSync(script, 'utf8'), ctx);
  const preview = ctx.DockyardBrowserPreview.create({
    apiFetch: (path, options) => new Promise(resolve => requests.push({ path, options, resolve })),
    localize: key => key
  });
  preview.connectionChanged(true, false);
  return {
    get, requests, preview, document,
    open: (key = id) => preview.show({ id: key, name: 'Workstream' }),
    adjustClock(ms) { clockOffset += ms; },
    async answer(data = payload(now), index = requests.length - 1, status = 200) {
      requests[index].resolve(Response.json(data, { status }));
      await new Promise(resolve => setImmediate(resolve));
    },
    advance(ms) {
      now += ms;
      for (const [fn, time] of [...timers]) {
        if (time <= now && timers.delete(fn)) fn();
      }
    }
  };
}

test('capture is explicit, deduplicated and never polled, with a stale warning and hard expiry', async () => {
  const f = fixture();
  assert.equal(f.requests.length, 0);
  f.open();
  f.open();
  f.get('browser-refresh').click();
  assert.equal(f.requests.length, 1);
  const { path, options } = f.requests[0];
  assert.equal(path, '/api/workstreams/' + id + '/browser-preview');
  assert.equal(options.headers['X-Dockyard-Preview'], '1');
  assert.equal(options.cache, 'no-store');
  assert.equal(options.redirect, 'error');
  await f.answer();
  assert.equal(f.get('browser-frame').hidden, false);
  assert.equal(f.get('browser-milestones').children.length, 2);
  assert.equal(f.get('browser-refresh').disabled, true);
  f.advance(3000);
  assert.equal(f.get('browser-refresh').disabled, false);
  f.advance(12000);
  assert.equal(f.get('browser-frame').classList['is-stale'], true);
  f.advance(15000);
  assert.equal(f.get('browser-image').src, undefined);
  assert.equal(f.get('browser-history').hidden, true);
  assert.match(f.get('browser-message').textContent, /expired/);
  assert.equal(f.requests.length, 1);
});

test('moving the phone clock back cannot extend a screenshot or the refresh cooldown', async () => {
  const f = fixture();
  f.open();
  await f.answer();
  f.adjustClock(-3600000);
  f.advance(3000);
  assert.equal(f.get('browser-refresh').disabled, false);
  f.advance(12000);
  assert.equal(f.get('browser-frame').classList['is-stale'], true);
  f.advance(15000);
  assert.equal(f.get('browser-image').src, undefined);
  assert.equal(f.requests.length, 1);
});

test('reconnect preserves a stale warning and requires a tap, while backgrounding erases the frame', async () => {
  const f = fixture();
  f.open();
  await f.answer();
  f.preview.connectionChanged(false, false);
  assert.equal(f.get('browser-frame').classList['is-stale'], true);
  f.advance(3500);
  assert.equal(f.get('browser-refresh').disabled, true);
  f.preview.connectionChanged(true, false);
  assert.match(f.get('browser-message').textContent, /Reconnected/);
  assert.equal(f.requests.length, 1);
  f.get('browser-refresh').click();
  await f.answer();
  assert.equal(f.get('browser-frame').classList['is-stale'], false);
  f.document.hidden = true;
  f.document.visibilitychange();
  assert.equal(f.get('browser-image').src, undefined);
  f.document.hidden = false;
  f.document.visibilitychange();
  assert.equal(f.requests.length, 2);
  assert.match(f.get('browser-message').textContent, /paused/);
});

test('timed out, revoked and out-of-order task requests cannot publish pixels', async () => {
  const f = fixture();
  f.open();
  f.advance(8000);
  assert.equal(f.requests[0].options.signal.aborted, true);
  assert.match(f.get('browser-message').textContent, /timed out/);
  f.get('browser-refresh').click();
  f.preview.show(null);
  assert.equal(f.requests[1].options.signal.aborted, true);
  f.advance(3000);
  f.open(other);
  await f.answer(payload(start), 0);
  await f.answer(payload(start), 1);
  assert.equal(f.get('browser-image').src, undefined);
  await f.answer({ ...payload(start + 11000), workstreamId: other });
  assert.equal(f.get('browser-frame').hidden, false);
  f.preview.connectionChanged(false, true);
  assert.equal(f.get('browser-image').src, undefined);
  assert.equal(f.get('browser-milestones').children.length, 0);
});

test('server cooldown and missing sources never trigger automatic retries or reuse a previous tab', async () => {
  const f = fixture();
  f.open();
  await f.answer();
  f.advance(3000);
  f.get('browser-refresh').click();
  await f.answer({ reason: 'busy' }, 1, 429);
  assert.equal(f.get('browser-refresh').disabled, true);
  f.advance(3000);
  assert.equal(f.requests.length, 2);
  f.get('browser-refresh').click();
  await f.answer({ reason: 'embeddedOnly', jpeg: payload().jpeg });
  assert.equal(f.get('browser-image').src, undefined);
  assert.match(f.get('browser-message').textContent, /private Browser/);
});
