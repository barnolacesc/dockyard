// Playwright runs this against the network-isolated Companion phone fixture.
// The Mac decision is made by the fixture. The page has no approval endpoint.
'use strict';

const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

module.exports = ({ mobileTest, id }) => {
  async function open(page) {
    await page.addInitScript(() => { window.DOCKYARD_AUTH_TOKEN = 'fixture_294'; });
    await page.reload();
    await page.waitForSelector('.inbox-card');
    const jpeg = await page.evaluate(() => {
      const canvas = document.createElement('canvas');
      canvas.width = 480;
      canvas.height = 270;
      return canvas.toDataURL('image/jpeg').split(',')[1];
    });
    const client = randomUUID(), sessionID = randomUUID(), code = 'AD20F0';
    const calls = [], captures = [];
    let frameID = null, phase = 'agent', reason = '', remaining = 2, sequence = 1;
    let command = { sessionID, id: randomUUID(), sequence };
    function change(next, outcome = '') {
      phase = next;
      reason = outcome;
      frameID = null;
      command = { sessionID, id: randomUUID(), sequence: ++sequence };
    }
    await page.route('**/browser-preview', route => {
      const request = route.request();
      assert.equal(request.headers().authorization, 'Bearer fixture_294');
      assert.equal(request.headers()['x-dockyard-control'], '1');
      assert.equal(request.method(), 'GET');
      const mine = request.headers()['x-dockyard-browser-client'] === client;
      const headers = { 'X-Dockyard-Browser-Phase': phase };
      if (phase === 'agent' || (mine && phase === 'user')) {
        frameID = randomUUID();
        headers['X-Dockyard-Browser-Frame'] = frameID;
        headers['X-Dockyard-Browser-Valid-Ms'] = '15000';
      }
      captures.push(frameID);
      const now = Date.now();
      return route.fulfill({ headers, json: {
        source: 'agentChromium', workstreamId: id, port: 44141, jpeg,
        capturedAt: new Date(now).toISOString(), expiresAt: new Date(now + 30000).toISOString(),
        milestones: ['opened']
      } });
    });
    await page.route('**/browser-control', async route => {
      const request = route.request();
      assert.equal(request.url(), 'http://companion.test/api/workstreams/' + id + '/browser-control');
      assert.equal(request.method(), 'POST');
      const headers = await request.allHeaders();
      assert.equal(headers.authorization, 'Bearer fixture_294');
      assert.equal(headers['x-dockyard-control'], '1');
      assert.equal(headers['content-type'], 'application/json');
      const body = request.postDataJSON();
      const mine = headers['x-dockyard-browser-client'] === client;
      calls.push(body);
      switch (body.action) {
        case 'request':
          assert.equal(mine, false);
          assert.equal(phase, 'agent');
          assert.equal(body.frameID, frameID);
          change('pending');
          break;
        case 'status':
          break;
        case 'handBack':
          assert.ok(mine);
          assert.deepEqual(body.command, command);
          change('agent', 'returned');
          break;
        case 'tap':
        case 'scrollUp':
        case 'scrollDown':
          assert.ok(mine);
          assert.equal(phase, 'user');
          assert.ok(frameID && frameID === body.frameID);
          remaining--;
          if (remaining === 0) change('agent', 'limit');
          else change('user');
          break;
        default: assert.fail('Unexpected control action ' + body.action);
      }
      const result = { phase, owner: phase === 'user' ? 'user' : 'agent', reason };
      if (body.action === 'request') result.clientID = client;
      if ((mine || result.clientID) && phase !== 'agent') {
        Object.assign(result, { command, code, remaining, seconds: 90 });
      }
      return route.fulfill({ json: result });
    });
    await page.locator('.inbox-card').first().tap();
    await page.tap('#tab-browser');
    await page.waitForSelector('#browser-request:enabled');
    return { client, calls, captures, change, actions: () => calls.filter(c => c.action !== 'status') };
  }

  async function approve(page, fixture) {
    await page.tap('#browser-request');
    await page.waitForSelector('#browser-control-message:text-matches("AD20F0")');
    assert.match(await page.textContent('#browser-owner'), /Agent in control/);
    assert.ok(await page.isHidden('#browser-actions'));
    fixture.change('user');
    await page.waitForSelector('#browser-owner:text-matches("You have control")');
    assert.ok(await page.isDisabled('#browser-down'));
    assert.equal(fixture.captures.length, 1, 'approval never captures the browser automatically');
    await page.tap('#browser-refresh');
    await page.waitForSelector('#browser-down:enabled');
  }

  mobileTest('Mac approval, fresh user capture, bounded scroll and explicit hand-back keep task context', async (page, app) => {
    const f = await open(page);
    await page.tap('#browser-image');
    assert.deepEqual(f.calls, []);
    await approve(page, f);
    await page.tap('#browser-down');
    await page.waitForSelector('#browser-limit:text-matches("1 action left")');
    assert.ok(await page.isDisabled('#browser-tap'));
    assert.equal(f.captures.length, 2);
    await page.tap('#browser-return');
    await page.waitForSelector('#browser-control-message:text-matches("Control returned")');
    assert.match(await page.textContent('#browser-owner'), /Agent in control/);
    assert.deepEqual(f.actions().map(body => body.action), ['request', 'scrollDown', 'handBack']);
    assert.notEqual(f.actions()[0].frameID, f.actions()[1].frameID);
    assert.equal(await page.textContent('#current-ws-name'), 'A mobile task');
    assert.deepEqual(app.inputs, []);
    assert.ok(!(await page.content()).includes(f.client));
    assert.ok(!page.url().includes(f.client));
    assert.ok(!await page.evaluate(secret => [localStorage, sessionStorage].some(storage =>
      JSON.stringify(storage).includes(secret)), f.client));
  });

  mobileTest('taps require arming, spend one frame and stop at the action limit', async page => {
    const f = await open(page);
    await approve(page, f);
    for (const width of [320, 393, 430]) {
      await page.setViewportSize({ width, height: 852 });
      assert.ok(await page.locator('#panel-browser').evaluate(el => el.scrollWidth <= el.clientWidth));
      assert.ok(await page.locator('#browser-control button:visible').evaluateAll(buttons =>
        buttons.every(b => b.offsetHeight >= 44 && b.offsetWidth >= 44)));
    }
    await page.tap('#browser-image');
    assert.equal(f.actions().length, 1);
    await page.tap('#browser-tap');
    await page.tap('#browser-image');
    await page.waitForSelector('#browser-control-message:text-matches("Action sent")');
    const tap = f.actions().at(-1);
    assert.equal(tap.action, 'tap');
    assert.ok(Math.abs(tap.x - 0.5) < 0.03 && Math.abs(tap.y - 0.5) < 0.03);
    await page.tap('#browser-image');
    assert.equal(f.actions().length, 2);
    await page.tap('#browser-refresh');
    await page.tap('#browser-up');
    await page.waitForSelector('#browser-control-message:text-matches("Action limit")');
    assert.ok(await page.isHidden('#browser-actions'));
  });

  mobileTest('denial, competing phone and a replacement session never unlock the screenshot', async page => {
    const f = await open(page);
    await page.tap('#browser-request');
    await page.waitForSelector('#browser-control-message:text-matches("AD20F0")');
    f.change('agent', 'denied');
    await page.waitForSelector('#browser-control-message:text-matches("declined")');
    f.change('user');
    await page.tap('#browser-refresh');
    await page.waitForSelector('#browser-owner:text-matches("Another phone")');
    assert.ok(await page.isHidden('#browser-request'));
    assert.ok(await page.isHidden('#browser-return'));
    await page.tap('#browser-image');
    f.change('agent', 'changed');
    await page.waitForSelector('#browser-control-message:text-matches("browser changed")');
    assert.equal(f.actions().length, 1);
    assert.ok(await page.isDisabled('#browser-request'));
  });

  mobileTest('leaving the browser returns control and clears the private frame', async page => {
    const f = await open(page);
    await approve(page, f);
    await Promise.all([
      page.waitForRequest(r => r.url().endsWith('/browser-control') && r.postDataJSON().action === 'handBack'),
      page.tap('#tab-terminal')
    ]);
    assert.ok(await page.isHidden('#browser-control'));
    assert.equal(await page.getAttribute('#browser-image', 'src'), null);
    assert.ok(await page.isVisible('#task-composer'));
  });

  mobileTest('a replaced target during a gesture disables input without a retry', async page => {
    const f = await open(page);
    await approve(page, f);
    let attempts = 0, release;
    const replacement = new Promise(resolve => { release = resolve; });
    await page.route('**/browser-control', async route => {
      if (route.request().postDataJSON().action !== 'scrollDown') return route.fallback();
      attempts++;
      await replacement;
      return route.fulfill({ status: 409, json: { reason: 'changed' } });
    });
    await Promise.all([
      page.waitForRequest(r => r.url().endsWith('/browser-control') && r.postDataJSON().action === 'scrollDown'),
      page.tap('#browser-down')
    ]);
    assert.ok(await page.isDisabled('#browser-up'));
    f.change('agent', 'changed');
    release();
    await page.waitForSelector('#browser-control-message:text-matches("browser changed")');
    assert.ok(await page.isHidden('#browser-actions'));
    assert.ok(await page.isDisabled('#browser-request'));
    await page.tap('#browser-refresh');
    await page.waitForSelector('#browser-request:enabled');
    assert.equal(attempts, 1);
    assert.equal(f.actions().length, 1);
  });
};
