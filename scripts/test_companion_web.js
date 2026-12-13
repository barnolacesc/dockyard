#!/usr/bin/env node
// Automated tests for the Dockyard Mobile Companion PWA core logic and accessibility contracts.
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const core = require(path.join(__dirname, '..', 'Resources', 'Web', 'app.js'));
const htmlSource = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'index.html'), 'utf8');
const jsSource = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'app.js'), 'utf8');
const cssSource = fs.readFileSync(path.join(__dirname, '..', 'Resources', 'Web', 'app.css'), 'utf8');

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

test('ansiToHtml escapes HTML injection payloads cleanly', () => {
  const html = core.ansiToHtml('\x1b[31m<script>alert(1)</script>\x1b[0m');
  assert.ok(!html.includes('<script>'));
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
});

test('index.html, app.js, and app.css honor accessibility and polish contracts', () => {
  // Accessible zoom restored (no user-scalable=no / maximum-scale=1)
  assert.doesNotMatch(htmlSource, /user-scalable\s*=\s*no/i);
  assert.doesNotMatch(htmlSource, /maximum-scale\s*=\s*1/i);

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
