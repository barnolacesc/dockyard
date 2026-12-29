#!/usr/bin/env node
// Automated tests for the Dockyard Mobile Companion PWA core logic and accessibility contracts.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { fixtureHTML, profiles, syntheticStatus, mobileStrings } = require('./companion_fixture');
const { summary, measurementOptions } = require('./measure_companion_mobile');
const { worksheetHTML } = require('./companion_mobile_lab');
require('./companion_browser_preview_tests.js');
require('./companion_browser_control_tests.js');

const core = require(path.join(__dirname, '..', 'Resources', 'Web', 'app.js'));
const continuity = require(path.join(__dirname, '..', 'Resources', 'Web', 'continuity.js'));
const htmlSource = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'index.html'), 'utf8');
const jsSource = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'app.js'), 'utf8');
const cssSource = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'app.css'), 'utf8');

test('English and Catalan Companion strings cover the UI and preserve substitutions', () => {
  function table(language) {
    const file = path.join(__dirname, '..', 'Localization', language + '.lproj', 'MobileCompanion.strings');
    const result = new Map();
    for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
      if (!line || line.startsWith('/*')) continue;
      const [, key, value] = line.match(/^("(?:[^"\\]|\\.)*") = (".*");$/) || [];
      assert.ok(key && value, line);
      assert.ok(!result.has(JSON.parse(key)), 'Duplicate ' + key);
      result.set(JSON.parse(key), JSON.parse(value));
    }
    return result;
  }
  const en = table('en'), ca = table('ca');
  assert.deepEqual(new Set(en.keys()), new Set(ca.keys()));
  const substitutions = value => (value.match(/\{\w+\}/g) || []).sort();
  for (const [key, label] of en) {
    assert.equal(label, key);
    assert.ok(ca.get(key).trim(), key);
    assert.deepEqual(substitutions(label), substitutions(ca.get(key)), key);
  }
  const preview = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'browser-preview.js'), 'utf8');
  const control = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'browser-control.js'), 'utf8');
  for (const [, key] of (jsSource + preview + control).matchAll(/\blocalize\('([^']+)'/g)) assert.ok(en.has(key), key);
  for (const [, one, many] of jsSource.matchAll(/\bcountLabel\([^,]+, '([^']+)', '([^']+)'/g)) {
    assert.ok(en.has(one) && en.has(many), one);
  }
  const fixed = new Set(['Dockyard', 'Aa', 'Ctrl+C', '^C', 'Esc', 'Tab', 'dy_…']);
  for (const [, text] of htmlSource.matchAll(/(?:>|(?:aria-label|title|placeholder|alt)=")([^<>"]+)(?=<|")/g)) {
    const key = text.trim().replaceAll('&amp;', '&');
    if (/[A-Za-z]/.test(key) && !fixed.has(key)) assert.ok(en.has(key), key);
  }
});

test('attention-ordered inbox groups place Needs You first and Offline last', () => {
  const projects = [
    {
      id: '11111111-1111-1111-1111-111111111111',
      name: 'Dockyard',
      workstreams: [
        {
          id: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
          name: 'offline-ws',
          agentState: 'offline',
          tmuxActive: false,
          hasLiveAgent: false,
          lastAccessedAt: '2026-12-13T10:00:00Z'
        },
        {
          id: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2',
          name: 'ready-ws',
          agentState: 'idle',
          tmuxActive: true,
          hasLiveAgent: true,
          lastAccessedAt: '2026-12-13T10:05:00Z'
        },
        {
          id: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa3',
          name: 'working-ws',
          agentState: 'working',
          tmuxActive: true,
          hasLiveAgent: true,
          agentStateUpdatedAt: '2026-12-13T10:08:00Z'
        },
        {
          id: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa4',
          name: 'blocked-ws',
          taskDescription: 'Fix login redirect loop',
          agentState: 'waiting',
          tmuxActive: true,
          hasLiveAgent: true,
          agentStateUpdatedAt: '2026-12-13T10:09:00Z'
        }
      ]
    }
  ];

  const { sections, counts, totalVisible } = core.buildInboxGroups(projects, {}, 'all');
  assert.equal(totalVisible, 4);
  assert.deepEqual(
    sections.map(s => s.bucket),
    ['needs_you', 'working', 'ready', 'offline']
  );
  assert.equal(sections[0].items[0].title, 'Fix login redirect loop');
  assert.equal(sections[0].items[0].unread, true);
  assert.equal(counts.needs_you, 1);
  assert.equal(counts.unreadNeedsYou, 1);
  assert.equal(counts.working, 1);
  assert.equal(counts.ready, 1);
  assert.equal(counts.offline, 1);

  const onlyNeedsYou = core.buildInboxGroups(projects, {}, 'needs_you');
  assert.equal(onlyNeedsYou.sections.length, 1);
  assert.equal(onlyNeedsYou.sections[0].bucket, 'needs_you');
});

test('unread attention state persists across refresh and resets on a new waiting turn', () => {
  const wsTurn1 = {
    id: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1',
    agentState: 'waiting',
    agentStateUpdatedAt: '2026-12-13T10:00:00Z'
  };

  let seen = {};
  assert.equal(core.isWorkstreamUnread(wsTurn1, seen), true);

  // User opens the task -> mark seen
  seen = core.markAttentionSeen(wsTurn1, seen);
  // Simulated reload with persisted seen map
  const reloadedSeen = JSON.parse(JSON.stringify(seen));
  assert.equal(core.isWorkstreamUnread(wsTurn1, reloadedSeen), false);

  // A new waiting turn arrives later with a newer updatedAt
  const wsTurn2 = {
    id: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1',
    agentState: 'waiting',
    agentStateUpdatedAt: '2026-12-13T10:12:00Z'
  };
  assert.equal(core.isWorkstreamUnread(wsTurn2, reloadedSeen), true);
});

test('a fresh phone follows the Mac once, then restores its own task, tab or explicit inbox', () => {
  const mac = 'aaaaaaaa-1111-2222-3333-444444444444';
  const phone = 'bbbbbbbb-1111-2222-3333-444444444444';
  const stored = new Map();
  const storage = { getItem: key => stored.get(key) ?? null, setItem: (key, value) => stored.set(key, value) };
  let page = continuity.create(storage);
  assert.equal(page.resolve(mac.toUpperCase()).id, mac);
  assert.equal(page.resolve(phone), null, 'a later selection on the Mac must not redirect the phone');
  page.remember('task', phone, 'overview', 'working');
  const confirmed = Date.now() - 60000;
  page.rememberConfirmation(confirmed);
  page = continuity.create(storage);
  assert.equal(page.filter, 'working');
  assert.equal(page.lastConfirmedAt, confirmed);
  assert.ok(core.isSnapshotStale(page.lastConfirmedAt));
  assert.deepEqual(page.resolve(mac), { view: 'task', id: phone, tab: 'overview' });
  page.remember('home', null, null, 'needs_you');
  page = continuity.create(storage);
  assert.equal(page.resolve(mac).view, 'home');
  assert.equal(page.filter, 'needs_you');
  assert.equal(page.resolve(phone), null);
});

test('notification and history intent survive incomplete snapshots and take priority over saved choices', () => {
  const id = 'aaaaaaaa-1111-2222-3333-444444444444';
  const saved = 'bbbbbbbb-1111-2222-3333-444444444444';
  const storage = { getItem: () => JSON.stringify({ view: 'task', id: saved, tab: 'overview' }) };
  for (const hash of ['#task/' + id, '#task-' + id.toUpperCase()]) {
    const page = continuity.create(storage, hash);
    for (const invalid of [null, {}, { projects: [null] }, { projects: [{ workstreams: [{ id: 'bad' }] }] }]) {
      assert.equal(continuity.validSnapshot(invalid), false);
    }
    const snapshot = { projects: [{ workstreams: [{ id }] }] };
    assert.ok(continuity.validSnapshot(snapshot));
    assert.equal(page.missingTarget({ projects: [{ workstreams: [{ id: saved }] }] }), true);
    assert.equal(page.missingTarget(snapshot), false);
    assert.deepEqual(page.resolve(saved), { view: 'task', id, tab: null, explicit: true });
    assert.equal(page.resolve(saved), null);
    page.link('#task/' + saved);
    page.link('#task/' + id);
    assert.equal(page.resolve(saved).id, id, 'the latest tap wins');
    page.link('#task/' + id);
    page.remember('home', null, null, 'all');
    assert.equal(page.resolve(id), null, 'Back cancels a queued link');
  }
  const reload = continuity.create(storage, '#task/' + id, { dockyardTask: id, tab: 'overview' });
  assert.deepEqual(reload.resolve(saved), { view: 'task', id, tab: 'overview', explicit: false });
  for (const hash of ['#task/../other', '#task/' + id + '?token=private', '#task-bad']) {
    assert.equal(continuity.create(storage, hash).resolve(saved).view, 'home');
  }
  const unavailable = { getItem() { throw new Error('private'); }, setItem() { throw new Error('full'); } };
  const page = continuity.create(unavailable, '#task/' + id);
  assert.equal(page.resolve(saved).id, id);
  assert.doesNotThrow(() => page.remember('task', id, 'terminal', 'all'));
});

test('Mac receipts override legacy seen state and failed tasks never offer approval controls', () => {
  const inbox = { turn: 'waiting:1', muted: true, unread: false, failed: false };
  const ws = { id: 'aaaaaaaa-1111-2222-3333-444444444444', agentState: 'waiting', inbox };
  const seen = core.markAttentionSeen(ws, {});
  assert.ok(continuity.validInbox(inbox));
  assert.equal(continuity.validInbox({ ...inbox, muted: 1 }), false);
  assert.equal(core.isWorkstreamUnread(ws, {}), false);
  inbox.unread = true;
  assert.ok(core.isWorkstreamUnread(ws, seen));
  assert.equal(core.buildInboxGroups([{ workstreams: [ws] }], seen).counts.unreadNeedsYou, 1);
  ws.agentState = 'idle';
  inbox.failed = true;
  assert.equal(core.classifyWorkstream(ws), 'needs_you');
  assert.match(core.resolveStatusCopy(ws).explanation, /error/);
  assert.equal(core.canShowApprovalControls(ws, { hasApprovalPrompt: true }), false);
  inbox.failed = false;
  assert.equal(core.classifyWorkstream(ws), 'ready');
  assert.ok(core.isWorkstreamUnread(ws, seen), 'an ordinary task can be marked unread');
});

test('reload preserves the exact retry ID for unconfirmed replies and does not replay decisions', () => {
  const input = { clientMessageId: 'original', status: 'pending', retryPayload: { type: 'input', text: 'a reply' } };
  const action = { clientMessageId: 'action', status: 'pending', retryPayload: { type: 'action', action: 'approve' } };
  const delivered = { clientMessageId: 'confirmed', status: 'delivered' };
  const recovered = continuity.recoverOutbox([null, {}, input, action, delivered]);
  assert.equal(recovered.length, 3);
  assert.ok(recovered[0].unconfirmed);
  assert.equal(recovered[0].status, 'failed');
  assert.equal(recovered[0].retryPayload.text, input.retryPayload.text);
  assert.equal(recovered[1].retryPayload, null);
  assert.deepEqual(recovered[2], delivered);
  const tracker = core.createReplyIdTracker(() => 'fresh');
  tracker.restore('task', recovered[0].retryPayload.text, recovered[0].clientMessageId);
  assert.equal(tracker.getOrCreateId('task', 'a reply'), 'original');
  assert.equal(tracker.getOrCreateId('task', 'an edit'), 'fresh');
});

test('approval controls are gated on waiting state, live tmux, and provider capability or prompt', () => {
  const claudeWaiting = {
    agentState: 'waiting',
    tmuxActive: true,
    capabilities: { supportsLivePermissionControl: true }
  };
  assert.equal(core.canShowApprovalControls(claudeWaiting, null), true);

  const offlineWaiting = {
    agentState: 'waiting',
    tmuxActive: false,
    capabilities: { supportsLivePermissionControl: true }
  };
  assert.equal(core.canShowApprovalControls(offlineWaiting, { hasApprovalPrompt: true }), false);

  const opencodeNoPrompt = {
    agentState: 'waiting',
    tmuxActive: true,
    capabilities: { supportsLivePermissionControl: false }
  };
  assert.equal(core.canShowApprovalControls(opencodeNoPrompt, { hasApprovalPrompt: false }), false);
  assert.equal(core.canShowApprovalControls(opencodeNoPrompt, { hasApprovalPrompt: true }), true);
  assert.equal(core.canShowApprovalControls(
    {...opencodeNoPrompt, agentStateUpdatedAt: '2026-12-10T10:00:00Z'},
    {hasApprovalPrompt: true, capturedAt: '2026-12-10T09:00:00Z'}
  ), false);

  const working = {
    agentState: 'working',
    tmuxActive: true,
    capabilities: { supportsLivePermissionControl: true }
  };
  assert.equal(core.canShowApprovalControls(working, { hasApprovalPrompt: true }), false);
});

test('reply idempotency tracker reuses ID on retry and generates new ID on edit or after clear', () => {
  let seq = 0;
  const tracker = core.createReplyIdTracker(() => `msg-${++seq}`);
  const wsId = 'cccccccc-cccc-cccc-cccc-ccccccccccc1';

  const firstId = tracker.getOrCreateId(wsId, 'Run the tests');
  const retryId = tracker.getOrCreateId(wsId, 'Run the tests');
  assert.equal(firstId, 'msg-1');
  assert.equal(retryId, 'msg-1', 'Retrying identical payload must reuse clientMessageId');

  const editedId = tracker.getOrCreateId(wsId, 'Run the tests and lint');
  assert.equal(editedId, 'msg-2', 'Editing draft must assign a fresh clientMessageId');

  tracker.clear(wsId);
  const afterSuccessId = tracker.getOrCreateId(wsId, 'Run the tests and lint');
  assert.equal(afterSuccessId, 'msg-3', 'Sending same text again after confirmed delivery gets a new ID');
});

test('truthful status copy distinguishes unknown hookless CLIs and offline sessions', () => {
  const opencode = core.resolveStatusCopy({
    agentState: 'unknown',
    tmuxActive: true,
    hasLiveAgent: false,
    codingCLIName: 'OpenCode'
  });
  assert.equal(opencode.pillClass, 'unknown');
  assert.match(opencode.explanation, /not available/i);

  const offline = core.resolveStatusCopy({
    agentState: 'offline',
    tmuxActive: false,
    hasLiveAgent: false
  });
  assert.equal(offline.pillClass, 'offline');
  assert.equal(offline.pillLabel, 'Offline');
});

test('stale detection and relative time formatting behave deterministically', () => {
  const now = 1_790_000_000_000;
  assert.equal(core.isSnapshotStale(now - 5000, now, 15000), false);
  assert.equal(core.isSnapshotStale(now - 20000, now, 15000), true);
  assert.equal(core.formatRelativeTime(now - 2000, now), 'Just now');
  assert.equal(core.formatRelativeTime(now - 42000, now), '42s ago');
  assert.equal(core.formatRelativeTime(now - 180000, now), '3m ago');
});

test('#296 only confirmed data can show an empty inbox or a live connection', () => {
  const now = 100000;
  const known = { connected: true, wsState: 'live', lastConfirmedAt: now - 1500 };
  assert.equal(core.connectionMode({ ...known, lastConfirmedAt: 0 }, now), 'offline');
  assert.equal(core.connectionMode({ connected: false, wsState: 'connecting' }, now), 'connecting');
  assert.equal(core.connectionMode(known, now), 'live');
  assert.equal(core.connectionMode({ ...known, wsState: 'connected' }, now), 'connected');
  assert.equal(core.connectionMode(known, now + 15000), 'stale');
  assert.equal(core.connectionMode({ ...known, connected: false }, now), 'offline');
  assert.equal(core.connectionMode({ ...known, wsState: 'unauthorized' }, now), 'unauthorized');
  for (const data of [null, {}, { projects: null }, { projects: [null] }, { projects: [{}] }]) {
    assert.equal(continuity.validSnapshot(data), false);
  }
  assert.equal(continuity.validSnapshot({ projects: [] }), true);
  assert.equal(continuity.validSnapshot(syntheticStatus()), true);
});

test('#296 the 2s poll backs off for fresh socket snapshots and resumes if they stop', () => {
  assert.equal(core.hasLiveSnapshots(0, 1000), false);
  assert.equal(core.hasLiveSnapshots(2000, 1000), false);
  assert.equal(core.hasLiveSnapshots(1000, 5999), true);
  assert.equal(core.hasLiveSnapshots(1000, 6000), false);
  let latest = 0, polls = 0;
  for (let at = 500; at <= 60000; at += 500) {
    if (at % 1500 === 0) latest = at;
    if (at % 2000 === 0 && !core.hasLiveSnapshots(latest, at)) polls++;
  }
  assert.equal(polls, 0);
});

test('#296 pairing errors use localized reasons and safe Retry-After values, never server copy', () => {
  const context = { DOCKYARD_STRINGS: mobileStrings('ca') };
  vm.runInNewContext(jsSource, context);
  const ca = context.DockyardCompanionCore;
  assert.match(ca.pairingFailure(400, { reason: 'invalid_format' }), /6 dígits/);
  assert.match(ca.pairingFailure(401, { reason: 'invalid_code', error: 'ignored' }), /caducat/);
  assert.match(ca.pairingFailure(429, { reason: 'rate_limited', retryAfter: 30 }), /Espera 30 s/);
  assert.match(core.pairingFailure(429, null, '17'), /Wait 17 s/);
  for (const retry of ['invalid', -3, 0, 0.1, null]) {
    assert.match(core.pairingFailure(429, { retryAfter: retry }), /Wait a moment/);
  }
  for (const status of [0, 200, 403, 502]) {
    const message = ca.pairingFailure(status, { error: 'ignored' });
    assert.match(message, /ajuda de connexió/);
    assert.doesNotMatch(message, /ignored/);
  }
});

function assertSingleInlineScript(page) {
  const lower = page.toLowerCase();
  assert.equal(lower.split('<script').length, 2);
  assert.equal(lower.split('</script').length, 2);
  const start = page.indexOf('<script>');
  const end = page.indexOf('</script>');
  assert.ok(start >= 0 && end > start);
  assert.doesNotThrow(() => new vm.Script(page.slice(start + '<script>'.length, end)));
}

test('#296 the phone measurement fixture is self-contained, synthetic and disconnected from device services', () => {
  const { projects } = syntheticStatus();
  assert.equal(core.buildInboxGroups(projects, {}, 'all').totalVisible, 24);
  for (const name of Object.keys(profiles)) {
    const page = fixtureHTML(name, 'ca');
    assert.match(page, /<html lang="ca">/);
    assert.match(page, /connect-src 'none'/);
    assert.equal(page.toLowerCase().includes('<link '), false);
    assertSingleInlineScript(page);
    assert.ok(page.indexOf('window.fetch = async') < page.indexOf('function apiFetch('));
    assert.match(page, /window.WebSocket = class/);
    assert.match(page, /Object.defineProperty\(navigator, 'serviceWorker'/);
  }
  assert.throws(() => fixtureHTML('unknown'));
  assert.throws(() => fixtureHTML('wifi', 'unknown'));
  assert.doesNotMatch(jsSource, /companionTimings|sendBeacon/);
  assert.deepEqual(summary([9, 3, 6, 8]), { min: 3, median: 7, max: 9 });
  assert.deepEqual(summary([200, 70, 90]), { min: 70, median: 90, max: 200 });
});

test('#296 measurements can run one profile, viewport and language without changing the default matrix', () => {
  assert.deepEqual(measurementOptions([]), {
    count: 5, compare: false, language: 'en', sizes: [[320, 568], [393, 852], [430, 932]], names: Object.keys(profiles)
  });
  assert.deepEqual(measurementOptions(['3', '--compare-main', '--language', 'ca', '--viewport', '393x852', '--profile', 'degraded']), {
    count: 3, compare: true, language: 'ca', sizes: [[393, 852]], names: ['degraded']
  });
  for (const args of [['0'], ['2', '3'], ['--language', 'unknown'], ['--profile', 'fast'], ['--viewport', '393']]) {
    assert.throws(() => measurementOptions(args));
  }
});

test('#296 device worksheets only link local, language-matched lab pages and never submit or save input', () => {
  for (const language of ['en', 'ca']) {
    const page = worksheetHTML(language, 'abc1234');
    const suffix = language === 'ca' ? '-ca.html' : '.html';
    const links = [...page.matchAll(/href="([^"]+)"/g)].map(match => match[1]);
    assert.deepEqual(links, [
      language === 'ca' ? 'index.html' : 'index-ca.html',
      ...Object.keys(profiles).flatMap(name => [name + suffix, name + suffix + '#manual']),
      'wifi' + suffix + '#expired'
    ]);
    assert.ok(page.includes('<html lang="' + language + '">'));
    assert.match(page, /abc1234/);
    assert.match(page, /connect-src 'none'/);
    assert.match(page, /form-action 'none'/);
    assert.equal(page.match(/rel="noopener noreferrer"/g).length, links.length);
    assert.equal(page.match(/inputmode="numeric"/g).length, 30);
    assert.doesNotMatch(page, /storage|fetch\(|sendBeacon|XMLHttpRequest|WebSocket|clipboard|<form|<iframe|https?:\/\//i);
    assertSingleInlineScript(page);
  }
  assert.throws(() => worksheetHTML('unknown', 'abc1234'));
  assert.throws(() => worksheetHTML('ca', '<script>'));
});

test('ansiToHtml escapes HTML injection payloads cleanly', () => {
  const html = core.ansiToHtml('\x1b[31m<script>alert(1)</script>\x1b[0m');
  assert.ok(!html.includes('<script>'));
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
});

test('wrapped terminal preserves words, prompts, diffs and OSC link labels without nested scrollers', () => {
  const capture = [
    '\x1b[36m╭' + '─'.repeat(90) + '╮\x1b[m',
    '│  A question about deployment?                                  │',
    '\x1b[48;2;17;45;33m   81 \x1b[32m+  Text(title).lineLimit(2)      \x1b[0m',
    '\x1b]8;;https://example.com/\x1b\\docs <a>\x1b]8;;\x1b\\',
    '✓ Canvis desats 🚀', '', '  '
  ].join('\r\n');
  const wrapped = core.ansiToHtml(capture);
  assert.match(wrapped, /term-divider/);
  assert.match(wrapped, /│  A question about deployment\? │/);
  assert.match(wrapped, /term-change/);
  assert.match(wrapped.replaceAll('<wbr>', ''), /Text\(title\)\.lineLimit\(2\)/);
  assert.match(wrapped, /docs &lt;a&gt;/);
  assert.match(wrapped, /✓ Canvis desats 🚀<\/div>$/);
  assert.doesNotMatch(wrapped, /term-art|font-size|https:|<a>|\x1b/);
  const raw = core.ansiToHtml(capture, false);
  assert.match(raw, /╭─{90}╮/);
  assert.match(raw, /deployment\? {34}│/);
  assert.doesNotMatch(raw, /term-divider|term-change|<wbr>/);
});

test('SGR colors survive joined lines and individual resets without leaking between captures', () => {
  const html = core.ansiToHtml('\x1b[1;31mone\ntwo\x1b[22mthree\x1b[39mfour\n\x1b[38;5;4mfive');
  assert.match(html, /class="ansi-bold" style="color: rgb\(255,123,114\);">two/);
  assert.match(html, /<span style="color: rgb\(255,123,114\);">three<\/span>four/);
  assert.match(html, /rgb\(88,166,255\);">five/);
  assert.match(core.ansiToHtml('\x1b[38;5;114msix'), /rgb\(135,215,135\)/);
  assert.doesNotMatch(core.ansiToHtml('new pane'), /ansi-|style=/);
  assert.doesNotMatch(core.ansiToHtml('\x1b[38;2;400;10;20mtext'), /rgb|undefined/);
});

test('tmux underline variants and colors never swallow text or turn RGB channels into attributes', () => {
  const pane = '\x1b[4:3mChange\n\x1b[58;2;1;3;7mMore\x1b[4:0m done\n\x1b[38:2::240:42:44mRed';
  for (const wrap of [true, false]) {
    const html = core.ansiToHtml(pane, wrap);
    assert.match(html, /class="ansi-underline">Change/);
    assert.match(html, /class="ansi-underline">More<\/span> done/);
    assert.match(html, /rgb\(240,42,44\);">Red/);
    assert.doesNotMatch(html, /\x1b|ansi-italic|ansi-bold|undefined/);
  }
});

test('terminal text keeps readable color pairs across light, dark, dim and reversed selections', () => {
  const luma = rgb => rgb.split(',').reduce((total, channel, index) => {
    const c = Number(channel) / 255;
    const linear = c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
    return total + linear * [0.2126, 0.7152, 0.0722][index];
  }, 0.05);
  const samples = ['7;37', '38;2;85;20;21;48;2;60;30;35', '48;2;248;248;250'];
  for (let n = 0; n < 256; n++) {
    samples.push('2;38;5;' + n, '48;5;' + n, '38;5;' + n + ';48;5;' + n);
  }
  for (const code of samples) {
    const html = core.ansiToHtml('\x1b[' + code + 'mText');
    const fg = luma(html.match(/"color: rgb\(([\d,]+)\)/)[1]);
    const bg = luma(html.match(/background-color: rgb\(([\d,]+)\)/)?.[1] || '5,7,10');
    assert.ok(Math.max(fg / bg, bg / fg) >= 4.5, 'Insufficient contrast for SGR ' + code);
  }
});

test('old tiny font settings migrate to a readable default and terminal keys send only the intended bytes', () => {
  for (const bad of [null, '', '10.5', '11.5', '100', '14px', Infinity]) {
    assert.equal(core.terminalFontSize(bad), 14);
  }
  for (const n of [12, 16, 20]) assert.equal(core.terminalFontSize(String(n)), n);
  for (const [key, text] of Object.entries({up: '\x1b[A', down: '\x1b[B', tab: '\t', esc: '\x1b'})) {
    assert.deepEqual(core.terminalKeyInput(key), {text, pressEnter: false});
  }
  assert.deepEqual(core.terminalKeyInput('enter'), {text: '', pressEnter: true});
  for (const unknown of ['ctrl-c', '__proto__', 'constructor']) assert.equal(core.terminalKeyInput(unknown), null);
});

test('attention previews show the current question, never a previous turn or a disconnected session', () => {
  const ws = {agentState: 'waiting', tmuxActive: true, agentStateUpdatedAt: '2026-12-10T10:00:00Z'};
  const activity = {
    capturedAt: '2026-12-10T10:00:01Z',
    summaryLine: 'Press Enter to confirm',
    milestones: [{kind: 'prompt', title: 'Run tests?'}, {kind: 'progress', title: 'Press Enter to confirm'}]
  };
  assert.equal(core.waitingPreview(ws, activity), 'Run tests?');
  assert.equal(core.waitingPreview({...ws, agentState: 'working'}, activity), '');
  assert.equal(core.waitingPreview({...ws, tmuxActive: false}, activity), '');
  assert.equal(core.waitingPreview(ws, {...activity, capturedAt: '2026-12-10T09:00:00Z'}), '');
});

test('index.html, app.js, and app.css honor accessibility and polish contracts', () => {
  // Accessible zoom restored (no user-scalable=no / maximum-scale=1)
  assert.doesNotMatch(htmlSource, /user-scalable\s*=\s*(?:no|0)/i);
  assert.doesNotMatch(htmlSource, /maximum-scale\s*=/i);

  // Closed sidebar drawer stays inert and aria-hidden (PR #290 parity)
  assert.match(htmlSource, /id="sidebar-drawer"[^>]*aria-hidden="true"[^>]*inert/);
  assert.match(htmlSource, /id="menu-btn"[^>]*aria-controls="sidebar-drawer"[^>]*aria-expanded="false"/);

  // No native blocking dialogs in app.js
  assert.doesNotMatch(jsSource, /\b(?:window\.)?(?:alert|confirm|prompt)\s*\(/);

  // No `transition: all` in CSS and reduced-motion support present
  assert.doesNotMatch(cssSource, /transition\s*:\s*all\b/i);
  assert.match(cssSource, /prefers-reduced-motion:\s*reduce/);
});

test('P0.3 external URL validation rejects non-http(s) protocols and untrusted git hosts', () => {
  assert.equal(core.isSafeExternalUrl('https://github.com/barnolacesc/dockyard/pull/297'), true);
  assert.equal(core.isSafeExternalUrl('http://localhost:3000'), true);
  assert.equal(core.isSafeExternalUrl('javascript:alert(1)'), false);
  assert.equal(core.isSafeExternalUrl('data:text/html,<script>alert(1)</script>'), false);
  assert.equal(core.isSafeExternalUrl(''), false);

  assert.equal(
    core.sanitizeGitHostUrl('https://github.com/barnolacesc/dockyard/pull/297'),
    'https://github.com/barnolacesc/dockyard/pull/297'
  );
  assert.equal(
    core.sanitizeGitHostUrl('https://github.com/barnolacesc/dockyard/tree/feat/companion-activity-timeline'),
    'https://github.com/barnolacesc/dockyard/tree/feat/companion-activity-timeline'
  );
  assert.equal(core.sanitizeGitHostUrl('http://github.com/barnolacesc/dockyard/pull/297'), null);
  assert.equal(core.sanitizeGitHostUrl('https://evil.example/phish'), null);
  assert.equal(core.sanitizeGitHostUrl('https://github.com.evil.example/pull/1'), null);
  assert.equal(core.sanitizeGitHostUrl('https://user:pass@github.com/barnolacesc/dockyard'), null);
  assert.equal(core.sanitizeGitHostUrl('javascript:alert(1)'), null);

  // Prototype-pollution keys ignored by markAttentionSeen
  const seen = core.markAttentionSeen({ id: '__proto__', agentState: 'waiting', agentStateUpdatedAt: '2026-12-13T10:00:00Z' }, {});
  assert.equal(Object.prototype.polluted, undefined);
  assert.equal(seen['__proto__'], undefined);
});

test('P0.3 PR checks badge and outcome evidence detection behave truthfully', () => {
  assert.deepEqual(
    core.formatChecksBadge({ checksSummary: 'passed', checksPassed: 4, checksTotal: 4 }),
    { tone: 'passed', label: 'Checks 4/4' }
  );
  assert.deepEqual(
    core.formatChecksBadge({ checksSummary: 'failed', checksFailed: 1, checksTotal: 4 }),
    { tone: 'failed', label: '1 check failed' }
  );
  assert.deepEqual(
    core.formatChecksBadge({ checksSummary: 'unknown', checksTotal: 0 }),
    { tone: 'unknown', label: 'Checks unavailable' }
  );

  assert.equal(core.hasOutcomeEvidence({ commitsAhead: 0, uncommittedCount: 0, listeningPorts: [] }), false);
  assert.equal(core.hasOutcomeEvidence({ commitsAhead: 2, uncommittedCount: 0 }), true);
  assert.equal(core.hasOutcomeEvidence({ pr: { number: 297 } }), true);
});

test('P0.3 provider truth note flags unavailable hooks without fabricating helpers', () => {
  assert.equal(
    core.resolveProviderTruthNote(
      { agentState: 'working', codingCLIName: 'Claude Code', capabilities: { reportsMainAgentState: true, reportsSubagentState: true } },
      { codingCLIName: 'Claude Code', stateReporting: 'hooks', subagentReporting: 'verified' }
    ),
    null
  );

  const codexNote = core.resolveProviderTruthNote(
    { agentState: 'working', codingCLIName: 'Codex' },
    { codingCLIName: 'Codex', stateReporting: 'hooks', subagentReporting: 'unavailable' }
  );
  assert.match(codexNote, /Subagent breakdown is unavailable for Codex/i);

  const opencodeNote = core.resolveProviderTruthNote(
    { agentState: 'unknown', codingCLIName: 'OpenCode' },
    { codingCLIName: 'OpenCode', stateReporting: 'unavailable', subagentReporting: 'unavailable' }
  );
  assert.match(opencodeNote, /does not report lifecycle or helper hooks/i);
});

test('6-digit pairing code input normalization, formatting, and modal markup', () => {
  assert.equal(core.normalizePairingCodeInput('482 917'), '482917');
  assert.equal(core.normalizePairingCodeInput('48a2-91799'), '482917');
  assert.equal(core.formatPairingCodeInput('482'), '482');
  assert.equal(core.formatPairingCodeInput('4829'), '482 9');
  assert.equal(core.formatPairingCodeInput('482917'), '482 917');
  assert.equal(core.formatPairingCodeInput('482-917999'), '482 917');

  assert.match(htmlSource, /id="pair-code-input"[^>]*inputmode="numeric"/);
  assert.match(htmlSource, /id="pair-code-input"[^>]*autocomplete="one-time-code"/);
  assert.match(htmlSource, /id="token-fallback-details"/);
  assert.match(htmlSource, /id="token-input"/);
});

// Exercise the actual service worker without permission prompts or a push provider.
function pushWorker(windows = []) {
  const handlers = {};
  const shown = [], opened = [];
  const self = {
    location: new URL('https://companion.example.com/sw.js'),
    addEventListener: (name, handler) => { handlers[name] = handler; },
    registration: {
      showNotification: async (title, options) => { shown.push({ title, ...options }); }
    },
    clients: {
      matchAll: async () => windows,
      openWindow: async url => { opened.push(url); }
    }
  };
  require('node:vm').runInNewContext(
    fs.readFileSync(path.join(__dirname, '../Resources/Web/sw.js'), 'utf8'), { self, URL }
  );
  async function fire(name, event) {
    let pending;
    handlers[name]({ ...event, waitUntil(task) { pending = task; } });
    assert.ok(pending, name + ' must keep the worker alive');
    await pending;
  }
  return {
    shown, opened,
    push: data => fire('push', { data }),
    click: data => fire('notificationclick', { notification: { data, close() {} } })
  };
}

test('the push worker always shows an alert and opens the precise Companion task from a cold start', async () => {
  const worker = pushWorker();
  const id = 'aaaaaaaa-1111-2222-3333-444444444444';
  const content = { title: 'Project', body: 'Needs input', tag: 'dockyard-' + id };
  for (const payload of [
    { ...content, workstreamId: id, url: '/#task-' + id },
    { web_push: 8030, notification: { ...content, navigate: 'https://other.example/' }, workstreamId: id }
  ]) {
    await worker.push({ json: () => payload });
    const note = worker.shown.at(-1);
    assert.equal(note.title, content.title);
    assert.equal(note.body, content.body);
    assert.equal(note.tag, content.tag);
    assert.notEqual(note.renotify, true);
    await worker.click(note.data);
    assert.equal(worker.opened.at(-1), 'https://companion.example.com/#task/' + id);
  }
  await worker.push(null);
  await worker.push({ json() { throw new Error('not JSON'); }, text: () => 'A text alert' });
  assert.equal(worker.shown.length, 4);
  assert.equal(worker.shown.at(-1).body, 'A text alert');
  await worker.click({ url: '//other.example/', workstreamId: '../other' });
  assert.equal(worker.opened.at(-1), 'https://companion.example.com/');
});

test('a tap reuses the open Companion and can recover from a suspended window', async () => {
  const id = 'aaaaaaaa-1111-2222-3333-444444444444';
  const messages = [];
  const gone = { url: 'https://companion.example.com/', focus: async () => { throw new Error('closed'); } };
  const working = {
    url: 'https://companion.example.com/#task/other',
    focus: async () => messages.push('focused'),
    postMessage: message => messages.push(message.workstreamId)
  };
  const unrelated = { ...working, url: 'https://companion.example.com/another-app', focus: async () => messages.push('wrong page') };
  const worker = pushWorker([unrelated, gone, working]);
  await worker.click({ workstreamId: id.toUpperCase() });
  assert.deepEqual(messages, ['focused', id]);
  assert.deepEqual(worker.opened, []);
  const cold = pushWorker([gone]);
  await cold.click({ workstreamId: id });
  assert.deepEqual(cold.opened, ['https://companion.example.com/#task/' + id]);
});
