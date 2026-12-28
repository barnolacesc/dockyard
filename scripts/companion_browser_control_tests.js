// Deterministic phone-side checks for identity, freshness and late responses.
// The clock, DOM and network are private to each fixture.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const script = require.resolve('../Resources/Web/browser-control.js');
const { point, validCommand } = require(script);
const id = '11111111-2222-4333-a444-000000000001';
const client = '11111111-2222-4333-a444-000000000002';
const first = '11111111-2222-4333-a444-000000000003';
const second = '11111111-2222-4333-a444-000000000004';
const command = { sessionID: id, sequence: 2, id: first };
const pending = { phase: 'pending', owner: 'agent', clientID: client, code: 'A101BC', command };
const active = {
  phase: 'user', owner: 'user', remaining: 5, seconds: 114, code: pending.code,
  command: { sessionID: id, sequence: 3, id: second }
};

test('control accepts only normalized viewport coordinates and a positive Mac sequence', () => {
  const bounds = { width: 300, height: 200, top: 50, left: 10 };
  assert.deepEqual(point({ clientX: 85, clientY: 150 }, bounds), { x: 0.25, y: 0.5 });
  for (const clientX of [9, 310, NaN, Infinity]) assert.equal(point({ clientX, clientY: 100 }, bounds), null);
  assert.equal(point({ clientX: 120, clientY: 250 }, bounds), null);
  assert.ok(validCommand(command));
  for (const bad of [null, {}, { id: 'secret' }, { sequence: 0 }, { sequence: 1.5 }, { sequence: 2 ** 54 }]) {
    assert.equal(validCommand(bad && Object.keys(bad).length ? { ...command, ...bad } : bad), false);
  }
});

function fixture() {
  let now = 100000, usable = false;
  const nodes = new Map(), calls = [], timers = new Map();
  function get(name) {
    if (!nodes.has(name)) nodes.set(name, {
      addEventListener(event, callback) { this[event] = callback; },
      setAttribute(key, value) { this[key] = value; },
      classList: { remove() {}, toggle() {} }
    });
    return nodes.get(name);
  }
  const ctx = {
    document: { getElementById: name => get(name.slice('browser-'.length)), hidden: false },
    AbortController, Date: { now: () => now },
    setTimeout(fn, ms) { timers.set(fn, now + ms); return fn; },
    clearTimeout(fn) { timers.delete(fn); }
  };
  vm.runInNewContext(fs.readFileSync(script, 'utf8'), ctx);
  const control = ctx.DockyardBrowserControl.create({
    apiFetch: (path, options) => new Promise(resolve => {
      calls.push({ path, options, body: JSON.parse(options.body), resolve });
    }),
    localize: key => key, renderPreview: () => control.render(usable),
    spendFrame() { usable = false; control.render(false); }
  });
  const api = {
    control, calls, get,
    display(phase = 'agent', frame = first) {
      control.display(id, new Headers({
        'X-Dockyard-Browser-Phase': phase, 'X-Dockyard-Browser-Frame': frame, 'X-Dockyard-Browser-Valid-Ms': '15000'
      }), now + 15000);
      usable = true;
      control.render(true);
    },
    advance(ms) {
      now += ms;
      for (const [fn, time] of [...timers]) {
        if (time <= now && timers.delete(fn)) fn();
      }
    },
    async answer(data, index = calls.length - 1, status = 200) {
      calls[index].resolve(Response.json(data, { status }));
      await new Promise(resolve => setImmediate(resolve));
    },
    async approve() {
      api.display();
      get('request').click();
      await api.answer(pending);
      api.advance(2000);
      await api.answer(active);
    }
  };
  return api;
}

test('no control without a current receipt, explicit request, approval and a second capture', async () => {
  const f = fixture();
  f.display();
  f.advance(15000);
  f.get('request').click();
  assert.equal(f.calls.length, 0);
  await f.approve();
  assert.deepEqual(f.calls.map(c => c.body), [{ action: 'request', frameID: first }, { action: 'status' }]);
  assert.equal(f.calls[0].options.headers['X-Dockyard-Browser-Client'], undefined);
  assert.equal(f.calls[1].options.headers['X-Dockyard-Browser-Client'], client);
  f.get('down').click();
  assert.equal(f.calls.length, 2);
  f.display('user', second);
  f.get('down').click();
  f.get('down').click();
  assert.equal(f.calls.length, 3);
  assert.deepEqual(f.calls[2].body, { action: 'scrollDown', frameID: second });
  for (const call of f.calls) {
    assert.equal(call.path, '/api/workstreams/' + id + '/browser-control');
    assert.equal(call.options.redirect, 'error');
    assert.equal(call.options.method, 'POST');
    assert.equal(call.options.headers['X-Dockyard-Control'], '1');
  }
  await f.answer({ reason: 'staleFrame' }, 2, 409);
  assert.match(f.get('control-message').textContent, /expired/);
  assert.ok(f.get('down').disabled);
});

test('a late approval or refresh cannot take back control after leaving the view', async () => {
  const f = fixture();
  f.display();
  f.get('request').click();
  await f.answer(pending);
  f.advance(2000);
  f.control.leave();
  assert.deepEqual(f.calls.at(-1).body, { action: 'handBack', command });
  assert.equal(f.calls.at(-1).options.keepalive, true);
  await f.answer(active, 1);
  f.advance(60000);
  assert.equal(f.calls.length, 3);
  assert.ok(f.get('control').hidden);
  assert.equal(f.control.headers()['X-Dockyard-Browser-Client'], undefined);
});

test('denial and Mac take-back discard the private identity and never replay an operation', async () => {
  for (const reason of ['denied', 'reclaimed', 'disconnected', 'expired', 'changed', 'limit']) {
    const f = fixture();
    await f.approve();
    f.display('user', second);
    f.advance(2000);
    await f.answer({ phase: 'agent', owner: 'agent', reason });
    assert.equal(f.get('owner').textContent, 'Agent in control');
    assert.ok(f.get('return').hidden);
    assert.ok(f.get('control-message').textContent);
    f.get('down').click();
    f.advance(60000);
    assert.equal(f.calls.length, 3);
    assert.equal(f.control.headers()['X-Dockyard-Browser-Client'], undefined);
  }
});
