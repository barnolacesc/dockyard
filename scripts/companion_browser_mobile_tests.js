// Runs inside test_companion_mobile.js's network-isolated phone fixture.
'use strict';

const assert = require('node:assert/strict');

module.exports = ({ mobileTest, id, secondId }) => {
  async function screenshot(page) {
    // A real, decodable JPEG from an empty test canvas. No user media or live browser session.
    return page.evaluate(() => {
      const canvas = document.createElement('canvas');
      canvas.width = 480;
      canvas.height = 270;
      return canvas.toDataURL('image/jpeg').split(',')[1];
    });
  }

  function frame(jpeg, workstreamId = id) {
    const now = Date.now();
    return {
      workstreamId, source: 'agentChromium', port: 44141, jpeg,
      capturedAt: new Date(now).toISOString(), expiresAt: new Date(now + 30000).toISOString(),
      milestones: ['link', 'opened']
    };
  }

  mobileTest('Agent Browser is an on-demand, read-only view with a workstream and a navigation history', async (page, fixture) => {
    const jpeg = await screenshot(page);
    const calls = [];
    await page.route('**/browser-preview', route => {
      const request = route.request();
      calls.push(request.url());
      assert.equal(request.method(), 'GET');
      assert.equal(request.headers()['x-dockyard-preview'], '1');
      return route.fulfill({ json: frame(jpeg) });
    });
    await page.locator('.inbox-card').first().tap();
    await page.waitForSelector('.term-line');
    await page.tap('#tab-overview');
    await page.waitForResponse('**/api/status');
    assert.deepEqual(calls, []);
    await page.getByRole('tab', { name: 'Agent Browser' }).tap();
    await page.waitForSelector('#browser-image');
    assert.deepEqual(calls, ['http://companion.test/api/workstreams/' + id + '/browser-preview']);
    assert.equal(await page.getAttribute('#tab-browser', 'aria-selected'), 'true');
    assert.ok(await page.isHidden('#panel-terminal'));
    assert.ok(await page.isHidden('#panel-overview'));
    assert.ok(await page.isHidden('#task-composer'));
    assert.ok(await page.isHidden('#task-archive-btn'));
    assert.match(await page.textContent('#panel-browser'), /Chromium · Read-only/);
    assert.match(await page.textContent('#panel-browser'), /WKWebView/);
    assert.match(await page.textContent('#browser-source'), /A mobile task · Port 44141/);
    assert.ok(await page.getAttribute('#browser-time', 'datetime'));
    assert.equal(await page.locator('#browser-milestones li').count(), 2);
    assert.match(await page.locator('#browser-milestones li').first().textContent(), /Followed a link.*Current page/);
    assert.equal(await page.locator('#panel-browser iframe, #panel-browser a, #panel-browser input').count(), 0);
    for (const width of [320, 393, 430]) {
      await page.setViewportSize({ width, height: 852 });
      assert.ok(await page.locator('#panel-browser').evaluate(el => el.scrollWidth <= el.clientWidth));
      assert.ok(await page.locator('#browser-refresh').evaluate(el => el.offsetHeight >= 44 && el.offsetWidth >= 44));
      assert.ok(await page.locator('.task-mode-bar').evaluate(el => el.scrollWidth <= el.clientWidth));
    }
    await page.tap('#browser-image');
    await page.tap('#tab-browser');
    await page.waitForResponse('**/api/status');
    assert.equal(calls.length, 1);
    assert.deepEqual(fixture.inputs, []);
    await page.tap('#tab-terminal');
    assert.ok(await page.isVisible('#task-composer'));
    assert.equal(await page.getAttribute('#browser-image', 'src'), null);
    assert.equal(await page.locator('#browser-milestones li').count(), 0);
  });

  mobileTest('the keyboard can open the browser but restoring a task never takes a screenshot', async page => {
    const jpeg = await screenshot(page);
    let captures = 0;
    await page.route('**/browser-preview', route => {
      captures++;
      return route.fulfill({ json: frame(jpeg) });
    });
    await page.locator('.inbox-card').first().tap();
    await page.waitForSelector('.term-line');
    assert.equal(await page.getAttribute('#tab-browser', 'tabindex'), '-1');
    await page.locator('#tab-terminal').focus();
    await page.keyboard.press('End');
    await page.waitForSelector('#tab-browser[aria-selected="true"]:focus');
    await page.waitForSelector('#browser-image');
    assert.equal(captures, 1);
    await page.reload();
    await page.waitForSelector('#tab-terminal[aria-selected="true"]');
    await page.waitForSelector('.term-line');
    assert.equal(await page.getAttribute('#browser-image', 'src'), null);
    assert.ok(await page.isHidden('#panel-browser'));
    assert.equal(captures, 1);
  });

  mobileTest('an Agent Browser preview works independently of the coding terminal session', async (page, fixture) => {
    Object.assign(fixture.status.projects[0].workstreams[0], { tmuxActive: false, agentState: 'offline' });
    await page.reload();
    const jpeg = await screenshot(page);
    await page.route('**/browser-preview', route => route.fulfill({ json: frame(jpeg) }));
    await page.locator('.inbox-card').filter({ hasText: 'A mobile task' }).tap();
    await page.waitForSelector('#task-offline-notice');
    await page.tap('#tab-browser');
    await page.waitForSelector('#browser-image');
    assert.ok(await page.isHidden('#task-offline-notice'));
    assert.deepEqual(fixture.joins, []);
    assert.deepEqual(fixture.inputs, []);
  });

  mobileTest('a private embedded browser and a frame for another task never show an image', async page => {
    const jpeg = await screenshot(page);
    let response = { reason: 'embeddedOnly' };
    await page.route('**/browser-preview', route => route.fulfill({ json: response }));
    await page.locator('.inbox-card').first().tap();
    await page.tap('#tab-browser');
    await page.locator('#browser-message').filter({ hasText: 'private Browser' }).waitFor();
    assert.ok(await page.isHidden('#browser-image'));
    response = frame(jpeg, secondId);
    await page.tap('#browser-refresh');
    await page.locator('#browser-message').filter({ hasText: 'Could not load' }).waitFor();
    assert.equal(await page.getAttribute('#browser-image', 'src'), null);
    assert.ok(await page.isHidden('#browser-history'));
  });

  mobileTest('old frames remain marked through reconnect until the user refreshes', async (page, fixture) => {
    const jpeg = await screenshot(page);
    let calls = 0;
    await page.route('**/browser-preview', route => {
      const snapshot = frame(jpeg);
      if (++calls === 1) {
        const then = Date.now() - 16000;
        snapshot.capturedAt = new Date(then).toISOString();
        snapshot.expiresAt = new Date(then + 30000).toISOString();
      }
      return route.fulfill({ json: snapshot });
    });
    await page.locator('.inbox-card').first().tap();
    await page.tap('#tab-browser');
    await page.waitForSelector('#browser-frame.is-stale');
    assert.match(await page.textContent('#browser-time'), /Old screenshot/);
    let offline = true;
    await page.route('**/api/status', route => route.fulfill(offline ? { status: 503 } : { json: fixture.status }));
    await page.evaluate(() => window.dispatchEvent(new Event('offline')));
    await page.locator('#browser-message').filter({ hasText: 'Offline' }).waitFor();
    assert.ok(await page.isDisabled('#browser-refresh'));
    offline = false;
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    await page.locator('#browser-message').filter({ hasText: 'Reconnected' }).waitFor();
    assert.equal(calls, 1);
    await page.tap('#browser-refresh');
    await page.waitForSelector('#browser-frame:not(.is-stale)');
    assert.equal(calls, 2);
    assert.match(await page.textContent('#browser-time'), /Captured at/);
  });

  mobileTest('a delayed response after leaving a task cannot appear in the next task', async page => {
    const jpeg = await screenshot(page);
    let release;
    const delay = new Promise(resolve => { release = resolve; });
    await page.route('**/browser-preview', async route => {
      await delay;
      await route.fulfill({ json: frame(jpeg) }).catch(() => {}); // The request is normally aborted.
    });
    await page.locator('.inbox-card').first().tap();
    await Promise.all([page.waitForRequest('**/browser-preview'), page.tap('#tab-browser')]);
    await page.tap('#back-inbox-btn');
    await page.locator('.inbox-card').last().tap();
    await page.waitForSelector('.term-line');
    release();
    await page.waitForResponse('**/api/status');
    assert.equal(await page.textContent('#current-ws-name'), 'Another task');
    assert.equal(await page.getAttribute('#browser-image', 'src'), null);
    assert.ok(await page.isHidden('#panel-browser'));
  });
};
