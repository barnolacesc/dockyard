#!/usr/bin/env node
// Optional browser regression tests. No running Mac agent or token required.
// From the repository root, keep the test dependencies in the ignored build directory:
//   npm install --prefix build/companion-tests --no-save --no-package-lock playwright
//   export NODE_PATH="$PWD/build/companion-tests/node_modules"
//   export PLAYWRIGHT_BROWSERS_PATH="$PWD/build/companion-tests/browsers"
//   "$NODE_PATH/.bin/playwright" install webkit chromium
//   node --test scripts/test_companion_mobile.js
//   COMPANION_BROWSER=chromium node --test scripts/test_companion_mobile.js
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { fixtureHTML, mobileStrings, profiles } = require('./companion_fixture');
const { worksheetHTML } = require('./companion_mobile_lab');

const web = path.resolve(__dirname, '../Resources/Web');
const id = '11111111-2222-4333-a444-000000000001';
const secondId = '11111111-2222-4333-a444-000000000002';
const browserName = process.env.COMPANION_BROWSER || 'webkit';
let playwright;
try {
  playwright = require('playwright');
} catch (error) {
  if (error.code !== 'MODULE_NOT_FOUND') throw error;
}

// Intercept all requests, including the socket. Inputs can only reach the
// in-memory fixture, even if a real Dockyard server is running on this Mac.
async function mobilePage(browser) {
  const page = await browser.newPage({
    ...playwright.devices['iPhone 15'],
    viewport: { width: 393, height: 852 },
    reducedMotion: 'reduce',
    serviceWorkers: 'block'
  });
  page.setDefaultTimeout(10000);
  const fixture = {
    errors: [], inputs: [], interrupts: 0, joins: [], inFlight: 0, maxInFlight: 0,
    output: Array.from({ length: 60 }, (_, n) => 'Line ' + n + ' · ' + 'x'.repeat(64)).join('\n'),
    status: {
      projects: [{
        id: '11111111-2222-4333-a444-000000000010', name: 'Project',
        workstreams: [id, secondId].map((key, index) => ({
          id: key, name: index ? 'Another task' : 'A mobile task', codingCLI: 'codex',
          agentState: 'working', agentStateUpdatedAt: new Date(Date.now() - index * 60000).toISOString(), tmuxActive: true
        }))
      }]
    }
  };
  await page.addInitScript(() => {
    // Never open a microphone or contact a speech recognition service.
    window.SpeechRecognition = class {
      start() { window.currentDictation = this; }
      abort() { this.aborted = true; }
      stop() { this.onend(); }
      transcribe(transcript) {
        this.onresult({ resultIndex: 0, results: [{ isFinal: true, 0: { transcript } }] });
      }
    };
  });
  page.on('pageerror', err => fixture.errors.push(err.message));
  await page.routeWebSocket('**/ws*', () => {});
  await page.route('**/*', async route => {
    const request = route.request();
    const url = new URL(request.url());
    const resource = url.pathname;
    if (['/', '/app.js', '/continuity.js', '/app.css', '/browser-preview.js', '/browser-preview.css',
      '/browser-control.js', '/browser-control.css'].includes(resource)) {
      const file = resource === '/' ? 'index.html' : resource.slice(1);
      return route.fulfill({ path: path.join(web, file) });
    }
    if (resource === '/api/status') return route.fulfill({ json: fixture.status });
    if (resource.endsWith('/activity')) {
      return route.fulfill({ json: { tmuxActive: true, lines: fixture.output.split('\n') } });
    }
    if (resource.endsWith('/terminal')) {
      const joined = url.searchParams.get('join') === '1';
      fixture.joins.push(joined);
      const text = resource.includes(secondId) ? 'Other task' : fixture.output + (joined ? '\nJoined' : '\nRaw');
      return route.fulfill({ body: text, contentType: 'text/plain; charset=utf-8' });
    }
    if (resource.endsWith('/input')) {
      fixture.inputs.push(request.postDataJSON());
      fixture.maxInFlight = Math.max(fixture.maxInFlight, ++fixture.inFlight);
      await delay(fixture.inputDelay || 0);
      --fixture.inFlight;
      if (fixture.inputFailed) return route.fulfill({ status: 409, json: { delivered: false } });
      return route.fulfill({ json: { delivered: true } });
    }
    if (resource.endsWith('/interrupt')) {
      ++fixture.interrupts;
      return route.fulfill({ json: { delivered: true } });
    }
    if (resource === '/api/quick-prompts') {
      const result = request.postDataJSON();
      fixture.status.quickPrompts = result.prompts;
      return route.fulfill({ json: result });
    }
    return route.fulfill({ status: 404 });
  });
  await page.goto('http://companion.test/');
  await page.addStyleTag({ content: ':root { --safe-top: 59px; --safe-bottom: 34px; }' });
  await page.waitForSelector('.inbox-card');
  return { page, fixture };
}

const mobileTest = (title, run) => test(title, {
  skip: playwright ? false : 'Optional Playwright installation required'
}, async t => {
  const browser = await playwright[browserName].launch();
  t.after(() => browser.close());
  const { page, fixture } = await mobilePage(browser);
  await run(page, fixture);
  assert.deepEqual(fixture.errors, []);
});

mobileTest('#296 loading, failed first contact, empty inbox and lost connection are distinct', async (page, fixture) => {
  let release;
  const pending = new Promise(resolve => { release = resolve; });
  let response = { status: 503 };
  await page.route('**/api/status', async route => {
    await pending;
    await route.fulfill(response);
  });
  await page.reload({ waitUntil: 'domcontentloaded' });
  assert.ok(await page.isVisible('#home-startup'));
  assert.ok(await page.isHidden('#home-empty-state'));
  assert.ok(await page.isHidden('#home-new-ws-btn'));
  assert.ok(await page.isHidden('#connection-banner'));
  assert.equal(await page.getAttribute('#inbox-panel', 'aria-busy'), 'true');
  release();
  await page.waitForSelector('#connection-banner');
  assert.match(await page.innerText('#connection-banner-text'), /Cannot reach/);
  assert.ok(await page.isHidden('#home-empty-state'));
  assert.equal(await page.getAttribute('#inbox-panel', 'aria-busy'), 'false');
  await page.tap('#connection-help-btn');
  await page.waitForSelector('#connection-modal details[open] summary:focus');
  const guide = await page.innerText('#connection-modal details');
  for (const term of ['Local Wi-Fi', 'Tailscale', 'tailnet', 'Custom Base URL', 'HTTPS', '/ws', 'QR code']) {
    assert.ok(guide.includes(term), term);
  }
  await page.keyboard.press('Escape');
  await page.waitForSelector('#connection-help-btn:focus');
  // Pause automatic polling so only the manual reconnect can consume the next response.
  await page.evaluate(() => window.dispatchEvent(new Event('offline')));
  response = { json: { projects: [] } };
  await page.tap('#btn-reconnect');
  await page.waitForSelector('#home-empty-state');
  assert.match(await page.innerText('#empty-state-title'), /No projects/);
  assert.ok(await page.isHidden('#connection-banner'));
  response = { json: fixture.status };
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await page.waitForSelector('.inbox-card');
  // A malformed proxy response must not be interpreted as an empty Mac.
  response = { json: { error: 'unavailable' } };
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await page.waitForSelector('#connection-banner');
  assert.match(await page.innerText('#connection-banner-text'), /Last confirmed/);
  assert.equal(await page.locator('.inbox-card').count(), 2);
  assert.ok(await page.isHidden('#home-empty-state'));
});

mobileTest('#296 Catalan pairing handles expiry, rate limits and recovery without showing proxy errors', async (page, fixture) => {
  let attempts = 0;
  await page.addInitScript(strings => { window.DOCKYARD_STRINGS = strings; }, mobileStrings('ca'));
  await page.route('**/api/status', route => route.fulfill(attempts < 3
    ? { status: 401 } : { json: fixture.status }));
  await page.route('**/api/pair', route => {
    attempts++;
    if (attempts === 1) return route.fulfill({ status: 401, json: { reason: 'invalid_code', error: 'ignored' } });
    if (attempts === 2) return route.fulfill({ status: 429, headers: { 'Retry-After': '12' }, json: { error: 'ignored' } });
    return route.fulfill({ json: { ok: true, token: 'fixture' } });
  });
  await page.reload();
  await page.waitForSelector('#pair-code-input:focus');
  assert.match(await page.innerText('#pair-instructions'), /Vincula el telèfon/);
  assert.equal(await page.innerText('#token-modal .connection-help summary'), 'Ajuda de connexió');
  await page.keyboard.press('Escape');
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await page.waitForSelector('#btn-reconnect');
  await page.tap('#btn-reconnect');
  await page.fill('#pair-code-input', '123');
  await page.tap('#pair-code-submit-btn');
  assert.equal(attempts, 0);
  assert.equal(await page.getAttribute('#pair-code-input', 'aria-invalid'), 'true');
  assert.match(await page.getAttribute('#pair-code-input', 'aria-describedby'), /pair-error/);
  for (const [digits, expected] of [['123456', 'caducat'], ['654321', '12 s']]) {
    await page.fill('#pair-code-input', digits);
    await page.waitForFunction(text => document.querySelector('#pair-error').textContent.includes(text), expected);
    assert.doesNotMatch(await page.innerText('#pair-error'), /ignored/);
    assert.equal(await page.getAttribute('#pair-error', 'role'), 'alert');
  }
  await page.fill('#pair-code-input', '111222');
  await page.waitForSelector('.inbox-card');
  assert.equal(await page.getByRole('heading', { level: 2, name: 'Treballant 2', exact: true }).count(), 1);
  assert.equal(attempts, 3);
  assert.ok(await page.isHidden('#token-modal'));
  assert.equal(await page.inputValue('#pair-code-input'), '');
  assert.equal(await page.evaluate(() => localStorage.getItem('dockyard_token')), 'fixture');
});

mobileTest('#296 keyboard and reduced motion work in nested connection dialogs on a short phone', async page => {
  await page.setViewportSize({ width: 320, height: 480 });
  await page.tap('#connection-pill');
  await page.waitForSelector('#connection-refresh-btn:focus');
  await page.keyboard.press('Tab');
  await page.waitForSelector('#connection-close-btn:focus');
  await page.keyboard.press('Shift+Tab');
  await page.waitForSelector('#connection-refresh-btn:focus');
  await page.tap('#connection-token-btn');
  await page.waitForSelector('#pair-code-input:focus');
  await page.focus('#connection-close-btn');
  assert.ok(await page.isVisible('#pair-code-input:focus'));
  await page.tap('#token-modal .connection-help summary');
  await page.tap('#token-fallback-details summary');
  const layout = await page.locator('#token-modal').evaluate(dialog => {
    const body = dialog.querySelector('.modal-body');
    const card = dialog.querySelector('.modal-card');
    return {
      scrolls: body.scrollHeight > body.clientHeight, fits: body.scrollWidth <= body.clientWidth,
      safeBottom: card.getBoundingClientRect().bottom <= innerHeight - 34,
      targets: [...dialog.querySelectorAll('summary, input, button')].every(node =>
        node.offsetHeight >= 44 && node.offsetWidth >= 44),
      animation: getComputedStyle(card).animationName,
      transition: getComputedStyle(dialog.querySelector('summary')).transitionDuration
    };
  });
  assert.deepEqual(layout, { scrolls: true, fits: true, safeBottom: true, targets: true, animation: 'none', transition: '0s' });
  await page.locator('#token-form button').focus();
  await page.keyboard.press('Tab');
  await page.waitForSelector('#token-close-btn:focus');
  await page.keyboard.press('Escape');
  await page.waitForSelector('#connection-token-btn:focus');
  await page.keyboard.press('Escape');
  await page.waitForSelector('#connection-pill:focus');
});

mobileTest('#296 pinch geometry is left to the browser and never mistaken for a keyboard', async page => {
  const result = await page.evaluate(async () => {
    const app = document.getElementById('app');
    const bounds = () => [app.style.height, app.style.top, app.classList.contains('keyboard-visible')];
    const before = bounds();
    Object.defineProperties(visualViewport, {
      scale: { configurable: true, value: 2 },
      height: { configurable: true, value: innerHeight / 2 },
      offsetTop: { configurable: true, value: 135 }
    });
    visualViewport.dispatchEvent(new Event('resize'));
    visualViewport.dispatchEvent(new Event('scroll'));
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    return { before, after: bounds(), viewport: document.querySelector('meta[name=viewport]').content };
  });
  assert.deepEqual(result.after, result.before);
  assert.doesNotMatch(result.viewport, /maximum-scale|user-scalable/);
});

mobileTest('#296 a rejected fallback token stays masked and cannot replace a working credential', async page => {
  await page.goto('http://companion.test/?keep=1&token=original#inbox');
  await page.waitForSelector('.inbox-card');
  assert.equal(page.url(), 'http://companion.test/?keep=1#inbox');
  await page.locator('.inbox-card').first().tap();
  await page.waitForSelector('#back-inbox-btn');
  await page.tap('#back-inbox-btn');
  await page.waitForSelector('.inbox-card');
  assert.equal(page.url(), 'http://companion.test/?keep=1#inbox');
  await page.tap('#connection-pill');
  await page.tap('#connection-token-btn');
  await page.tap('#token-fallback-details summary');
  assert.equal(await page.getAttribute('#token-input', 'type'), 'password');
  assert.equal(await page.inputValue('#token-input'), '');
  await page.route('**/api/status', route => route.fulfill({ status: 401 }));
  await page.fill('#token-input', 'invalid');
  await page.tap('#token-form button');
  await page.waitForSelector('#token-error');
  assert.match(await page.innerText('#token-error'), /current token/);
  assert.equal(await page.getAttribute('#token-input', 'aria-invalid'), 'true');
  assert.equal(await page.evaluate(() => localStorage.getItem('dockyard_token')), 'original');
  assert.ok(await page.isHidden('#pair-error'));
  await page.keyboard.press('Escape');
  assert.equal(await page.inputValue('#token-input'), '');
});

mobileTest('#296 old QR parameters cannot supersede a server-confirmed token on reload', async page => {
  await page.addInitScript(() => {
    if (location.search) window.DOCKYARD_AUTH_TOKEN = 'confirmed';
  });
  const request = page.waitForRequest('**/api/status');
  await page.goto('http://companion.test/?token=old#task/' + id);
  await page.waitForSelector('#view-task');
  assert.equal(await (await request).headerValue('authorization'), 'Bearer confirmed');
  assert.equal(page.url(), 'http://companion.test/#task/' + id);
  const [reloaded] = await Promise.all([page.waitForRequest('**/api/status'), page.reload()]);
  assert.equal(await reloaded.headerValue('authorization'), 'Bearer confirmed');
});

mobileTest('#296 a pairing interruption restores form, drawer action and opener independently', async page => {
  await page.tap('#menu-btn');
  await page.tap('.add-ws-btn');
  await page.waitForSelector('#ws-name-input:focus');
  await page.fill('#ws-name-input', 'fixture-name');
  await page.route('**/api/status', route => route.fulfill({ status: 401 }));
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await page.waitForSelector('#pair-code-input:focus');
  for (const selector of ['#ws-name-input', '.add-ws-btn', '#menu-btn']) {
    await page.keyboard.press('Escape');
    await page.waitForSelector(selector + ':focus');
  }
  assert.equal(await page.inputValue('#ws-name-input'), 'fixture-name');
  assert.ok(await page.isHidden('#token-modal'));
});

mobileTest('#296 accessible headings include the section count and the current project', async (page, fixture) => {
  const heading = (level, name) => page.getByRole('heading', { level, name, exact: true });
  assert.equal(await heading(2, 'Working 2').count(), 1);
  fixture.status.projects[0].workstreams[1].agentState = 'idle';
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await heading(2, 'Working 1').waitFor();
  await page.locator('.inbox-card').filter({ hasText: 'A mobile task' }).tap();
  await heading(1, 'A mobile task Project').waitFor();
  assert.equal(await page.getByRole('heading', { level: 1 }).count(), 1);
  assert.equal(await page.getByRole('button', { name: /Back to inbox/ }).count(), 1);
});

mobileTest('#296 arrow keys select tabs and changed snapshots preserve the focused action', async (page, fixture) => {
  await page.locator('[data-filter=all]').focus();
  await page.keyboard.press('ArrowRight');
  assert.ok(await page.isVisible('[data-filter=needs_you][aria-selected=true]:focus'));
  assert.equal(await page.getAttribute('[data-filter=all]', 'tabindex'), '-1');
  await page.keyboard.press('Tab');
  await page.waitForSelector('#inbox-panel:focus');
  assert.equal(await page.getAttribute('#inbox-panel', 'aria-labelledby'), 'filter-needs-you');
  assert.match(await page.innerText('#inbox-panel'), /Nothing needs you/);
  await page.keyboard.press('Shift+Tab');
  await page.keyboard.press('Home');
  assert.equal(await page.getAttribute('#inbox-panel', 'tabindex'), '-1');
  await page.locator('.inbox-terminal').first().focus();
  fixture.status.projects[0].workstreams[0].agentState = 'idle';
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await page.waitForSelector('.inbox-row.ready .inbox-terminal:focus');
  assert.match(await page.getAttribute('.inbox-terminal:focus', 'aria-label'), /A mobile task/);
  await page.tap('#menu-btn');
  await page.locator('.workstream-card').first().focus();
  fixture.status.projects[0].workstreams[0].name = 'Updated task';
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await page.waitForFunction(() => document.activeElement?.textContent.includes('Updated task'));
  assert.equal(await page.getAttribute('.workstream-card:focus', 'data-id'), id);
});

mobileTest('#296 offline drafting needs an explicit retry and old socket events cannot claim recovery', async (page, fixture) => {
  await page.addInitScript(() => {
    window.WebSocket = class {
      constructor() { window.socket = this; }
      close() { this.onclose?.(); }
    };
  });
  await page.reload();
  await page.locator('.inbox-card').first().tap();
  await page.waitForSelector('.term-line');
  await page.fill('#prompt-input', 'Preserve this draft');
  await page.evaluate(status => {
    window.dispatchEvent(new Event('offline'));
    window.socket.onmessage({ data: JSON.stringify({ ...status, type: 'snapshot' }) });
  }, fixture.status);
  await page.waitForSelector('#connection-banner');
  assert.equal(await page.innerText('#connection-notice'), 'Offline');
  await page.tap('#send-btn');
  await page.waitForSelector('#composer-retry-btn');
  assert.equal(await page.inputValue('#prompt-input'), 'Preserve this draft');
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await page.waitForSelector('#connection-pill.connected');
  assert.equal(await page.innerText('#connection-notice'), 'Connected');
  assert.deepEqual(fixture.inputs, []);
  await page.tap('#composer-retry-btn');
  await page.waitForSelector('#send-btn.delivered');
  assert.equal(fixture.inputs.length, 1);
});

mobileTest('#296 reconnect refreshes a waiting question before the old request finishes', async (page, fixture) => {
  const task = fixture.status.projects[0].workstreams[0];
  task.agentState = 'waiting';
  await page.addInitScript(capturedAt => {
    const fetch = window.fetch.bind(window);
    const preview = summaryLine => new Response(JSON.stringify({ summaryLine, capturedAt }));
    window.fetch = (url, options) => {
      if (!new URL(url, location.origin).pathname.endsWith('/activity')) return fetch(url, options);
      if (window.finishPreview) return Promise.resolve(preview('Current question'));
      // Simulate a response already queued when the old connection closes.
      window.firstSignal = options.signal;
      return new Promise(resolve => { window.finishPreview = () => resolve(preview('Old question')); });
    };
  }, task.agentStateUpdatedAt);
  await page.reload();
  await page.waitForFunction(() => Boolean(window.finishPreview));
  await page.evaluate(() => {
    window.dispatchEvent(new Event('offline'));
    window.dispatchEvent(new Event('online'));
  });
  assert.ok(await page.evaluate(() => window.firstSignal.aborted));
  await page.getByText('Current question').waitFor();
  await page.evaluate(async () => {
    window.finishPreview();
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
  });
  assert.equal(await page.innerText('.inbox-card-preview'), 'Current question');
});

mobileTest('#296 pairing during a reply preserves its draft and reuses the delivery ID only on Retry', async (page, fixture) => {
  let firstId;
  await page.route('**/input', route => {
    firstId = route.request().postDataJSON().clientMessageId;
    return route.fulfill({ status: 401 });
  }, { times: 1 });
  await page.route('**/api/pair', route => route.fulfill({ json: { ok: true, token: 'fixture' } }));
  await page.locator('.inbox-card').first().tap();
  await page.fill('#prompt-input', 'Still drafting');
  await page.tap('#send-btn');
  await page.waitForSelector('#pair-code-input:focus');
  await page.fill('#pair-code-input', '123456');
  await page.waitForSelector('#connection-pill.connected');
  assert.equal(await page.inputValue('#prompt-input'), 'Still drafting');
  assert.deepEqual(fixture.inputs, []);
  await page.tap('#composer-retry-btn');
  await page.waitForSelector('#send-btn.delivered');
  assert.equal(fixture.inputs.length, 1);
  assert.ok(firstId);
  assert.equal(fixture.inputs[0].clientMessageId, firstId);
});

mobileTest('#296 socket snapshots suppress redundant polls without repeating VoiceOver announcements', async (page, fixture) => {
  await page.clock.install();
  await page.addInitScript(() => {
    const fetch = window.fetch.bind(window);
    window.statusRequests = 0;
    window.fetch = (url, options) => {
      if (new URL(url, location.origin).pathname === '/api/status') window.statusRequests++;
      return fetch(url, options);
    };
    window.WebSocket = class {
      constructor() { window.socket = this; }
      close() { this.onclose?.(); }
    };
  });
  await page.reload();
  await page.waitForSelector('.inbox-card');
  const initial = await page.evaluate(status => {
    const notice = document.getElementById('connection-notice');
    window.announcements = 0;
    new MutationObserver(() => window.announcements++).observe(notice, { childList: true });
    const data = JSON.stringify({ ...status, type: 'snapshot' });
    window.socket.onmessage({ data });
    window.socket.onmessage({ data });
    return window.statusRequests;
  }, fixture.status);
  assert.equal(await page.textContent('#connection-text'), 'Live');
  await page.clock.fastForward(2500);
  assert.equal(await page.evaluate(() => window.statusRequests), initial);
  await page.clock.fastForward(4500);
  await page.waitForFunction(() => document.getElementById('connection-text').textContent === 'Connected');
  assert.ok(await page.evaluate(() => window.statusRequests) > initial);
  assert.equal(await page.evaluate(() => window.announcements), 0);
});

mobileTest('#296 a late pairing response cannot close a new dialog or overwrite credentials', async page => {
  await page.evaluate(() => {
    const fetch = window.fetch.bind(window);
    window.fetch = (url, options) => url === '/api/pair'
      ? new Promise(resolve => { window.finishPair = () => resolve(new Response('{"ok":true,"token":"late"}')); })
      : fetch(url, options);
  });
  await page.tap('#connection-pill');
  await page.tap('#connection-token-btn');
  await page.fill('#pair-code-input', '456789');
  await page.waitForSelector('#pair-code-form[aria-busy=true]');
  await page.keyboard.press('Escape');
  await page.tap('#connection-token-btn');
  await page.fill('#pair-code-input', '42');
  await page.evaluate(async () => {
    window.finishPair();
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
  });
  assert.ok(await page.isVisible('#token-modal'));
  assert.equal(await page.inputValue('#pair-code-input'), '42');
  assert.equal(await page.evaluate(() => localStorage.getItem('dockyard_token')), null);
});

mobileTest('#296 the isolated measurement page records painted data and reply confirmation under delay', async (page, fixture) => {
  await page.route('**/lab', route => route.fulfill({
    contentType: 'text/html; charset=utf-8', body: fixtureHTML('degraded')
  }));
  await page.goto('http://companion.test/lab');
  await page.waitForFunction(() => window.companionTimings?.firstUsefulMs > 0);
  await page.locator('.inbox-card').first().tap();
  await page.waitForSelector('.term-line');
  await page.fill('#prompt-input', 'ok');
  await page.tap('#send-btn');
  await page.waitForFunction(() => window.companionTimings?.replyMs > 0);
  const result = await page.evaluate(() => window.companionTimings);
  assert.deepEqual(Object.keys(result), ['firstUsefulMs', 'replyMs']);
  assert.ok(result.firstUsefulMs >= profiles.degraded.rttMs);
  assert.ok(result.replyMs >= profiles.degraded.rttMs);
  assert.equal(await page.textContent('#lab-result'),
    '393 × 852 CSS px\nContent ' + result.firstUsefulMs + ' ms\nReply ' + result.replyMs + ' ms');
  await page.reload();
  await page.evaluate(() => {
    Object.defineProperty(document, 'hidden', { value: true });
    document.dispatchEvent(new Event('visibilitychange'));
    document.dispatchEvent(new Event('visibilitychange'));
  });
  assert.equal(await page.textContent('#lab-result'), 'Run interrupted. Start again.');
  assert.equal(await page.locator('#lab-result').count(), 1);
  assert.equal(await page.evaluate(() => window.companionTimings.invalid), true);
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('#296 the phone worksheet aggregates five valid pairs per profile and discards stale totals', async page => {
  await page.setViewportSize({ width: 320, height: 568 });
  for (const language of ['en', 'ca']) {
    const url = 'http://companion.test/sheet-' + language;
    await page.route(url, route => route.fulfill({
      contentType: 'text/html; charset=utf-8', body: worksheetHTML(language, 'abc1234')
    }));
    await page.goto(url);
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    const sheet = page.locator('[data-profile=degraded]');
    const cells = sheet.locator('input');
    const result = sheet.locator('output');
    const times = [920, 685, 805, 700, 866, 677, 876, 690, 810, 689];
    for (const [i, time] of times.entries()) await cells.nth(i).fill(String(time));
    assert.match(await result.innerText(), /5\/5[\s\S]+805 \/ 866 \/ 920 ms[\s\S]+677 \/ 689 \/ 700 ms/);
    assert.equal(await page.locator('[data-profile=wifi] output').innerText(), '0/5');
    await cells.first().fill('1');
    assert.equal(await cells.first().getAttribute('aria-invalid'), 'true');
    assert.match(await result.innerText(), /^4\/5[\s\S]+600 ms/);
    assert.doesNotMatch(await result.innerText(), /866/);
    await cells.first().fill('');
    assert.equal(await result.innerText(), '4/5');
  }
});

mobileTest('#296 the phone lab can recover from a rejected pairing code in both languages', async (page, fixture) => {
  for (const language of ['en', 'ca']) {
    const url = 'http://companion.test/lab-' + language;
    await page.route(url, route => route.fulfill({
      contentType: 'text/html; charset=utf-8', body: fixtureHTML('wifi', language)
    }));
    await page.goto(url + '#expired');
    await page.waitForSelector('#pair-code-input:focus');
    await page.fill('#pair-code-input', '123');
    await page.tap('#pair-code-submit-btn');
    assert.equal(await page.getAttribute('#pair-code-input', 'aria-invalid'), 'true');
    await page.fill('#pair-code-input', '123456');
    await page.waitForFunction(text => document.querySelector('#pair-error').textContent.includes(text),
      language === 'ca' ? 'caducat' : 'expired');
    assert.equal(await page.getAttribute('#pair-error', 'role'), 'alert');
    await page.fill('#pair-code-input', '654321');
    await page.waitForSelector('.inbox-card');
    assert.ok(await page.isHidden('#token-modal'));
    assert.equal(await page.evaluate(() => window.companionTimings), undefined);
    await page.locator('.inbox-card').first().tap();
    const counter = language === 'ca' ? 'Respostes rebudes · ' : 'Replies received · ';
    const mirror = page.locator('#terminal-mirror');
    await mirror.getByText(counter + '0', { exact: true }).waitFor();
    await page.fill('#prompt-input', 'ok');
    const dropped = await page.evaluate(async () => {
      // Only the in-memory fixture handles this synthetic endpoint.
      const post = () => fetch('/api/fixture/input', { method: 'POST' }).then(() => false, () => true);
      const pending = post();
      window.dispatchEvent(new Event('offline'));
      return Promise.all([pending, post()]);
    });
    assert.deepEqual(dropped, [true, true]);
    await page.tap('#send-btn');
    await page.waitForSelector('#composer-retry-btn');
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    await page.waitForSelector('#connection-pill.connected');
    assert.equal(await page.inputValue('#prompt-input'), 'ok');
    await page.tap('#composer-retry-btn');
    await mirror.getByText(counter + '1', { exact: true }).waitFor();
  }
  assert.deepEqual(fixture.inputs, []);
});

require('./companion_browser_mobile_tests.js')({ mobileTest, id, secondId });
require('./companion_browser_control_mobile_tests.js')({ mobileTest, id });

mobileTest('a task opens its terminal first with recent commands and expandable details one tap away', async (page, fixture) => {
  const commands = ['git log -1', 'printf "<script>literal text</script>"', 'npm test'];
  const detailRequests = [];
  await page.route('**/activity?*', route => {
    const url = new URL(route.request().url());
    detailRequests.push(url.searchParams.get('details'));
    return route.fulfill({ json: {
      tmuxActive: true, capturedAt: new Date().toISOString(), lines: ['Tests passed'],
      recentCommands: url.pathname.includes(secondId) ? [] : commands
    } });
  });
  await page.locator('.inbox-card').first().tap();
  await page.waitForSelector('.term-line');
  assert.equal(await page.getAttribute('#tab-terminal', 'aria-selected'), 'true');
  assert.ok(await page.isHidden('#panel-overview'));
  await page.getByRole('tab', { name: 'Commands' }).tap();
  await page.waitForSelector('#command-list code');
  assert.deepEqual(await page.locator('#command-list code').allTextContents(), commands);
  assert.equal(await page.locator('#command-list script').count(), 0);
  assert.ok(await page.isHidden('#command-output'));
  assert.ok(await page.isHidden('#btn-open-terminal'));
  assert.ok(detailRequests.length && detailRequests.every(flag => flag === '0'));
  await Promise.all([
    page.waitForResponse(r => r.url().includes('/activity?') && new URL(r.url()).searchParams.get('details') === '1'),
    page.tap('#session-details summary')
  ]);
  await page.waitForSelector('#btn-open-terminal');
  await page.tap('#btn-open-terminal');
  await page.waitForSelector('#panel-terminal');
  await page.tap('#back-inbox-btn');
  await page.locator('.inbox-card').last().tap();
  await page.waitForFunction(() => document.getElementById('terminal-mirror').textContent === 'Other task');
  await page.tap('#tab-overview');
  await page.waitForSelector('#command-output');
  assert.equal(await page.textContent('#command-heading'), 'Latest output');
  assert.equal(await page.textContent('#command-output'), 'Tests passed');
  assert.equal(await page.locator('#command-list code').count(), 0);
  assert.equal(await page.locator('#session-details').evaluate(el => el.open), false);
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('the same pending decision is accessible in both views and never carries over to another task', async (page, fixture) => {
  Object.assign(fixture.status.projects[0].workstreams[0], {
    agentState: 'waiting', capabilities: { supportsLivePermissionControl: true }
  });
  await page.reload();
  await page.locator('.inbox-card').filter({ hasText: 'A mobile task' }).tap();
  await page.waitForSelector('.term-line');
  assert.ok(await page.isVisible('#btn-approve'));
  assert.ok(await page.isVisible('#btn-deny'));
  await page.tap('#tab-overview');
  assert.ok(await page.isVisible('#btn-approve'));
  assert.equal(await page.locator('#btn-approve').count(), 1);
  await page.tap('#back-inbox-btn');
  await page.locator('.inbox-card').filter({ hasText: 'Another task' }).tap();
  await page.waitForSelector('.term-line');
  assert.ok(await page.isHidden('#task-approval-bar'));
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('offline workstreams explain how to reconnect without requesting a missing terminal', async (page, fixture) => {
  Object.assign(fixture.status.projects[0].workstreams[0], { tmuxActive: false, agentState: 'offline' });
  await page.reload();
  await page.locator('.inbox-card').filter({ hasText: 'A mobile task' }).tap();
  await page.waitForSelector('#task-offline-notice');
  assert.ok(await page.isHidden('#command-card'));
  assert.ok(await page.isHidden('#panel-terminal'));
  assert.deepEqual(fixture.joins, []);
});

const agents = {
  defaultAgent: 'codex',
  agents: [
    { id: 'codex', name: 'Codex', models: [{ id: 'model-a', name: 'Model A' }] },
    { id: 'claude', name: 'Claude Code', models: [{ id: 'sonnet', name: 'Claude Sonnet' }] },
    { id: 'opencode', name: 'OpenCode', models: [] }
  ]
};

mobileTest('model choices follow the agent and preserve Mac defaults until overridden', async page => {
  const submissions = [];
  await page.route('**/api/agents', route => route.fulfill({ json: agents }));
  await page.route('**/projects/*/workstreams', route => {
    submissions.push(route.request().postDataJSON());
    return route.fulfill({ status: 409, json: { error: 'Already exists' } });
  });
  const submit = async () => {
    await Promise.all([page.waitForResponse('**/projects/*/workstreams'), page.tap('#modal-submit-btn')]);
    await page.waitForSelector('#new-ws-error');
    return submissions.at(-1);
  };
  await page.tap('#home-new-ws-btn');
  await page.waitForSelector('#ws-model-select');
  await page.fill('#ws-name-input', 'mobile');
  assert.equal(await page.textContent('#ws-agent-select option:checked'), 'Mac default (Codex)');
  assert.deepEqual(await submit(), { name: 'mobile' });
  await page.selectOption('#ws-model-select', 'model-a');
  assert.deepEqual(await submit(), { name: 'mobile', codingCLI: 'codex', model: 'model-a' });
  await page.selectOption('#ws-agent-select', 'claude');
  assert.equal(await page.inputValue('#ws-model-select'), '');
  assert.equal(await page.locator('#ws-model-select option[value="model-a"]').count(), 0);
  assert.deepEqual(await submit(), { name: 'mobile', codingCLI: 'claude' });
  await page.selectOption('#ws-model-select', 'sonnet');
  assert.deepEqual(await submit(), { name: 'mobile', codingCLI: 'claude', model: 'sonnet' });
  await page.selectOption('#ws-agent-select', 'opencode');
  await page.selectOption('#ws-model-select', '__custom');
  await page.fill('#ws-custom-model', '--help');
  await page.tap('#modal-submit-btn');
  assert.match(await page.textContent('#new-ws-error'), /model ID/);
  assert.equal(submissions.length, 4);
  await page.fill('#ws-custom-model', 'provider/fast:v1');
  assert.deepEqual(await submit(), { name: 'mobile', codingCLI: 'opencode', model: 'provider/fast:v1' });
  await page.setViewportSize({ width: 320, height: 568 });
  const fields = await page.locator('#agent-options .modal-input').evaluateAll(nodes =>
    nodes.map(el => [el.getBoundingClientRect().right <= innerWidth, el.offsetHeight >= 44]));
  assert.deepEqual(fields, [[true, true], [true, true], [true, true]]);
  await page.selectOption('#ws-agent-select', 'codex');
  assert.ok(await page.isHidden('#ws-custom-model'));
  assert.equal(await page.inputValue('#ws-custom-model'), '');
  await page.tap('#modal-close-btn');
  await page.tap('#home-new-ws-btn');
  await page.waitForSelector('#ws-agent-select');
  assert.equal(await page.inputValue('#ws-agent-select'), '');
  assert.equal(await page.inputValue('#ws-model-select'), '');
});

mobileTest('a catalog retry keeps the workstream name and creating with a model opens the new terminal', async (page, fixture) => {
  const created = '11111111-2222-4333-a444-000000000003';
  let request;
  await page.tap('#home-new-ws-btn');
  await page.waitForSelector('#agent-retry');
  await page.fill('#ws-name-input', 'new-mobile');
  await page.route('**/api/agents', route => route.fulfill({ json: agents }));
  await page.tap('#agent-retry');
  await page.waitForSelector('#ws-model-select');
  assert.equal(await page.inputValue('#ws-name-input'), 'new-mobile');
  await page.selectOption('#ws-model-select', 'model-a');
  await page.route('**/projects/*/workstreams', route => {
    request = route.request().postDataJSON();
    const workstream = { id: created, ...request, tmuxActive: true, agentState: 'working' };
    fixture.status.projects[0].workstreams.push(workstream);
    return route.fulfill({ json: { ok: true, workstream } });
  });
  await page.tap('#modal-submit-btn');
  await page.waitForSelector('.term-line');
  assert.deepEqual(request, { name: 'new-mobile', codingCLI: 'codex', model: 'model-a' });
  assert.equal(await page.textContent('#current-ws-name'), 'new-mobile');
  await page.tap('#tab-overview');
  assert.match(await page.textContent('#task-meta-chips'), /model-a/);
});

mobileTest('phone layout keeps the status area, clear type, and tap targets across display modes', async (page, fixture) => {
  const card = page.locator('.inbox-card').first();
  await card.focus();
  await page.waitForResponse('**/api/status');
  assert.ok(await card.evaluate(node => node === document.activeElement));
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  assert.equal(fixture.joins[0], true);
  assert.ok(await page.locator('#current-ws-name').evaluate(el => el.getBoundingClientRect().top >= 59));
  for (const width of [393, 320, 375, 430]) {
    await page.setViewportSize({ width, height: 852 });
    const sizes = await page.locator('.quick-keys-row button').evaluateAll(nodes =>
      nodes.map(el => Math.min(el.offsetWidth, el.offsetHeight)));
    assert.equal(sizes.length, 6);
    assert.ok(sizes.every(n => n >= (width >= 393 ? 44 : 40)), JSON.stringify(sizes));
    const mirror = await page.locator('#terminal-mirror').evaluate(el => ({
      fits: el.scrollWidth <= el.clientWidth,
      fonts: [...new Set([...el.children].map(node => getComputedStyle(node).fontSize))]
    }));
    assert.deepEqual(mirror, { fits: true, fonts: ['14px'] });
  }
  await page.tap('#terminal-settings-btn');
  await page.tap('#btn-font-larger');
  assert.equal(await page.locator('.term-line').first().evaluate(el => getComputedStyle(el).fontSize), '15px');
  await page.tap('#btn-toggle-wrap');
  await page.waitForFunction(() => document.querySelector('#terminal-mirror').textContent.endsWith('Raw'));
  assert.equal(fixture.joins.at(-1), false);
  assert.ok(await page.locator('#terminal-mirror').evaluate(el => el.scrollWidth > el.clientWidth));
  await page.tap('#btn-toggle-wrap');
  await page.waitForFunction(() => document.querySelector('#terminal-mirror').textContent.endsWith('Joined'));
  await page.reload();
  await page.tap('#tab-terminal');
  await page.waitForSelector('#terminal-mirror .term-line');
  assert.equal(await page.locator('#terminal-mirror').evaluate(el => getComputedStyle(el).fontSize), '15px');
  assert.equal(fixture.joins.at(-1), true);
});

mobileTest('reading and copying history pauses live updates until the reader returns', async (page, fixture) => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  const mirror = page.locator('#terminal-mirror');
  await mirror.evaluate(el => { el.scrollTop = 0; });
  await page.waitForSelector('#scroll-bottom-btn');
  fixture.output += '\nMore activity';
  await page.waitForResponse('**/terminal?*');
  assert.doesNotMatch(await mirror.innerText(), /More activity/);
  assert.equal(await mirror.evaluate(el => el.scrollTop), 0);
  await page.tap('#scroll-bottom-btn');
  await page.waitForFunction(() => document.querySelector('#terminal-mirror').textContent.includes('More activity'));
  await mirror.evaluate(el => getSelection().selectAllChildren(el.lastElementChild));
  fixture.output += '\nNext update';
  await page.waitForResponse('**/terminal?*');
  assert.equal(await page.evaluate(() => getSelection().toString()), 'Joined');
  assert.doesNotMatch(await mirror.innerText(), /Next update/);
  await page.evaluate(() => getSelection().removeAllRanges());
  await page.waitForFunction(() => document.querySelector('#terminal-mirror').textContent.includes('Next update'));
  await page.tap('#terminal-settings-btn');
  await page.tap('#btn-clear-terminal');
  assert.equal(await mirror.innerText(), '');
  fixture.output += '\nAfter clearing';
  await page.waitForFunction(() => document.querySelector('#terminal-mirror').textContent.includes('After clearing'));
  await page.tap('#back-inbox-btn');
  await page.locator('.inbox-terminal').last().tap();
  await page.waitForSelector('.term-line');
  assert.equal(await mirror.innerText(), 'Other task');
});

mobileTest('following output keeps whole rows visible as the usable height changes', async page => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('#terminal-mirror .term-line');
  for (const height of [852, 839, 689, 551, 399]) {
    await page.setViewportSize({ width: 393, height });
    const clipped = await page.locator('#terminal-mirror').evaluate(async el => {
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      const {top, bottom} = el.getBoundingClientRect();
      const range = document.createRange();
      for (const line of el.children) {
        range.selectNodeContents(line);
        for (const rect of range.getClientRects()) {
          if (rect.bottom > top && (rect.top < top || rect.bottom > bottom)) return line.textContent;
        }
      }
      return null;
    });
    assert.equal(clipped, null, 'Partial row at height ' + height + ': ' + clipped);
  }
});

mobileTest('the composer stays inside the panned iOS viewport and follows rotation without losing the draft', async page => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  await page.fill('#prompt-input', 'Could you check this on the narrowest screens?');
  // Headless WebKit has no software keyboard. Replay Safari geometry from
  // iPhone 15, with the address bar, tab bar and keyboard accessory visible.
  for (const [width, height, visible, top] of [[393, 695, 385, 310], [852, 287, 54, 183], [393, 695, 695, 0]]) {
    await page.setViewportSize({ width, height });
    await page.evaluate(([visible, top]) => {
      document.documentElement.style.cssText = '--safe-top: 0px; --safe-bottom: 0px';
      Object.defineProperties(visualViewport, {
        height: { configurable: true, value: visible },
        offsetTop: { configurable: true, value: top }
      });
      visualViewport.dispatchEvent(new Event('resize'));
    }, [visible, top]);
    await page.waitForFunction(([h, y]) => {
      const {height, top} = document.getElementById('app').getBoundingClientRect();
      return height === h && top === y;
    }, [visible, top]);
    const controls = await page.locator('#prompt-input, #send-btn, .key-btn').evaluateAll(nodes =>
      nodes.map(el => {
        const {top, left, bottom, right} = el.getBoundingClientRect();
        return top >= visualViewport.offsetTop && bottom <= visualViewport.offsetTop + visualViewport.height &&
          left >= 0 && right <= innerWidth && el.offsetHeight >= 44;
      }));
    assert.ok(controls.every(Boolean), 'Keep every action in view at ' + width + '×' + visible);
  }
  assert.equal(await page.inputValue('#prompt-input'), 'Could you check this on the narrowest screens?');
  assert.ok(await page.isVisible('#tab-terminal'));
  await page.waitForFunction(() => {
    const el = document.getElementById('terminal-mirror');
    return el.scrollHeight - el.scrollTop - el.clientHeight <= 1;
  });
});

mobileTest('failed navigation never submits a queued Enter or a key for another task', async (page, fixture) => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  fixture.inputFailed = true;
  fixture.inputDelay = 200;
  const sequence = () => page.evaluate(() => {
    for (const key of ['down', 'enter']) document.querySelector('[data-key="' + key + '"]').click();
  });
  await Promise.all([page.waitForResponse('**/input'), sequence()]);
  await page.waitForSelector('#usage-toast.visible');
  fixture.inputFailed = false;
  await Promise.all([page.waitForRequest('**/input'), sequence()]);
  await page.tap('#back-inbox-btn');
  await page.locator('.inbox-terminal').last().tap();
  await page.waitForFunction(() => document.getElementById('terminal-mirror').textContent === 'Other task');
  await delay(250);
  assert.deepEqual(fixture.inputs.map(input => input.text), ['\x1b[B', '\x1b[B']);
});

mobileTest('terminal gestures preserve the draft, serialize keys and require a second tap to interrupt', async (page, fixture) => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  const draft = page.locator('#prompt-input');
  await draft.fill('A reply\nwith two lines');
  fixture.inputDelay = 220;
  const submitted = page.waitForResponse(r => r.url().endsWith('/input') && r.request().postDataJSON().pressEnter);
  for (const key of ['down', 'down', 'enter']) await page.tap('[data-key="' + key + '"]');
  await submitted;
  assert.equal(fixture.maxInFlight, 1);
  assert.deepEqual(fixture.inputs, [
    {text: '\x1b[B', pressEnter: false}, {text: '\x1b[B', pressEnter: false}, {text: '', pressEnter: true}
  ]);
  assert.equal(await draft.inputValue(), 'A reply\nwith two lines');
  assert.ok(await draft.evaluate(el => document.activeElement === el));
  assert.ok(await page.locator('#terminal-mirror').evaluate(el => el.scrollHeight - el.scrollTop - el.clientHeight <= 1));
  await page.tap('[data-key="ctrl-c"]');
  assert.equal(fixture.interrupts, 0);
  await Promise.all([page.waitForResponse('**/interrupt'), page.tap('[data-key="ctrl-c"]')]);
  assert.equal(fixture.interrupts, 1);
  fixture.inputDelay = 450;
  const sent = page.waitForResponse('**/input');
  await page.tap('#send-btn');
  await draft.fill('The next reply');
  await sent;
  await page.waitForSelector('#send-btn[aria-busy="false"]');
  assert.equal(await draft.inputValue(), 'The next reply');
  assert.equal(await page.evaluate(key => localStorage.getItem('dockyard_draft_v1_' + key), id), 'The next reply');
});

mobileTest('notifications open and quick prompt edits persist without invoking a real agent', async (page, fixture) => {
  await page.tap('#push-btn');
  await page.waitForSelector('#push-modal');
  await page.tap('#push-close-btn');
  await page.locator('.inbox-card').first().tap();
  await page.tap('#prompts-sheet-btn');
  await page.tap('#prompts-add-btn');
  await page.fill('#prompt-edit-title', 'Review');
  await page.fill('#prompt-edit-text', 'Please review this.');
  await page.tap('#prompt-save-btn');
  await page.waitForFunction(() => document.querySelector('#prompts-list').textContent.includes('Please review this.'));
  assert.equal(fixture.inputs.length, 0);
  assert.ok(await page.evaluate(() => localStorage.getItem('dockyard_quick_prompts').includes('Please review this.')));
});

mobileTest('a suggested workstream name can be accepted or replaced on the first keystroke', async page => {
  const submissions = [];
  await page.route('**/projects/*/workstreams', route => {
    submissions.push(route.request().postDataJSON().name);
    // Keep the form open so the name can be edited in place.
    return route.fulfill({ status: 409, json: { error: 'Already exists' } });
  });
  await page.tap('#home-new-ws-btn');
  const field = page.locator('#ws-name-input');
  const suggestion = await field.getAttribute('placeholder');
  assert.ok(suggestion.length > 0);
  assert.equal(await field.inputValue(), '');
  await page.tap('#modal-submit-btn');
  await page.waitForSelector('#new-ws-error');
  await field.pressSequentially('reader');
  await Promise.all([page.waitForResponse('**/projects/*/workstreams'), page.tap('#modal-submit-btn')]);
  assert.deepEqual(submissions, [suggestion, 'reader']);
  await page.tap('#modal-close-btn');
  assert.equal(await page.isVisible('#new-ws-modal'), false);
});

mobileTest('drafting adds to existing text and retrying an instant prompt sends only that prompt', async (page, fixture) => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  const draft = page.locator('#prompt-input');
  await draft.fill('Existing draft');
  await page.tap('#prompts-sheet-btn');
  await page.locator('.prompt-card-action').first().tap();
  const merged = 'Existing draft\nContinue.';
  assert.equal(await draft.inputValue(), merged);
  assert.equal(fixture.inputs.length, 0);

  await page.tap('#prompts-sheet-btn');
  fixture.inputFailed = true;
  await page.locator('.prompt-card-main').first().tap();
  await page.waitForSelector('#composer-retry-btn');
  assert.equal(await draft.inputValue(), merged);
  fixture.inputFailed = false;
  await page.tap('#composer-retry-btn');
  await page.waitForFunction(() => document.getElementById('usage-toast')?.textContent.includes('Sent "Continue"'));
  assert.equal(fixture.inputs.length, 2);
  assert.equal(fixture.inputs[0].text, 'Continue.');
  assert.deepEqual(fixture.inputs[1], fixture.inputs[0]);
  assert.equal(await draft.inputValue(), merged);
  assert.equal(await page.evaluate(key => localStorage.getItem('dockyard_draft_v1_' + key), id), merged);
});

mobileTest('a late photo upload cannot unlock or replace a new attachment', async (page, fixture) => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  await page.fill('#prompt-input', 'See');
  const pending = [];
  await page.route('**/image', route => { pending.push(route); });
  const attach = () => Promise.all([
    page.waitForRequest('**/image'),
    page.setInputFiles('#image-input', path.join(web, 'icon-192.png'))
  ]);
  await attach();
  await page.tap('#attachment-remove-btn');
  await attach();
  const finish = async name => {
    const sent = page.waitForResponse('**/image');
    await pending.shift().fulfill({ json: { ok: true, path: name } });
    await sent;
  };
  await finish('old.png');
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => resolve())));
  assert.ok(await page.isDisabled('#image-btn'));
  assert.ok(await page.isDisabled('#send-btn'));
  await finish('new.png');
  await page.waitForSelector('#attachment-strip.ready');
  await Promise.all([page.waitForResponse('**/input'), page.tap('#send-btn')]);
  assert.equal(fixture.inputs[0].text, 'See new.png');
});

mobileTest('dictation belongs to one draft, even if Safari returns a late result after navigation', async (page, fixture) => {
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  const draft = page.locator('#prompt-input');
  await draft.fill('Another');
  await page.tap('#mic-btn');
  assert.ok(await page.isDisabled('#send-btn'));
  await page.evaluate(() => currentDictation.transcribe('line'));
  assert.equal(await draft.inputValue(), 'Another line');
  await page.tap('#mic-btn');
  assert.ok(await page.isEnabled('#send-btn'));
  await page.tap('#mic-btn');
  await page.waitForSelector('#mic-btn[aria-pressed="true"]');
  await page.tap('#back-inbox-btn');
  // WebKit can return from tap before history.back() has delivered hashchange.
  await page.waitForSelector('.inbox-card');
  assert.ok(await page.evaluate(() => currentDictation.aborted));
  await page.locator('.inbox-terminal').last().tap();
  await page.evaluate(() => currentDictation.transcribe('This belongs to a different workstream'));
  assert.equal(await draft.inputValue(), '');
  await page.tap('#mic-btn');
  await page.evaluate(() => currentDictation.onerror({ error: 'not-allowed' }));
  await page.waitForSelector('#usage-toast.visible');
  assert.match(await page.textContent('#usage-toast'), /microphone access/);
  assert.equal(await page.getAttribute('#mic-btn', 'aria-pressed'), 'false');
  assert.equal(await page.evaluate(key => localStorage.getItem('dockyard_draft_v1_' + key), id), 'Another line');
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('browser navigation dismisses task controls and avoids stacking duplicate inbox entries', async (page, fixture) => {
  const initialHistory = await page.evaluate(() => history.length);
  await page.locator('.inbox-terminal').first().tap();
  await page.waitForSelector('.term-line');
  await page.fill('#prompt-input', 'Still drafting');
  await page.tap('#prompts-sheet-btn');
  await page.goBack();
  await page.waitForSelector('#view-home');
  assert.equal(await page.getAttribute('#prompts-sheet', 'aria-hidden'), 'true');
  await page.goForward();
  await page.waitForSelector('#panel-terminal');
  assert.equal(await page.inputValue('#prompt-input'), 'Still drafting');
  await page.tap('#tab-overview');
  await page.tap('#task-archive-btn');
  await page.goBack();
  await page.waitForSelector('#view-home');
  assert.ok(await page.isHidden('#confirm-modal'));
  for (let i = 0; i < 3; i++) {
    await page.locator('.inbox-card').last().tap();
    await page.tap('#back-inbox-btn');
    await page.waitForSelector('#view-home');
  }
  assert.ok(await page.evaluate(() => history.length) <= initialHistory + 1);
  assert.deepEqual(fixture.inputs, []);
});

for (const reducedMotion of ['no-preference', 'reduce']) {
  mobileTest('#296 drawer and prompts take focus on the opening frame with motion ' + reducedMotion, async page => {
    await page.emulateMedia({ reducedMotion });
    const check = async (trigger, panel, close) => {
      const state = await page.evaluate(async ({ trigger, panel, close }) => {
        const layer = document.getElementById(panel);
        const button = document.getElementById(close);
        const read = () => [getComputedStyle(button).visibility, document.activeElement.id];
        const before = getComputedStyle(layer).visibility;
        // Inspect focus during the click, before a frame or key can repair it.
        document.getElementById(trigger).click();
        const opening = read();
        await Promise.all(layer.getAnimations().map(animation => animation.finished));
        return { before, opening, settled: read() };
      }, { trigger, panel, close });
      assert.deepEqual(state, { before: 'hidden', opening: ['visible', close], settled: ['visible', close] });
      await page.keyboard.press('Escape');
      const closed = await page.locator('#' + panel).evaluate(async layer => {
        await Promise.all(layer.getAnimations().map(animation => animation.finished));
        return [getComputedStyle(layer).visibility, layer.inert, document.activeElement.id];
      });
      assert.deepEqual(closed, ['hidden', true, trigger]);
    };
    await check('menu-btn', 'sidebar-drawer', 'drawer-close-btn');
    await page.locator('.inbox-card').first().tap();
    await page.waitForSelector('#prompts-sheet-btn');
    await check('prompts-sheet-btn', 'prompts-sheet', 'prompts-close-btn');
  });
}

mobileTest('keyboard focus stays in the active sheet or modal and returns to the opener', async page => {
  const active = () => page.evaluate(() => document.activeElement?.id);
  await page.tap('#menu-btn');
  assert.equal(await page.getAttribute('#menu-btn', 'aria-expanded'), 'true');
  assert.equal(await page.getAttribute('#sidebar-drawer', 'aria-hidden'), 'false');
  await page.keyboard.press('Shift+Tab');
  assert.ok(await page.evaluate(() => Boolean(document.activeElement.closest('#sidebar-drawer'))));
  await page.keyboard.press('Tab');
  assert.equal(await active(), 'drawer-close-btn');
  await page.focus('#home-new-ws-btn');
  assert.equal(await active(), 'drawer-close-btn');
  await page.keyboard.press('Escape');
  assert.equal(await active(), 'menu-btn');
  assert.equal(await page.getAttribute('#menu-btn', 'aria-expanded'), 'false');
  assert.equal(await page.getAttribute('#sidebar-drawer', 'aria-hidden'), 'true');
  assert.ok(await page.locator('#sidebar-drawer').evaluate(node => node.inert));
  await page.focus('#drawer-close-btn');
  assert.equal(await active(), 'menu-btn');
  await page.tap('#home-new-ws-btn');
  await page.focus('#menu-btn');
  assert.equal(await active(), 'ws-name-input');
  await page.keyboard.press('Escape');
  assert.equal(await active(), 'home-new-ws-btn');
  await page.locator('.inbox-card').first().tap();
  await page.tap('#prompts-sheet-btn');
  await page.focus('#prompt-input');
  assert.equal(await active(), 'prompts-close-btn');
  await page.keyboard.press('Escape');
  assert.equal(await active(), 'prompts-sheet-btn');
});

// Keep the real Companion UI, gesture handler and HTTP requests. Substitute only
// the OS permission prompt, PushManager and the Mac so no device receives a push.
async function installPushFixture(page, fixture, { declarative = false, stalled = false } = {}) {
  const key = Buffer.alloc(65, 1);
  key[0] = 4;
  const endpoint = 'https://web.push.apple.com/this-phone';
  const config = fixture.status.push = {
    enabled: true, vapidPublicKey: key.toString('base64url'), subscriptionCount: 0
  };
  const push = { saves: [], tests: [], checks: [], endpoint };
  await page.route('**/api/push/*', route => {
    const req = route.request();
    const url = new URL(req.url());
    const body = req.postDataJSON();
    if (url.pathname === '/api/push/config') {
      const current = req.headers()['x-dockyard-push-endpoint'];
      push.checks.push({ current, query: url.search });
      if (push.unavailable) return route.fulfill({ status: 503 });
      return route.fulfill({ json: { ...config, subscribed: current === endpoint && config.subscriptionCount > 0 } });
    }
    if (url.pathname === '/api/push/subscribe') {
      push.saves.push(body);
      if (push.unavailable) return route.fulfill({ status: 503 });
      config.subscriptionCount = 1;
    } else if (url.pathname === '/api/push/test') {
      push.tests.push(body);
      if (push.expired) {
        config.subscriptionCount = 0;
        return route.fulfill({ json: { ok: false, removedExpired: 1 } });
      }
      if (push.revoked) {
        config.subscriptionCount = 0;
        return route.fulfill({ json: { ok: false, failed: 0, removedExpired: 0 } });
      }
    } else if (url.pathname === '/api/push/unsubscribe') {
      if (push.unavailable) return route.fulfill({ status: 503 });
      config.subscriptionCount = 0;
    }
    return route.fulfill({ json: { ...config, ok: true } });
  });
  await page.addInitScript(({ endpoint, declarative, stalled }) => {
    const phone = window.phone = { installed: true, permission: 'default', subscribed: false, taps: [], stalled };
    Object.defineProperty(navigator, 'standalone', { get: () => phone.installed });
    Object.defineProperty(window, 'Notification', { value: { get permission() { return phone.permission; } } });
    Object.defineProperty(window, 'PushManager', { value: class {} });
    let tapped = false;
    document.addEventListener('click', e => { tapped = e.target.id === 'push-enable-btn'; }, true);
    document.addEventListener('click', () => { tapped = false; });
    const sub = {
      endpoint,
      toJSON: () => ({ endpoint, keys: { auth: 'auth', p256dh: 'public' } }),
      unsubscribe: async () => { phone.subscribed = false; return true; }
    };
    const reg = {
      pushManager: {
        getSubscription: async () => phone.subscribed ? sub : null,
        async subscribe(options) {
          phone.taps.push([tapped, options.userVisibleOnly, options.applicationServerKey.length]);
          if (phone.deny) {
            phone.permission = 'denied';
            throw new DOMException('Denied', 'NotAllowedError');
          }
          sub.options = { applicationServerKey: options.applicationServerKey.buffer };
          phone.subscribed = true;
          phone.permission = 'granted';
          return sub;
        }
      }
    };
    const worker = new EventTarget();
    worker.register = async () => reg;
    Object.defineProperty(worker, 'ready', {
      get: () => phone.stalled ? new Promise(() => {}) : Promise.resolve(reg)
    });
    Object.defineProperty(window, 'pushManager', { value: declarative ? reg.pushManager : undefined });
    Object.defineProperty(navigator, 'serviceWorker', { value: declarative ? undefined : worker });
  }, { endpoint, declarative, stalled });
  await page.goto('https://companion.test/');
  await page.waitForSelector('.inbox-card');
  return push;
}

mobileTest('iPhone push requires HTTPS, Home Screen and a direct tap, then tests only this phone', async (page, fixture) => {
  await page.tap('#push-btn');
  assert.match(await page.innerText('#push-status-title'), /HTTPS/);
  assert.ok(await page.isHidden('#push-enable-btn'));
  const push = await installPushFixture(page, fixture);
  await page.evaluate(() => { phone.installed = false; });
  await page.tap('#push-btn');
  assert.ok(await page.isVisible('#push-ios-guide'));
  assert.ok(await page.isHidden('#push-enable-btn'));
  await page.tap('#push-close-btn');
  await page.evaluate(() => { phone.installed = true; });
  await page.tap('#push-btn');
  await page.waitForSelector('#push-enable-btn');
  assert.deepEqual(await page.evaluate(() => phone.taps), []);
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-test-btn');
  assert.deepEqual(await page.evaluate(() => phone.taps), [[true, true, 65]]);
  assert.deepEqual(push.saves, [{
    endpoint: push.endpoint, keys: { auth: 'auth', p256dh: 'public' },
    deviceLabel: 'iPhone PWA', companionOrigin: 'https://companion.test'
  }]);
  await page.tap('#push-test-btn');
  await page.waitForFunction(() => document.getElementById('push-feedback').textContent.includes('accepted'));
  assert.deepEqual(push.tests, [{ endpoint: push.endpoint }]);
  await page.tap('#push-disable-btn');
  await page.waitForSelector('#push-enable-btn');
  assert.equal(await page.evaluate(() => phone.subscribed), false);
  assert.ok(await page.isHidden('#push-btn-dot'));
});

mobileTest('declarative push works without a worker and a new Mac key requires a new tap', async (page, fixture) => {
  const push = await installPushFixture(page, fixture, { declarative: true });
  await page.tap('#push-btn');
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-test-btn');
  assert.deepEqual(await page.evaluate(() => phone.taps), [[true, true, 65]]);
  await page.tap('#push-close-btn');
  const newKey = Buffer.alloc(65, 2);
  newKey[0] = 4;
  fixture.status.push.vapidPublicKey = newKey.toString('base64url');
  await page.tap('#push-btn');
  await page.waitForSelector('#push-enable-btn');
  assert.equal(await page.evaluate(() => phone.subscribed), false);
  assert.equal(push.saves.length, 1);
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-test-btn');
  assert.equal(push.saves.length, 2);
});

mobileTest('a stalled service worker offers Retry without requesting permission', async (page, fixture) => {
  await page.clock.install();
  await installPushFixture(page, fixture, { stalled: true });
  await page.tap('#push-btn');
  await page.clock.fastForward(11000);
  await page.waitForSelector('#push-enable-btn');
  assert.equal(await page.innerText('#push-enable-btn'), 'Retry');
  await page.evaluate(() => { phone.stalled = false; });
  await page.tap('#push-enable-btn');
  await page.waitForFunction(() => document.getElementById('push-enable-btn').textContent === 'Enable Push');
  assert.deepEqual(await page.evaluate(() => phone.taps), []);
});

mobileTest('push checks honor permission changes, Mac pauses and revocation without silently subscribing', async (page, fixture) => {
  const push = await installPushFixture(page, fixture);
  await page.evaluate(() => { phone.deny = true; });
  await page.tap('#push-btn');
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-status-card.error');
  assert.equal(push.saves.length, 0);
  await page.evaluate(() => {
    phone.deny = false;
    phone.permission = 'default';
    document.dispatchEvent(new Event('visibilitychange'));
  });
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-test-btn');
  await page.tap('#push-close-btn');
  fixture.status.push.enabled = false;
  await page.tap('#push-btn');
  await page.waitForSelector('#push-status-card.warning');
  assert.ok(await page.isHidden('#push-test-btn'));
  assert.ok(await page.isVisible('#push-disable-btn'));
  await page.tap('#push-close-btn');
  fixture.status.push.enabled = true;
  fixture.status.push.subscriptionCount = 0;
  await page.tap('#push-btn');
  await page.waitForSelector('#push-enable-btn');
  assert.equal(push.saves.length, 1);
  assert.ok(push.checks.length > 0);
  assert.ok(push.checks.every(check => check.current === push.endpoint && !check.query));
  assert.equal(await page.evaluate(() => phone.subscribed), false);
  assert.ok(await page.isHidden('#push-btn-dot'));
});

mobileTest('push errors never claim success and an expired endpoint can be replaced', async (page, fixture) => {
  const push = await installPushFixture(page, fixture);
  await page.tap('#push-btn');
  push.unavailable = true;
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-feedback.error');
  assert.ok(await page.isHidden('#push-btn-dot'));
  push.unavailable = false;
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-test-btn');
  push.unavailable = true;
  await page.tap('#push-disable-btn');
  await page.waitForSelector('#push-feedback.error');
  assert.equal(await page.evaluate(() => phone.subscribed), true);
  push.unavailable = false;
  push.expired = true;
  await page.tap('#push-test-btn');
  await page.waitForSelector('#push-enable-btn');
  assert.equal(await page.evaluate(() => phone.subscribed), false);
  assert.match(await page.innerText('#push-feedback'), /expired/);
  await page.tap('#push-enable-btn');
  await page.waitForSelector('#push-test-btn');
  push.expired = false;
  push.revoked = true;
  await page.tap('#push-test-btn');
  await page.waitForSelector('#push-enable-btn');
  assert.ok(await page.isHidden('#push-btn-dot'));
});

mobileTest('a notification opens its task on launch, on resume and after reconnecting', async (page, fixture) => {
  await installPushFixture(page, fixture);
  await page.goto('https://companion.test/?launch=1#task/' + secondId);
  await page.waitForSelector('#view-task');
  assert.equal(await page.innerText('#current-ws-name'), 'Another task');
  await page.evaluate(workstreamId => {
    navigator.serviceWorker.dispatchEvent(new MessageEvent('message', {
      data: { type: 'dockyard_open_workstream', workstreamId }
    }));
  }, id);
  await page.waitForFunction(() => document.getElementById('current-ws-name').textContent === 'A mobile task');
  assert.equal(new URL(page.url()).hash, '#task/' + id);
  await page.route('**/api/status', route => route.fulfill({ status: 503 }), { times: 1 });
  await page.goto('https://companion.test/?launch=2#task-' + secondId);
  await page.waitForSelector('#view-task');
  assert.equal(await page.innerText('#current-ws-name'), 'Another task');
  await page.tap('#back-inbox-btn');
  await page.waitForSelector('#view-home');
  assert.equal(new URL(page.url()).hash, '');
});

mobileTest('Mac handoff happens once and reconnect, relaunch and Back respect the phone choice', async (page, fixture) => {
  fixture.status.activeWorkstreamId = secondId;
  await page.reload();
  await page.waitForSelector('#panel-terminal');
  assert.equal(await page.innerText('#current-ws-name'), 'Another task');
  await page.tap('#tab-overview');
  await page.fill('#prompt-input', 'Still drafting\nnext line');
  fixture.status.activeWorkstreamId = id;
  let online = false;
  await page.route('**/api/status', route => route.fulfill(online ? { json: fixture.status } : { status: 503 }));
  await page.evaluate(() => window.dispatchEvent(new Event('offline')));
  await page.waitForSelector('#connection-banner.offline');
  assert.match(await page.innerText('#connection-banner-text'), /Last confirmed/);
  online = true;
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await page.waitForSelector('#connection-banner', { state: 'hidden' });
  assert.equal(await page.inputValue('#prompt-input'), 'Still drafting\nnext line');
  await page.goto('http://companion.test/?home-screen=1');
  await page.waitForSelector('#panel-overview');
  assert.equal(await page.innerText('#current-ws-name'), 'Another task');
  assert.equal(await page.inputValue('#prompt-input'), 'Still drafting\nnext line');
  await page.tap('#back-inbox-btn');
  await page.tap('[data-filter="working"]');
  await page.reload();
  await page.waitForSelector('.inbox-card');
  assert.equal(await page.getAttribute('[data-filter="working"]', 'aria-selected'), 'true');
  assert.match(await page.innerText('.inbox-card[data-workstream-id="' + id + '"]'), /Selected on Mac/);
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('waking with an open socket keeps decisions disabled until the Mac confirms the task', async (page, fixture) => {
  Object.assign(fixture.status.projects[0].workstreams[0], {
    agentState: 'waiting', capabilities: { supportsLivePermissionControl: true }
  });
  await page.reload();
  await page.locator('.inbox-card').first().tap();
  await page.waitForSelector('#btn-approve:enabled');
  await page.fill('#prompt-input', 'Pending review');
  let release;
  const gate = new Promise(resolve => { release = resolve; });
  await page.route('**/api/status', async route => {
    await gate;
    await route.fulfill({ json: fixture.status });
  });
  fixture.status.activeWorkstreamId = secondId;
  await page.evaluate(() => {
    const now = Date.now;
    Date.now = () => now() + 30000;
    const event = new Event('pageshow');
    Object.defineProperty(event, 'persisted', { value: true });
    window.dispatchEvent(event);
  });
  await page.waitForSelector('#connection-pill.stale');
  assert.match(await page.innerText('#connection-banner-text'), /last confirmed/);
  assert.ok(await page.isDisabled('#btn-approve'));
  release();
  await page.waitForSelector('#btn-approve:enabled');
  assert.equal(new URL(page.url()).hash, '#task/' + id);
  assert.equal(await page.inputValue('#prompt-input'), 'Pending review');
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('a queued notification wins after reconnect without moving the draft or falling back to another task', async (page, fixture) => {
  await installPushFixture(page, fixture);
  await page.locator('.inbox-card').first().tap();
  await page.fill('#prompt-input', 'Draft for the first task');
  let online = false;
  await page.route('**/api/status', route => route.fulfill(online ? { json: fixture.status } : { status: 503 }));
  await page.evaluate(workstreamId => {
    window.dispatchEvent(new Event('offline'));
    navigator.serviceWorker.dispatchEvent(new MessageEvent('message', {
      data: { type: 'dockyard_open_workstream', workstreamId }
    }));
  }, secondId.toUpperCase());
  await page.waitForSelector('#connection-banner.offline');
  assert.equal(new URL(page.url()).hash, '#task/' + secondId);
  fixture.status.activeWorkstreamId = id;
  online = true;
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await page.waitForSelector('#panel-terminal');
  assert.equal(await page.innerText('#current-ws-name'), 'Another task');
  assert.equal(await page.inputValue('#prompt-input'), '');
  await page.fill('#prompt-input', 'Draft for second');
  fixture.status.projects[0].workstreams.pop();
  await page.goto('https://companion.test/?removed=1#task-' + secondId);
  await page.waitForSelector('.inbox-card');
  assert.equal(new URL(page.url()).hash, '');
  assert.ok(await page.isHidden('#view-task'));
  await page.locator('.inbox-card').first().tap();
  assert.equal(await page.inputValue('#prompt-input'), 'Draft for the first task');
  assert.equal(await page.evaluate(key => localStorage.getItem('dockyard_draft_v1_' + key), secondId), 'Draft for second');
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('read and mute persist via the Mac and a manual unread survives reload and heartbeats', async (page, fixture) => {
  const task = fixture.status.projects[0].workstreams[0];
  task.agentState = 'waiting';
  task.inbox = { turn: 'waiting:1', unread: true, muted: false, failed: false };
  const changes = [];
  await page.route('**/workstreams/*/inbox', route => {
    const request = route.request();
    const change = request.postDataJSON();
    changes.push([request.method(), new URL(request.url()).pathname, change]);
    Object.assign(task.inbox, change);
    return route.fulfill({ json: task.inbox });
  });
  await page.reload();
  await page.tap('.inbox-options');
  await page.getByRole('button', { name: 'Mute on Mac and phone', exact: true }).tap();
  await page.waitForSelector('.inbox-flags');
  await page.getByRole('button', { name: 'Mark as read', exact: true }).tap();
  await page.waitForSelector('.unread-indicator', { state: 'hidden' });
  await page.reload();
  await page.waitForSelector('.inbox-flags');
  assert.match(await page.innerText('.inbox-flags'), /Muted/);
  assert.equal(await page.locator('.unread-indicator').count(), 0);
  await page.locator('.inbox-card').first().tap();
  await page.tap('#tab-overview');
  await page.getByRole('button', { name: 'Mark as unread', exact: true }).tap();
  await page.getByRole('button', { name: 'Mark as read', exact: true }).waitFor();
  await page.reload();
  await page.waitForSelector('#panel-overview');
  await page.waitForResponse('**/api/status');
  assert.ok(await page.getByRole('button', { name: 'Mark as read', exact: true }).isVisible());
  task.inbox.muted = false;
  await page.getByRole('button', { name: 'Mute on Mac and phone', exact: true }).waitFor();
  await page.tap('#back-inbox-btn');
  await page.waitForSelector('.unread-indicator');
  assert.equal(await page.locator('.inbox-flags').count(), 0);
  const url = '/api/workstreams/' + id + '/inbox';
  assert.deepEqual(changes, [
    ['PUT', url, { muted: true }],
    ['PUT', url, { unread: false, turn: 'waiting:1' }],
    ['PUT', url, { unread: true, turn: 'waiting:1' }]
  ]);
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('a stale or unsuccessful read and mute are never reported as confirmed', async (page, fixture) => {
  const task = fixture.status.projects[0].workstreams[0];
  task.inbox = { turn: 'waiting:1', unread: true, muted: false };
  task.agentState = 'waiting';
  await page.route('**/workstreams/*/inbox', route => {
    task.inbox.turn = 'waiting:2';
    const status = 'muted' in route.request().postDataJSON() ? 503 : 409;
    return route.fulfill({ status, json: task.inbox });
  });
  await page.reload();
  await page.tap('.inbox-options');
  await page.getByRole('button', { name: 'Mark as read', exact: true }).tap();
  await page.waitForFunction(() => document.getElementById('usage-toast')?.textContent.includes('task changed'));
  await page.getByRole('button', { name: 'Mute on Mac and phone', exact: true }).tap();
  await page.waitForFunction(() => document.getElementById('usage-toast')?.textContent.includes('not confirm'));
  assert.ok(await page.isVisible('.unread-indicator'));
  assert.ok(await page.getByRole('button', { name: 'Mute on Mac and phone', exact: true }).isVisible());
  assert.deepEqual(fixture.inputs, []);
});

mobileTest('a notification during a send isolates pending state, drafts and delivery by workstream', async (page, fixture) => {
  await installPushFixture(page, fixture);
  let release;
  const gate = new Promise(resolve => { release = resolve; });
  await page.route('**/workstreams/' + id + '/input', async route => {
    fixture.inputs.push(route.request().postDataJSON());
    await gate;
    await route.fulfill({ json: { delivered: true } });
  });
  await page.locator('.inbox-card').first().tap();
  await page.fill('#prompt-input', 'Message for the first task');
  await Promise.all([page.waitForRequest('**/input'), page.tap('#send-btn')]);
  await page.waitForSelector('#composer-status-banner.pending');
  await page.evaluate(workstreamId => {
    navigator.serviceWorker.dispatchEvent(new MessageEvent('message', {
      data: { type: 'dockyard_open_workstream', workstreamId }
    }));
  }, secondId);
  await page.waitForFunction(() => document.getElementById('current-ws-name').textContent === 'Another task');
  await page.fill('#prompt-input', 'New draft');
  assert.ok(await page.isEnabled('#send-btn'));
  assert.ok(await page.isHidden('#composer-status-banner'));
  release();
  await page.waitForFunction(key => localStorage.getItem('dockyard_draft_v1_' + key) === null, id);
  assert.equal(await page.inputValue('#prompt-input'), 'New draft');
  assert.equal(new URL(page.url()).hash, '#task/' + secondId);
  assert.deepEqual(fixture.inputs.map(input => input.text), ['Message for the first task']);
});

mobileTest('retrying a late failure sends the original message and preserves the next draft', async (page, fixture) => {
  let release;
  const gate = new Promise(resolve => { release = resolve; });
  await page.route('**/input', async route => {
    fixture.inputs.push(route.request().postDataJSON());
    await gate;
    await route.fulfill({ status: 409, json: { delivered: false } });
  }, { times: 1 });
  await page.locator('.inbox-card').first().tap();
  await page.fill('#prompt-input', 'Original message');
  await Promise.all([page.waitForRequest('**/input'), page.tap('#send-btn')]);
  await page.waitForSelector('#composer-status-banner.pending');
  await page.fill('#prompt-input', 'New draft');
  release();
  await page.waitForSelector('#composer-retry-btn');
  await Promise.all([page.waitForResponse('**/input'), page.tap('#composer-retry-btn')]);
  await page.waitForSelector('#send-btn[aria-busy="false"]');
  assert.equal(fixture.inputs.length, 2);
  assert.equal(fixture.inputs[0].text, 'Original message');
  assert.deepEqual(fixture.inputs[1], fixture.inputs[0]);
  assert.equal(await page.inputValue('#prompt-input'), 'New draft');
  assert.equal(await page.evaluate(key => localStorage.getItem('dockyard_draft_v1_' + key), id), 'New draft');
});

mobileTest('a pending reply after reload stays unconfirmed until explicitly retried with its original ID', async (page, fixture) => {
  await page.locator('.inbox-card').first().tap();
  await page.fill('#prompt-input', 'Check this');
  await page.evaluate(key => sessionStorage.setItem('dockyard_reply_outbox_v1', JSON.stringify({
    [key]: [{
      label: 'Check this', status: 'pending', clientMessageId: 'original-1',
      retryPayload: { type: 'input', text: 'Check this' }
    }]
  })), id);
  await page.reload();
  await page.waitForSelector('#composer-status-banner');
  assert.match(await page.innerText('#composer-status-text'), /unconfirmed/);
  assert.equal(await page.inputValue('#prompt-input'), 'Check this');
  assert.deepEqual(fixture.inputs, []);
  await Promise.all([page.waitForResponse('**/input'), page.tap('#send-btn')]);
  assert.deepEqual(fixture.inputs, [{ text: 'Check this', pressEnter: true, clientMessageId: 'original-1' }]);
  await page.waitForSelector('#composer-status-banner', { state: 'hidden' });
});
