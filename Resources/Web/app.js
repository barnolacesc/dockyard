// Dockyard Mobile Companion — Task-First Client Application
// Implements P0.1 (Task-first Needs You inbox) and P0.2 (Reliable idempotent reply loop).

(function(globalScope) {
  'use strict';

  // =========================================================================
  // Pure Core Logic (also exported for Node automated tests)
  // =========================================================================

  const UUID_REGEX = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;
  const TOKEN_REGEX = /^[a-zA-Z0-9_-]{1,128}$/;
  const ALLOWED_ACTIONS = ['approve', 'deny', 'interrupt'];
  const BUCKET_ORDER = ['needs_you', 'working', 'ready', 'offline'];

  const strings = globalScope?.DOCKYARD_STRINGS || {};
  function localize(key, values) {
    const text = Object.hasOwn(strings, key) ? strings[key] : key;
    if (!values) return text;
    return text.replace(/\{(\w+)\}/g, (match, name) => Object.hasOwn(values, name) ? values[name] : match);
  }

  function countLabel(count, singular, plural) {
    return localize(count === 1 ? singular : plural, { count });
  }

  function validateWorkstreamId(id) {
    if (typeof id !== 'string' || !UUID_REGEX.test(id)) {
      throw new Error('Invalid workstream ID');
    }
    return id;
  }

  function validateProjectId(id) {
    if (typeof id !== 'string' || !UUID_REGEX.test(id)) {
      throw new Error('Invalid project ID');
    }
    return id;
  }

  function validateAction(action) {
    if (!ALLOWED_ACTIONS.includes(action)) {
      throw new Error('Invalid action');
    }
    return action;
  }

  function isValidToken(token) {
    return typeof token === 'string' && TOKEN_REGEX.test(token.trim());
  }

  function normalizePairingCodeInput(raw) {
    if (typeof raw !== 'string') return '';
    return raw.replace(/\D+/g, '').slice(0, 6);
  }

  function formatPairingCodeInput(raw) {
    const digits = normalizePairingCodeInput(raw);
    if (digits.length <= 3) return digits;
    return `${digits.slice(0, 3)} ${digits.slice(3)}`;
  }

  // The Mac supplies a machine-readable reason. A proxy may instead return
  // HTML or an unrelated error, which should never be read out as a bad code.
  function pairingFailure(status, data, retryAfter) {
    if (status === 429 || data?.reason === 'rate_limited') {
      const seconds = Number(data?.retryAfter ?? retryAfter);
      if (Number.isSafeInteger(seconds) && seconds > 0) {
        return localize('Too many attempts. Wait {seconds} s, then enter the new code shown on your Mac.', { seconds });
      }
      return localize('Too many attempts. Wait a moment, then check your Mac for a new code.');
    }
    if (data?.reason === 'invalid_format') return localize('Enter all 6 digits shown in Dockyard on your Mac.');
    if (status === 401 || data?.reason === 'invalid_code') {
      return localize('Code incorrect or expired. Use the latest code or generate a new one on your Mac.');
    }
    return localize('Could not reach Dockyard. Open Connection help to check your network and address.');
  }

  function connectionMode({ connected, wsState, lastConfirmedAt }, now = Date.now()) {
    if (wsState === 'unauthorized') return 'unauthorized';
    if (!connected || !lastConfirmedAt) return wsState === 'connecting' ? 'connecting' : 'offline';
    if (isSnapshotStale(lastConfirmedAt, now)) return 'stale';
    return wsState === 'live' ? 'live' : 'connected';
  }

  // The server sends a full snapshot every 1.5 s. A socket handshake or
  // pong alone is not evidence that the inbox is up to date.
  function hasLiveSnapshots(lastSocketSnapshotAt, now = Date.now()) {
    return lastSocketSnapshotAt > 0 && now >= lastSocketSnapshotAt && now - lastSocketSnapshotAt < 5000;
  }

  function generateClientMessageId() {
    if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
      return crypto.randomUUID();
    }
    const rand = Math.random().toString(16).slice(2, 10);
    return `msg-${Date.now().toString(16)}-${rand}`;
  }

  function classifyWorkstream(ws) {
    if (!ws || typeof ws !== 'object') return 'offline';
    const state = ws.agentState || 'offline';
    if (state === 'waiting' || ws.inbox?.failed) return 'needs_you';
    if (state === 'working') return 'working';
    if (state === 'offline') return 'offline';
    if (ws.tmuxActive === false && ws.hasLiveAgent === false) return 'offline';
    return 'ready';
  }

  function workstreamDisplayTitle(ws) {
    if (!ws) return localize('Unnamed task');
    const desc = typeof ws.taskDescription === 'string' ? ws.taskDescription.trim() : '';
    if (desc) {
      const firstLine = desc.split(/\r?\n/).map(l => l.trim()).find(Boolean) || '';
      if (firstLine) {
        return firstLine.length > 92 ? firstLine.slice(0, 91).trimEnd() + '…' : firstLine;
      }
    }
    return ws.name || localize('Unnamed task');
  }

  function attentionSignature(ws) {
    if (!ws || ws.agentState !== 'waiting') return null;
    if (ws.agentStateUpdatedAt) {
      return `waiting:${ws.agentStateUpdatedAt}`;
    }
    return 'waiting:live';
  }

  function isWorkstreamUnread(ws, seenMap) {
    if (typeof ws?.inbox?.unread === 'boolean') return ws.inbox.unread;
    const sig = attentionSignature(ws);
    if (!sig) return false;
    return !seenMap || seenMap[ws.id] !== sig;
  }

  function markAttentionSeen(ws, seenMap) {
    const next = Object.create(null);
    if (seenMap && typeof seenMap === 'object') {
      for (const [key, val] of Object.entries(seenMap)) {
        if (key !== '__proto__' && key !== 'constructor' && key !== 'prototype') {
          next[key] = val;
        }
      }
    }
    const sig = attentionSignature(ws);
    if (ws && typeof ws.id === 'string' && ws.id && ws.id !== '__proto__' && ws.id !== 'constructor' && ws.id !== 'prototype' && sig) {
      next[ws.id] = sig;
    }
    return next;
  }

  function parseTimestampMs(iso) {
    if (!iso) return 0;
    const ms = Date.parse(iso);
    return Number.isFinite(ms) ? ms : 0;
  }

  function buildInboxGroups(projects, seenMap, filter = 'all') {
    const items = [];
    const counts = {
      all: 0,
      needs_you: 0,
      working: 0,
      ready: 0,
      offline: 0,
      unreadNeedsYou: 0
    };

    for (const project of (projects || [])) {
      for (const ws of (project.workstreams || [])) {
        const bucket = classifyWorkstream(ws);
        const unread = isWorkstreamUnread(ws, seenMap);
        const sortTime = Math.max(
          parseTimestampMs(ws.agentStateUpdatedAt),
          parseTimestampMs(ws.lastAccessedAt)
        );

        counts.all += 1;
        counts[bucket] = (counts[bucket] || 0) + 1;
        if (bucket === 'needs_you' && unread) {
          counts.unreadNeedsYou += 1;
        }

        items.push({
          project,
          workstream: ws,
          bucket,
          unread,
          sortTime,
          title: workstreamDisplayTitle(ws)
        });
      }
    }

    const filtered = items.filter((item) => {
      if (filter === 'needs_you') return item.bucket === 'needs_you';
      if (filter === 'working') return item.bucket === 'working';
      return true;
    });

    const grouped = new Map();
    for (const bucket of BUCKET_ORDER) {
      grouped.set(bucket, []);
    }
    for (const item of filtered) {
      grouped.get(item.bucket).push(item);
    }

    const sections = [];
    for (const bucket of BUCKET_ORDER) {
      const bucketItems = grouped.get(bucket);
      if (!bucketItems || bucketItems.length === 0) continue;

      bucketItems.sort((a, b) => {
        if (a.unread !== b.unread) {
          return a.unread ? -1 : 1;
        }
        if (a.sortTime !== b.sortTime) {
          return b.sortTime - a.sortTime;
        }
        return a.title.localeCompare(b.title);
      });

      sections.push({
        bucket,
        items: bucketItems
      });
    }

    return { sections, counts, totalVisible: filtered.length };
  }

  function canShowApprovalControls(ws, activity) {
    if (!ws || ws.agentState !== 'waiting') return false;
    if (ws.tmuxActive === false) return false;
    const supportsLivePerm = Boolean(ws.capabilities && ws.capabilities.supportsLivePermissionControl);
    const detectedPrompt = Boolean(activity?.hasApprovalPrompt &&
      parseTimestampMs(activity.capturedAt) >= parseTimestampMs(ws.agentStateUpdatedAt));
    return supportsLivePerm || detectedPrompt;
  }

  function waitingPreview(ws, activity) {
    if (ws.agentState !== 'waiting' || ws.tmuxActive === false || !activity) return '';
    if (parseTimestampMs(activity.capturedAt) < parseTimestampMs(ws.agentStateUpdatedAt)) return '';
    // The last line can be a shortcut hint rather than the question above it.
    const tail = Array.isArray(activity.milestones) ? activity.milestones.slice(-3) : [];
    return tail.reverse().find(item => item.kind === 'prompt')?.title || activity.summaryLine || '';
  }

  function resolveStatusCopy(ws) {
    if (!ws) {
      return {
        pillClass: 'offline',
        pillLabel: localize('Offline'),
        explanation: localize('Workstream is unavailable.')
      };
    }

    const state = ws.agentState || 'offline';
    const caps = ws.capabilities || {};
    const subagents = Array.isArray(ws.subagents) ? ws.subagents : [];
    const subCount = caps.reportsSubagentState ? subagents.length : 0;

    if (ws.inbox?.failed) {
      return {
        pillClass: 'waiting',
        pillLabel: localize('Needs you'),
        explanation: localize('The agent stopped with an error. Check the latest output before replying.')
      };
    }

    if (state === 'waiting') {
      return {
        pillClass: 'waiting',
        pillLabel: localize('Needs you'),
        explanation: ws.tmuxActive === false
          ? localize('The agent reported it needs input, but its tmux session is not attached for remote replies.')
          : localize('The agent paused and is waiting for your reply or approval to continue.')
      };
    }

    if (state === 'working') {
      const helperNote = subCount > 0
        ? ' ' + countLabel(subCount, '{count} verified helper active.', '{count} verified helpers active.')
        : '';
      return {
        pillClass: 'working',
        pillLabel: localize('Working'),
        explanation: localize('The agent is actively working on this task.') + helperNote
      };
    }

    if (state === 'unknown') {
      return {
        pillClass: 'unknown',
        pillLabel: localize('Running'),
        explanation: localize('{name} session is attached, but detailed waiting/working status hooks are not available for this CLI.',
          { name: ws.codingCLIName || localize('This agent') })
      };
    }

    if (state === 'offline' || (ws.tmuxActive === false && ws.hasLiveAgent === false)) {
      return {
        pillClass: 'offline',
        pillLabel: localize('Offline'),
        explanation: localize('No live agent session is attached on your Mac.')
      };
    }

    if (ws.stage === 'review') {
      return {
        pillClass: 'review',
        pillLabel: localize('In review'),
        explanation: localize('Ready for your review or follow-up.')
      };
    }

    return {
      pillClass: 'idle',
      pillLabel: localize('Ready'),
      explanation: localize('Finished its last turn and is ready for your next instruction.')
    };
  }

  function createReplyIdTracker(idFactory = generateClientMessageId) {
    const pendingByWorkstream = new Map();

    return {
      restore(workstreamId, payloadSignature, clientMessageId) {
        pendingByWorkstream.set(workstreamId, { payloadSignature, clientMessageId });
      },
      getOrCreateId(workstreamId, payloadSignature) {
        const current = pendingByWorkstream.get(workstreamId);
        if (current && current.payloadSignature === payloadSignature) {
          return current.clientMessageId;
        }
        const nextId = idFactory();
        pendingByWorkstream.set(workstreamId, {
          payloadSignature,
          clientMessageId: nextId
        });
        return nextId;
      },
      clear(workstreamId) {
        pendingByWorkstream.delete(workstreamId);
      },
      peek(workstreamId) {
        return pendingByWorkstream.get(workstreamId) || null;
      }
    };
  }

  function formatRelativeTime(isoOrMs, nowMs = Date.now()) {
    const ts = typeof isoOrMs === 'number' ? isoOrMs : parseTimestampMs(isoOrMs);
    if (!ts) return '';
    const diffSec = Math.max(0, Math.floor((nowMs - ts) / 1000));
    if (diffSec < 5) return localize('Just now');
    if (diffSec < 60) return localize('{count}s ago', { count: diffSec });
    const diffMin = Math.floor(diffSec / 60);
    if (diffMin < 60) return localize('{count}m ago', { count: diffMin });
    const diffHr = Math.floor(diffMin / 60);
    if (diffHr < 24) return localize('{count}h ago', { count: diffHr });
    const diffDays = Math.floor(diffHr / 24);
    return localize('{count}d ago', { count: diffDays });
  }

  function isSnapshotStale(lastConfirmedAtMs, nowMs = Date.now(), thresholdMs = 15000) {
    if (!lastConfirmedAtMs || lastConfirmedAtMs <= 0) return false;
    return nowMs < lastConfirmedAtMs || nowMs - lastConfirmedAtMs > thresholdMs;
  }

  function escapeHtml(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  }

  // Match the terminal surface. Resolve both sides of a colored span together:
  // a desktop CLI can use a light theme or invert its currently selected row.
  const TERMINAL_INK = [226, 232, 240];
  const TERMINAL_PAPER = [5, 7, 10];
  const channels = hex => [hex >> 16, (hex >> 8) & 255, hex & 255];
  const ANSI_FG = [
    0x919aa6, 0xff7b72, 0x54cf78, 0xd29922, 0x58a6ff, 0xbc8cff, 0x39c5cf, 0xf0f6fc,
    0xa0abba, 0xffa198, 0x56d364, 0xe3b341, 0x79c0ff, 0xd2a8ff, 0x56d4dd, 0xffffff
  ].map(channels);
  const ANSI_BG = [
    0x21262d, 0xda3633, 0x238636, 0x9e6a03, 0x1768dc, 0x8957e5, 0x1b7c83, 0xf0f6fc,
    0x30363d, 0xb62324, 0x1a7f37, 0x845306, 0x0969da, 0x8250df, 0x1b7c83, 0xffffff
  ].map(channels);

  function xterm256Color(n, palette) {
    if (n < 16) return palette[n];
    if (n >= 232) return Array(3).fill(8 + (n - 232) * 10);
    const i = n - 16;
    const levels = [0, 95, 135, 175, 215, 255];
    return [levels[Math.floor(i / 36)], levels[Math.floor(i / 6) % 6], levels[i % 6]];
  }

  const linearChannel = Array.from({length: 256}, (_, n) => {
    const s = n / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });

  function luminance([r, g, b]) {
    return 0.2126 * linearChannel[r] + 0.7152 * linearChannel[g] + 0.0722 * linearChannel[b];
  }

  function readableInk(fg, bg, dim) {
    // Preserve the original hue and background whenever possible. Apply
    // dimming to the text alone, before checking the final contrast.
    if (dim) fg = fg.map((c, i) => Math.round(c * 0.86 + bg[i] * 0.14));
    const surface = luminance(bg) + 0.05;
    const contrast = color => {
      const ink = luminance(color) + 0.05;
      return Math.max(ink / surface, surface / ink);
    };
    if (contrast(fg) >= 4.5) return fg;
    const target = 1.05 / surface > surface / 0.05 ? 255 : 0;
    for (let step = 1; step <= 10; ++step) {
      const color = fg.map(c => Math.round(c + (target - c) * step / 10));
      if (contrast(color) >= 4.5) return color;
    }
    return [target, target, target];
  }

  const ANSI_ATTRIBUTES = { 1: 'ansi-bold', 3: 'ansi-italic', 4: 'ansi-underline', 9: 'ansi-strike' };

  function applyAnsiCodes(style, codes) {
    for (let i = 0; i < codes.length; ++i) {
      const code = codes[i];
      if (code === 0) {
        style.attributes.clear();
        style.fg = style.bg = null;
      } else if (code === 22) {
        style.attributes.delete(1);
        style.attributes.delete(2);
      } else if (code === 23 || code === 24 || code === 27 || code === 29) {
        style.attributes.delete(code - 20);
      } else if (code === 38 || code === 48 || code === 58) {
        // Consume underline color (58) too. Its RGB values aren't SGR flags.
        const type = codes[++i];
        const count = type === 2 ? 3 : type === 5 ? 1 : 0;
        const values = codes.slice(i + 1, i + 1 + count);
        i += count;
        if (code === 58 || !count || values.length !== count || values.some(n => n > 255)) continue;
        style[code === 38 ? 'fg' : 'bg'] = type === 2
          ? values : xterm256Color(values[0], code === 38 ? ANSI_FG : ANSI_BG);
      } else if (code === 39 || code === 49) {
        style[code === 39 ? 'fg' : 'bg'] = null;
      } else if ((code >= 30 && code <= 37) || (code >= 90 && code <= 97)) {
        style.fg = ANSI_FG[code >= 90 ? code - 90 + 8 : code - 30];
      } else if ((code >= 40 && code <= 47) || (code >= 100 && code <= 107)) {
        style.bg = ANSI_BG[code >= 100 ? code - 100 + 8 : code - 40];
      } else if (code === 2 || code === 7 || ANSI_ATTRIBUTES[code]) {
        style.attributes.add(code);
      }
    }
  }

  // tmux -J can keep SGR attributes active across newlines.
  function parseAnsiTokens(str, style, isChange) {
    let result = '';
    let background;
    for (const token of str.split(/(\x1b\[[0-9;]*m)/g)) {
      if (!token) continue;
      if (token.startsWith('\x1b[')) {
        applyAnsiCodes(style, token.slice(2, -1).split(';').map(Number));
        continue;
      }
      const inverse = style.attributes.has(7);
      const dim = style.attributes.has(2);
      const bg = inverse ? (style.fg || TERMINAL_INK) : style.bg;
      const fg = inverse ? (style.bg || TERMINAL_PAPER) : style.fg;
      const fill = bg ? 'rgb(' + bg.join(',') + ')' : '';
      if (background === undefined) background = fill;
      else if (background !== fill) background = '';
      const classes = Array.from(style.attributes, code => ANSI_ATTRIBUTES[code]).filter(Boolean).join(' ');
      let colors = '';
      if (fg || bg || dim) {
        const color = readableInk(fg || TERMINAL_INK, bg || TERMINAL_PAPER, dim);
        colors = 'color: rgb(' + color.join(',') + ');';
        if (fill) colors += 'background-color: ' + fill + ';';
      }
      // Allow breaks between method calls without altering copied source.
      const text = isChange ? escapeHtml(token).replace(/([.(,])/g, '$1<wbr>') : escapeHtml(token);
      if (!classes && !colors) result += text;
      else result += '<span' + (classes ? ' class="' + classes + '"' : '') +
        (colors ? ' style="' + colors + '"' : '') + '>' + text + '</span>';
    }
    return { html: result, background };
  }

  // tmux emits colon-separated subparameters for underline styles (4:3).
  // Normalize these before splitting the text, including ISO RGB with the
  // optional color-space field. Otherwise the text after the escape can vanish.
  function normalizeAnsiSubparameters(_, parameters) {
    const codes = parameters.split(';').map(field => {
      if (!field.includes(':')) return field;
      const [code, type, ...values] = field.split(':');
      if (code === '4' && type === '0') return '24';
      if (code === '38' || code === '48' || code === '58') {
        return [code, type, ...values.slice(type === '2' ? -3 : -1)].join(';');
      }
      return code;
    });
    return '\x1b[' + codes.join(';') + 'm';
  }

  function ansiToHtml(str, wrap = true) {
    if (!str) return '';
    const rawLines = str.replace(/\r\n?/g, '\n')
      .replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, '') // OSC links and titles
      .replace(/\x1b\[([0-9;]*:[0-9;:]*)m/g, normalizeAnsiSubparameters)
      .replace(/\x1b\[[0-?]*[ -/]*[@-ln-~]/g, '') // Non-SGR cursor and display controls
      .split('\n');
    const stripStyles = line => line.replace(/\x1b\[[0-9;]*m/g, '');
    while (rawLines.length && !stripStyles(rawLines[rawLines.length - 1]).trim()) rawLines.pop();

    const style = { attributes: new Set(), fg: null, bg: null };
    return rawLines.map(line => {
      const unstyled = stripStyles(line);
      const plain = unstyled.trim();
      // A pane-wide rule should occupy one row on a phone. Never classify
      // highlighted text, file paths or code as graphics based on their color.
      const divider = wrap && /^[╭╰┌├└╔╚╠]?[─━═_\-—┄┈=]{8,}[╮╯┐┤┘╗╝╣]?$/.test(plain);
      if (wrap) {
        line = line.replace(/[ \t]+((?:\x1b\[[0-9;]*m)*)$/, '$1');
        if (/^[│┃║].+[│┃║]$/.test(plain)) {
          line = line.replace(/ {2,}(?=(?:\x1b\[[0-9;]*m)*[│┃║](?:\x1b\[[0-9;]*m)*$)/, ' ');
        }
      }
      // Align continuations with the source in a numbered diff, keeping
      // both the line number and the +/- marker in the selectable text.
      const gutter = wrap && unstyled.match(/^ {0,8}\d{1,6} ?[+-] {1,2}/);
      const {html, background} = parseAnsiTokens(line, style, Boolean(gutter));
      if (divider) return '<div class="term-line term-divider" aria-hidden="true"></div>';
      const styles = (wrap && background ? `background-color: ${background};` : '') +
        (gutter ? `--gutter: ${gutter[0].length}ch;` : '');
      return `<div class="term-line${gutter ? ' term-change' : ''}"${styles ? ` style="${styles}"` : ''}>${html}</div>`;
    }).join('');
  }

  function terminalKeyInput(key) {
    if (key === 'enter') return { text: '', pressEnter: true };
    const keys = { tab: '\t', esc: '\x1b', up: '\x1b[A', down: '\x1b[B' };
    return Object.hasOwn(keys, key) ? { text: keys[key], pressEnter: false } : null;
  }

  function terminalFontSize(value) {
    const size = Number(value);
    return Number.isInteger(size) && size >= 12 && size <= 20 ? size : 14;
  }

  function resolveAllowedGitOrigin(hostname) {
    switch (hostname) {
      case 'github.com': return 'https://github.com/';
      case 'gitlab.com': return 'https://gitlab.com/';
      case 'bitbucket.org': return 'https://bitbucket.org/';
      case 'codeberg.org': return 'https://codeberg.org/';
      default: return null;
    }
  }

  function sanitizeGitHostUrl(url) {
    if (typeof url !== 'string' || !url.trim()) return null;
    try {
      const parsed = new URL(url.trim());
      if (parsed.protocol !== 'https:') return null;
      if (parsed.username || parsed.password || parsed.port) return null;
      const originPrefix = resolveAllowedGitOrigin(parsed.hostname.toLowerCase());
      if (!originPrefix) return null;
      const safeSegments = parsed.pathname
        .split('/')
        .filter(Boolean)
        .map(seg => encodeURIComponent(decodeURIComponent(seg)));
      return originPrefix + safeSegments.join('/');
    } catch (_) {
      return null;
    }
  }

  function isSafeExternalUrl(url) {
    if (typeof url !== 'string' || !url.trim()) return false;
    try {
      const parsed = new URL(url.trim());
      return parsed.protocol === 'https:' || parsed.protocol === 'http:';
    } catch (_) {
      return false;
    }
  }

  function formatChecksBadge(pr) {
    if (!pr || typeof pr !== 'object') return null;
    const summary = pr.checksSummary || 'unknown';
    const passed = Number(pr.checksPassed) || 0;
    const failed = Number(pr.checksFailed) || 0;
    const pending = Number(pr.checksPending) || 0;
    const total = Number(pr.checksTotal) || 0;

    if (summary === 'passed') {
      return {
        tone: 'passed',
        label: total > 0 ? localize('Checks {passed}/{total}', { passed, total }) : localize('Checks passed')
      };
    }
    if (summary === 'failed' || summary === 'cancelled') {
      return {
        tone: 'failed',
        label: failed > 0 ? countLabel(failed, '{count} check failed', '{count} checks failed') : localize('Checks failed')
      };
    }
    if (summary === 'pending') {
      return {
        tone: 'pending',
        label: pending > 0 ? countLabel(pending, '{count} check running', '{count} checks running') : localize('Checks running')
      };
    }
    if (summary === 'skipped') {
      return { tone: 'skipped', label: localize('Checks skipped') };
    }
    return { tone: 'unknown', label: localize('Checks unavailable') };
  }

  function hasOutcomeEvidence(outcome) {
    if (!outcome || typeof outcome !== 'object') return false;
    return (
      (Number(outcome.commitsAhead) || 0) > 0 ||
      (Number(outcome.uncommittedCount) || 0) > 0 ||
      Boolean(outcome.pr) ||
      Boolean(sanitizeGitHostUrl(outcome.githubBranchUrl)) ||
      (Array.isArray(outcome.listeningPorts) && outcome.listeningPorts.length > 0)
    );
  }

  function resolveProviderTruthNote(ws, providerDetail) {
    const cliName = (providerDetail && providerDetail.codingCLIName) || (ws && ws.codingCLIName) || localize('This agent');
    const stateRep = providerDetail
      ? providerDetail.stateReporting
      : (ws && ws.capabilities && ws.capabilities.reportsMainAgentState ? 'hooks' : 'unavailable');
    const subRep = providerDetail
      ? providerDetail.subagentReporting
      : (ws && ws.capabilities && ws.capabilities.reportsSubagentState ? 'verified' : 'unavailable');

    if (stateRep === 'unavailable') {
      return localize('{name} does not report lifecycle or helper hooks — milestones are extracted from terminal output.', { name: cliName });
    }
    if (subRep === 'unavailable' && ws && (ws.agentState === 'working' || ws.agentState === 'waiting')) {
      return localize('Subagent breakdown is unavailable for {name} — showing main session milestones.', { name: cliName });
    }
    return null;
  }

  function milestoneKindMeta(kind) {
    switch (kind) {
      case 'prompt': return { label: localize('Needs input'), tone: 'prompt' };
      case 'error': return { label: localize('Issue'), tone: 'error' };
      case 'success': return { label: localize('Milestone'), tone: 'success' };
      case 'edit': return { label: localize('File activity'), tone: 'edit' };
      case 'command': return { label: localize('Command'), tone: 'command' };
      default: return { label: localize('Update'), tone: 'progress' };
    }
  }

  const CompanionCore = {
    validateWorkstreamId,
    validateProjectId,
    validateAction,
    isValidToken,
    normalizePairingCodeInput,
    formatPairingCodeInput,
    pairingFailure,
    connectionMode,
    hasLiveSnapshots,
    generateClientMessageId,
    classifyWorkstream,
    workstreamDisplayTitle,
    attentionSignature,
    isWorkstreamUnread,
    markAttentionSeen,
    buildInboxGroups,
    canShowApprovalControls,
    waitingPreview,
    resolveStatusCopy,
    createReplyIdTracker,
    formatRelativeTime,
    isSnapshotStale,
    escapeHtml,
    ansiToHtml,
    terminalFontSize,
    terminalKeyInput,
    isSafeExternalUrl,
    sanitizeGitHostUrl,
    formatChecksBadge,
    hasOutcomeEvidence,
    resolveProviderTruthNote,
    milestoneKindMeta
  };

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = CompanionCore;
  }
  if (globalScope) {
    globalScope.DockyardCompanionCore = CompanionCore;
  }

  // Stop here when imported in a headless Node test without a DOM
  if (typeof document === 'undefined' || typeof window === 'undefined') {
    return;
  }

  // =========================================================================
  // Browser Application
  // =========================================================================

  // Translate the static shell exactly once, before inserting any user text,
  // project names, prompts or terminal output. The HTML is the English fallback.
  if (globalScope.DOCKYARD_STRINGS) {
    const root = document.getElementById('app');
    const nodes = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let node = nodes.nextNode(); node; node = nodes.nextNode()) {
      const key = node.data.trim();
      if (key && Object.hasOwn(strings, key)) node.data = node.data.replace(key, () => strings[key]);
    }
    for (const attr of ['aria-label', 'title', 'placeholder', 'alt']) {
      for (const element of root.querySelectorAll('[' + attr + ']')) {
        element.setAttribute(attr, localize(element.getAttribute(attr)));
      }
    }
  }

  const SEEN_STORAGE_KEY = 'dockyard_seen_attention_v1';
  const OUTBOX_STORAGE_KEY = 'dockyard_reply_outbox_v1';
  const DRAFT_PREFIX = 'dockyard_draft_v1_';
  // Some browsers expose the storage properties but throw on access.
  function browserStorage(name) {
    try { return window[name]; } catch { return null; }
  }
  const localStorage = browserStorage('localStorage');
  const sessionStorage = browserStorage('sessionStorage');
  const Continuity = globalScope.DockyardContinuity;
  const continuity = Continuity.create(localStorage, window.location.hash, history.state);

  // The Mac injects its current token for an authorized page. An old QR
  // link must not override that token or undo a subsequent re-pair on reload.
  function initialToken() {
    const url = new URL(window.location.href);
    const linked = url.searchParams.get('token');
    if (url.searchParams.has('token')) {
      url.searchParams.delete('token');
      history.replaceState(history.state, '', url);
    }
    const candidate = window.DOCKYARD_AUTH_TOKEN || linked || safeStorageGet(localStorage, 'dockyard_token');
    return isValidToken(candidate) ? candidate.trim() : '';
  }
  let authToken = initialToken();

  const QUICK_PROMPTS_STORAGE_KEY = 'dockyard_quick_prompts';
  const DEFAULT_QUICK_PROMPTS = [
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000001', title: 'Continue', prompt: 'Continue.', icon: 'play' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000002', title: 'TL;DR', prompt: 'Give me a concise TL;DR of what you just did and the current status in 3-5 bullet points.', icon: 'zap' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000003', title: 'Recap', prompt: 'What are we working on? Give me a quick recap of what is done and what is next.', icon: 'list' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000004', title: 'ELI5', prompt: 'Explain what you just changed or proposed like I\'m five, avoiding jargon.', icon: 'sparkles' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000005', title: 'Run tests', prompt: 'Run the relevant tests and summarize the results.', icon: 'flask' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000006', title: 'Review diff', prompt: 'Summarize the git diff so far and highlight any risks or edge cases.', icon: 'diff' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000007', title: 'Fix errors', prompt: 'Investigate the latest error or failure and fix it.', icon: 'wrench' },
    { id: '9e6a4e10-2a3b-4b7c-8d11-000000000008', title: 'Commit', prompt: 'Stage and commit our current changes with a clear Conventional Commit message.', icon: 'git' }
  ];
  const QUICK_PROMPT_ICON_KEYS = ['play', 'zap', 'list', 'sparkles', 'flask', 'diff', 'wrench', 'git', 'message'];
  const QUICK_PROMPT_ICONS = {
    play: '<svg viewBox="0 0 24 24" width="12" height="12" fill="currentColor"><polygon points="6 4 20 12 6 20 6 4"></polygon></svg>',
    zap: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"></polygon></svg>',
    list: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><line x1="8" y1="6" x2="21" y2="6"></line><line x1="8" y1="12" x2="21" y2="12"></line><line x1="8" y1="18" x2="21" y2="18"></line><circle cx="3.5" cy="6" r="1" fill="currentColor"></circle><circle cx="3.5" cy="12" r="1" fill="currentColor"></circle><circle cx="3.5" cy="18" r="1" fill="currentColor"></circle></svg>',
    sparkles: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9L12 3z"></path><path d="M19 3v3M20.5 4.5h-3"></path></svg>',
    flask: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M9 3h6"></path><path d="M10 3v6.2L4.6 18.6A2 2 0 0 0 6.3 21h11.4a2 2 0 0 0 1.7-2.4L14 9.2V3"></path><line x1="7.5" y1="15" x2="16.5" y2="15"></line></svg>',
    diff: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"></path><polyline points="14 2 14 8 20 8"></polyline><line x1="9" y1="14" x2="15" y2="14"></line><line x1="12" y1="11" x2="12" y2="17"></line></svg>',
    wrench: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"></path></svg>',
    git: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><circle cx="6" cy="6" r="2.5"></circle><circle cx="6" cy="18" r="2.5"></circle><circle cx="18" cy="12" r="2.5"></circle><line x1="6" y1="8.5" x2="6" y2="15.5"></line><path d="M15.5 12H10a4 4 0 0 1-4-4"></path></svg>',
    message: '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"></path></svg>'
  };

  function loadCachedQuickPrompts() {
    const loaded = loadJsonStorage(localStorage, QUICK_PROMPTS_STORAGE_KEY, null);
    return Array.isArray(loaded) ? loaded : DEFAULT_QUICK_PROMPTS.slice();
  }

  function loadOutboxMap() {
    const rawObj = loadJsonStorage(sessionStorage, OUTBOX_STORAGE_KEY, {});
    const map = new Map();
    if (rawObj && typeof rawObj === 'object') {
      for (const [wsId, entries] of Object.entries(rawObj)) {
        if (UUID_REGEX.test(wsId) && Array.isArray(entries) && entries.length > 0) {
          const recovered = Continuity.recoverOutbox(entries);
          const last = recovered.at(-1);
          if (last?.status === 'failed' && last.retryPayload?.type === 'input' && typeof last.retryPayload.text === 'string') {
            replyIdTracker.restore(wsId, last.retryPayload.text, last.clientMessageId);
          }
          map.set(wsId, recovered);
        }
      }
    }
    return map;
  }

  const replyIdTracker = createReplyIdTracker();
  const actionIdTracker = createReplyIdTracker();

  const state = {
    view: 'home', // 'home' | 'task'
    taskTab: 'terminal', // 'overview' | 'terminal' | 'browser'
    activityMode: 'timeline', // 'timeline' | 'raw'
    outcomeDetailsExpanded: false,
    homeFilter: continuity.filter,
    connected: false,
    hasSnapshot: false,
    wsState: 'connecting', // 'live' | 'connected' (polling) | 'connecting' | 'offline' | 'unauthorized'
    lastConfirmedAt: continuity.lastConfirmedAt,
    serverGeneratedAt: null,
    projects: [],
    selectedWorkstreamId: null,
    macWorkstreamId: null,
    expandedInboxId: null,
    pendingInbox: new Set(),
    host: null,
    modelUsage: [],
    quickPrompts: loadCachedQuickPrompts(),
    isPromptsSheetOpen: false,
    editingPromptId: null,
    editingPromptIcon: 'message',
    isEditingPrompt: false,
    isSavingPrompts: false,
    pushVapidPublicKey: null,
    pushSubscription: null,
    pushSubscriptionCount: 0,
    pushEnabledOnServer: true,
    pushBusy: false,
    pushChecking: false,
    pushCheckFailed: false,
    pushManager: null,
    seenAttention: loadJsonStorage(localStorage, SEEN_STORAGE_KEY, {}),
    outboxByWorkstream: loadOutboxMap(),
    activityByWorkstream: new Map(), // id -> { lines, summaryLine, hasApprovalPrompt, capturedAt, tmuxActive, fetchedAt }
    autoScroll: true,
    wrapMode: safeStorageGet(localStorage, 'dockyard_term_wrap') !== 'false',
    fontSize: terminalFontSize(safeStorageGet(localStorage, 'dockyard_term_fontsize')),
    speechRecognition: null,
    get isSendingReply() { return hasPendingDelivery(this.selectedWorkstreamId, 'input'); },
    get isSendingAction() { return hasPendingDelivery(this.selectedWorkstreamId, 'action'); },
    failedSendInfo: null, // { workstreamId, reason, message, canRetry }
    attachments: new Map(), // Files and object URLs live only in this page, scoped to their task.
    get pendingAttachment() { return this.attachments.get(this.selectedWorkstreamId) || null; },
    interruptArmedUntil: 0,
    activeNewWsProjectId: null,
    pendingArchiveTarget: null,
    lastDrawerTrigger: null
  };

  const NAME_OPERATIONS = [
    'build', 'check', 'clean', 'clone', 'fetch', 'fixup', 'flush', 'merge',
    'parse', 'patch', 'probe', 'prune', 'pull', 'push', 'route', 'scan',
    'spawn', 'sync', 'trace', 'watch', 'debug', 'drain', 'boot', 'bind', 'fork'
  ];
  const NAME_ADJECTIVES = [
    'slow', 'fast', 'busy', 'idle', 'noisy', 'stale', 'fresh', 'clean',
    'valid', 'quick', 'sharp', 'solid', 'hot', 'warm', 'cold', 'light',
    'heavy', 'clear', 'dense', 'short', 'deep', 'smart', 'prime', 'eager', 'async'
  ];
  const NAME_COMPONENTS = [
    'core', 'gpu', 'cpu', 'ram', 'bus', 'pipe', 'proc', 'task', 'lock',
    'tcp', 'udp', 'http', 'tls', 'arp', 'byte', 'heap', 'stack', 'cache',
    'node', 'edge', 'tree', 'table', 'index', 'log', 'queue', 'chan', 'frame'
  ];

  function generateRandomWorkstreamName() {
    const op = NAME_OPERATIONS[Math.floor(Math.random() * NAME_OPERATIONS.length)];
    const adj = NAME_ADJECTIVES[Math.floor(Math.random() * NAME_ADJECTIVES.length)];
    const comp = NAME_COMPONENTS[Math.floor(Math.random() * NAME_COMPONENTS.length)];
    return `${op}-${adj}-${comp}`;
  }

  function safeStorageGet(storage, key) {
    try {
      return storage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  function safeStorageSet(storage, key, val) {
    try {
      storage.setItem(key, val);
    } catch (_) {
      // Ignore private browsing / quota errors
    }
  }

  function loadJsonStorage(storage, key, fallback) {
    try {
      const raw = storage.getItem(key);
      if (!raw) return fallback;
      const parsed = JSON.parse(raw);
      return (parsed && typeof parsed === 'object') ? parsed : fallback;
    } catch (_) {
      return fallback;
    }
  }

  function saveSeenAttention() {
    safeStorageSet(localStorage, SEEN_STORAGE_KEY, JSON.stringify(state.seenAttention));
  }

  function saveOutbox() {
    // Keep last 8 entries per workstream to stay bounded
    const trimmed = new Map();
    const serialized = Object.create(null);
    for (const [wsId, entries] of state.outboxByWorkstream.entries()) {
      if (UUID_REGEX.test(wsId) && Array.isArray(entries) && entries.length > 0) {
        const sliced = entries.slice(-8);
        trimmed.set(wsId, sliced);
        serialized[wsId] = sliced;
      }
    }
    state.outboxByWorkstream = trimmed;
    safeStorageSet(sessionStorage, OUTBOX_STORAGE_KEY, JSON.stringify(serialized));
  }

  const unsavedDrafts = new Map();
  function saveDraftForWorkstream(wsId, text) {
    if (!wsId) return;
    try {
      if (text) localStorage.setItem(DRAFT_PREFIX + wsId, text);
      else localStorage.removeItem(DRAFT_PREFIX + wsId);
      unsavedDrafts.delete(wsId);
    } catch {
      // Keep the draft in this page when private browsing or quota prevents
      // persistence. An incoming link must still leave the old text intact.
      unsavedDrafts.set(wsId, text);
    }
  }

  function loadDraftForWorkstream(wsId) {
    if (!wsId) return '';
    if (unsavedDrafts.has(wsId)) return unsavedDrafts.get(wsId);
    return safeStorageGet(localStorage, DRAFT_PREFIX + wsId) || '';
  }

  // DOM References
  const els = {
    app: document.getElementById('app'),
    header: document.querySelector('.app-header'),
    menuBtn: document.getElementById('menu-btn'),
    backInboxBtn: document.getElementById('back-inbox-btn'),
    backInboxBadge: document.getElementById('back-inbox-badge'),
    homeTitleWrap: document.getElementById('home-title-wrap'),
    taskTitleWrap: document.getElementById('task-title-wrap'),
    currentWsName: document.getElementById('current-ws-name'),
    currentWsProject: document.getElementById('current-ws-project'),
    modelUsageStrip: document.getElementById('model-usage-strip'),
    connectionPill: document.getElementById('connection-pill'),
    connectionText: document.getElementById('connection-text'),
    connectionBanner: document.getElementById('connection-banner'),
    connectionBannerText: document.getElementById('connection-banner-text'),
    connectionNotice: document.getElementById('connection-notice'),
    connectionHelpBtn: document.getElementById('connection-help-btn'),
    btnReconnect: document.getElementById('btn-reconnect'),

    // Home view
    viewHome: document.getElementById('view-home'),
    homeStartup: document.getElementById('home-startup'),
    homeControls: document.getElementById('home-controls'),
    homeFilters: document.getElementById('home-filters'),
    countAll: document.getElementById('count-all'),
    countNeedsYou: document.getElementById('count-needs-you'),
    countWorking: document.getElementById('count-working'),
    homeNewWsBtn: document.getElementById('home-new-ws-btn'),
    inboxPanel: document.getElementById('inbox-panel'),
    inboxSections: document.getElementById('inbox-sections'),
    taskInboxControls: document.getElementById('task-inbox-controls'),
    homeEmptyState: document.getElementById('home-empty-state'),
    emptyStateTitle: document.getElementById('empty-state-title'),
    emptyStateBody: document.getElementById('empty-state-body'),
    emptyStateAction: document.getElementById('empty-state-action'),

    // Task view
    viewTask: document.getElementById('view-task'),
    tabOverview: document.getElementById('tab-overview'),
    tabTerminal: document.getElementById('tab-terminal'),
    tabBrowser: document.getElementById('tab-browser'),
    taskComposer: document.getElementById('task-composer'),
    taskArchiveBtn: document.getElementById('task-archive-btn'),
    panelOverview: document.getElementById('panel-overview'),
    panelTerminal: document.getElementById('panel-terminal'),
    commandCard: document.getElementById('command-card'),
    commandHeading: document.getElementById('command-heading'),
    commandTime: document.getElementById('command-time'),
    commandCaption: document.getElementById('command-caption'),
    commandList: document.getElementById('command-list'),
    commandOutput: document.getElementById('command-output'),
    sessionDetails: document.getElementById('session-details'),
    taskStatusCard: document.getElementById('task-status-card'),
    taskStatusBadge: document.getElementById('task-status-badge'),
    taskStatusLabel: document.getElementById('task-status-label'),
    taskFreshness: document.getElementById('task-freshness'),
    taskHeroTitle: document.getElementById('task-hero-title'),
    taskFullProject: document.getElementById('task-full-project'),
    taskStatusExplanation: document.getElementById('task-status-explanation'),
    taskGoalText: document.getElementById('task-goal-text'),
    taskMetaChips: document.getElementById('task-meta-chips'),
    taskApprovalBar: document.getElementById('task-approval-bar'),
    btnApprove: document.getElementById('btn-approve'),
    btnDeny: document.getElementById('btn-deny'),
    btnFocusReply: document.getElementById('btn-focus-reply'),
    btnInterruptSafe: document.getElementById('btn-interrupt-safe'),
    taskOfflineNotice: document.getElementById('task-offline-notice'),
    taskOfflineText: document.getElementById('task-offline-text'),
    taskOutcomeCard: document.getElementById('task-outcome-card'),
    taskOutcomeBadge: document.getElementById('task-outcome-badge'),
    taskOutcomeStats: document.getElementById('task-outcome-stats'),
    taskOutcomeLinks: document.getElementById('task-outcome-links'),
    taskOutcomeDisclosureWrap: document.getElementById('task-outcome-disclosure-wrap'),
    btnToggleOutcomeDetails: document.getElementById('btn-toggle-outcome-details'),
    outcomeDisclosureLabel: document.getElementById('outcome-disclosure-label'),
    taskOutcomeDetails: document.getElementById('task-outcome-details'),
    taskHelpersCard: document.getElementById('task-helpers-card'),
    taskHelpersCount: document.getElementById('task-helpers-count'),
    taskHelpersList: document.getElementById('task-helpers-list'),
    btnActivityTimeline: document.getElementById('btn-activity-timeline'),
    btnActivityRaw: document.getElementById('btn-activity-raw'),
    taskActivityTime: document.getElementById('task-activity-time'),
    btnRefreshActivity: document.getElementById('btn-refresh-activity'),
    taskProviderTruthNote: document.getElementById('task-provider-truth-note'),
    taskTimelinePanel: document.getElementById('task-timeline-panel'),
    taskTimelineList: document.getElementById('task-timeline-list'),
    taskActivityBody: document.getElementById('task-activity-body'),
    taskTimelineMeta: document.getElementById('task-timeline-meta'),
    btnOpenTerminal: document.getElementById('btn-open-terminal'),
    taskOutboxCard: document.getElementById('task-outbox-card'),
    taskOutboxList: document.getElementById('task-outbox-list'),

    // Terminal
    terminalMirror: document.getElementById('terminal-mirror'),
    scrollBottomBtn: document.getElementById('scroll-bottom-btn'),
    btnToggleWrap: document.getElementById('btn-toggle-wrap'),
    terminalKeys: document.getElementById('terminal-keys'),
    terminalSettingsBtn: document.getElementById('terminal-settings-btn'),
    terminalSettings: document.getElementById('terminal-settings'),
    btnFontSmaller: document.getElementById('btn-font-smaller'),
    btnFontLarger: document.getElementById('btn-font-larger'),
    terminalFontSize: document.getElementById('terminal-font-size'),
    btnClearTerminal: document.getElementById('btn-clear-terminal'),

    // Composer
    composerStatusBanner: document.getElementById('composer-status-banner'),
    composerStatusText: document.getElementById('composer-status-text'),
    composerRetryBtn: document.getElementById('composer-retry-btn'),
    composerDismissBtn: document.getElementById('composer-dismiss-btn'),
    attachmentStrip: document.getElementById('attachment-strip'),
    attachmentThumb: document.getElementById('attachment-thumb'),
    attachmentName: document.getElementById('attachment-name'),
    attachmentState: document.getElementById('attachment-state'),
    attachmentRetryBtn: document.getElementById('attachment-retry-btn'),
    attachmentRemoveBtn: document.getElementById('attachment-remove-btn'),
    promptInput: document.getElementById('prompt-input'),
    imageInput: document.getElementById('image-input'),
    imageBtn: document.getElementById('image-btn'),
    micBtn: document.getElementById('mic-btn'),
    sendBtn: document.getElementById('send-btn'),

    // Drawer
    sidebarOverlay: document.getElementById('sidebar-overlay'),
    sidebarDrawer: document.getElementById('sidebar-drawer'),
    drawerCloseBtn: document.getElementById('drawer-close-btn'),
    drawerInboxBtn: document.getElementById('drawer-inbox-btn'),
    drawerInboxCount: document.getElementById('drawer-inbox-count'),
    drawerContent: document.getElementById('drawer-content'),

    // New workstream modal
    newWsModal: document.getElementById('new-ws-modal'),
    modalProjectSelectWrap: document.getElementById('modal-project-select-wrap'),
    wsProjectSelect: document.getElementById('ws-project-select'),
    modalProjectName: document.getElementById('modal-project-name'),
    newWsForm: document.getElementById('new-ws-form'),
    wsNameInput: document.getElementById('ws-name-input'),
    agentOptions: document.getElementById('agent-options'),
    agentRetry: document.getElementById('agent-retry'),
    wsAgentSelect: document.getElementById('ws-agent-select'),
    wsModelSelect: document.getElementById('ws-model-select'),
    wsModelWrap: document.getElementById('ws-model-wrap'),
    wsCustomModel: document.getElementById('ws-custom-model'),
    wsCustomModelWrap: document.getElementById('ws-custom-model-wrap'),
    wsDiceBtn: document.getElementById('ws-dice-btn'),
    modalDefaultsText: document.getElementById('modal-defaults-text'),
    newWsError: document.getElementById('new-ws-error'),
    modalCancelBtn: document.getElementById('modal-cancel-btn'),
    modalSubmitBtn: document.getElementById('modal-submit-btn'),
    modalCloseBtn: document.getElementById('modal-close-btn'),

    // Archive confirm modal
    confirmModal: document.getElementById('confirm-modal'),
    confirmModalTitle: document.getElementById('confirm-modal-title'),
    confirmModalBody: document.getElementById('confirm-modal-body'),
    confirmModalError: document.getElementById('confirm-modal-error'),
    confirmCloseBtn: document.getElementById('confirm-close-btn'),
    confirmCancelBtn: document.getElementById('confirm-cancel-btn'),
    confirmOkBtn: document.getElementById('confirm-ok-btn'),

    // Pairing modal
    tokenModal: document.getElementById('token-modal'),
    pairCodeInput: document.getElementById('pair-code-input'),
    pairCodeSubmitBtn: document.getElementById('pair-code-submit-btn'),
    pairError: document.getElementById('pair-error'),
    tokenFallbackDetails: document.getElementById('token-fallback-details'),
    tokenInput: document.getElementById('token-input'),
    tokenSubmitBtn: document.querySelector('#token-form [type="submit"]'),
    tokenError: document.getElementById('token-error'),
    tokenCloseBtn: document.getElementById('token-close-btn'),
    tokenCancelBtn: document.getElementById('token-cancel-btn'),

    // Connection details modal
    connectionModal: document.getElementById('connection-modal'),
    connectionHelp: document.querySelector('#connection-modal .connection-help'),
    connectionDetailsList: document.getElementById('connection-details-list'),
    connectionCloseBtn: document.getElementById('connection-close-btn'),
    connectionTokenBtn: document.getElementById('connection-token-btn'),
    connectionRefreshBtn: document.getElementById('connection-refresh-btn'),

    // Quick Prompts bar & bottom sheet
    promptsSheetBtn: document.getElementById('prompts-sheet-btn'),
    quickPromptsStrip: document.getElementById('quick-prompts-strip'),
    promptsOverlay: document.getElementById('prompts-overlay'),
    promptsSheet: document.getElementById('prompts-sheet'),
    promptsCountBadge: document.getElementById('prompts-count-badge'),
    promptsAddBtn: document.getElementById('prompts-add-btn'),
    promptsCloseBtn: document.getElementById('prompts-close-btn'),
    promptsListView: document.getElementById('prompts-list-view'),
    promptsList: document.getElementById('prompts-list'),
    promptsResetBtn: document.getElementById('prompts-reset-btn'),
    promptsEditorView: document.getElementById('prompts-editor-view'),
    promptEditorBackBtn: document.getElementById('prompt-editor-back-btn'),
    promptsSheetTitle: document.getElementById('prompts-sheet-title'),
    promptReorderControls: document.getElementById('prompt-reorder-controls'),
    promptMoveUpBtn: document.getElementById('prompt-move-up-btn'),
    promptMoveDownBtn: document.getElementById('prompt-move-down-btn'),
    promptEditTitle: document.getElementById('prompt-edit-title'),
    promptEditText: document.getElementById('prompt-edit-text'),
    promptIconPicker: document.getElementById('prompt-icon-picker'),
    promptDeleteBtn: document.getElementById('prompt-delete-btn'),
    promptSaveBtn: document.getElementById('prompt-save-btn'),

    // Mobile Push modal
    pushBtn: document.getElementById('push-btn'),
    pushBtnDot: document.getElementById('push-btn-dot'),
    pushModal: document.getElementById('push-modal'),
    pushCloseBtn: document.getElementById('push-close-btn'),
    pushStatusCard: document.getElementById('push-status-card'),
    pushStatusTitle: document.getElementById('push-status-title'),
    pushStatusSubtitle: document.getElementById('push-status-subtitle'),
    pushIosGuide: document.getElementById('push-ios-guide'),
    pushFeedback: document.getElementById('push-feedback'),
    pushDisableBtn: document.getElementById('push-disable-btn'),
    pushTestBtn: document.getElementById('push-test-btn'),
    pushEnableBtn: document.getElementById('push-enable-btn'),

    liveAnnouncer: document.getElementById('live-announcer')
  };

  const browserPreview = globalScope.DockyardBrowserPreview?.create({ apiFetch, localize });
  els.tabBrowser.hidden = !browserPreview;

  let announcementTimer;
  function announce(message) {
    clearTimeout(announcementTimer);
    els.liveAnnouncer.textContent = '';
    announcementTimer = setTimeout(() => {
      els.liveAnnouncer.textContent = message;
    }, 30);
  }

  function showToast(text) {
    let toast = document.getElementById('usage-toast');
    if (!toast) {
      toast = document.createElement('div');
      toast.id = 'usage-toast';
      toast.className = 'usage-toast';
      toast.setAttribute('role', 'status');
      els.app.appendChild(toast);
    }
    toast.textContent = text;
    toast.classList.add('visible');
    clearTimeout(toast._timeout);
    toast._timeout = setTimeout(() => {
      toast.classList.remove('visible');
    }, 3400);
  }

  // Provider Icons (trusted static SVGs only)
  const PROVIDER_ICONS = {
    agy: '<svg viewBox="0 0 24 24" width="13" height="13" fill="currentColor" aria-hidden="true"><path d="M 19.08 19.44C 20.05 20.17 21.50 19.68 20.17 18.35C 16.18 14.48 17.02 3.83 12.06 3.83C 7.10 3.83 7.95 14.48 3.95 18.35C 2.50 19.81 4.07 20.17 5.04 19.44C 8.79 16.90 8.55 12.42 12.06 12.42C 15.57 12.42 15.33 16.90 19.08 19.44Z"/></svg>',
    gemini: '<svg viewBox="0 0 24 24" width="13" height="13" fill="currentColor" aria-hidden="true"><path d="M 19.08 19.44C 20.05 20.17 21.50 19.68 20.17 18.35C 16.18 14.48 17.02 3.83 12.06 3.83C 7.10 3.83 7.95 14.48 3.95 18.35C 2.50 19.81 4.07 20.17 5.04 19.44C 8.79 16.90 8.55 12.42 12.06 12.42C 15.57 12.42 15.33 16.90 19.08 19.44Z"/></svg>',
    codex: '<svg viewBox="0 0 24 24" width="13" height="13" fill="currentColor" aria-hidden="true"><path d="M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z"/></svg>',
    openai: '<svg viewBox="0 0 24 24" width="13" height="13" fill="currentColor" aria-hidden="true"><path d="M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z"/></svg>',
    claude: '<svg viewBox="0 0 24 24" width="13" height="13" fill="currentColor" aria-hidden="true"><path d="m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z"/></svg>',
    opencode: '<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="16 18 22 12 16 6"></polyline><polyline points="8 6 2 12 8 18"></polyline></svg>',
    pi: '<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 7h14"></path><path d="M9 7v11"></path><path d="M15 7v8a3 3 0 0 0 3 3"></path></svg>'
  };

  function createProviderIconSpan(providerKey) {
    const key = (providerKey || 'claude').toLowerCase();
    const safeKey = Object.prototype.hasOwnProperty.call(PROVIDER_ICONS, key) ? key : 'claude';
    const span = document.createElement('span');
    span.className = `model-usage-icon ${safeKey}`;
    span.innerHTML = PROVIDER_ICONS[safeKey];
    return span;
  }

  // =========================================================================
  // Speech Recognition
  // =========================================================================

  const SpeechRecognition = window.SpeechRecognition || window.webkitSpeechRecognition;
  els.micBtn.hidden = !SpeechRecognition;

  function setDictationSession(session) {
    state.speechRecognition = session;
    els.micBtn.classList.toggle('listening', Boolean(session));
    els.micBtn.setAttribute('aria-pressed', String(Boolean(session)));
    els.micBtn.setAttribute('aria-label', session ? localize('Stop dictation') : localize('Voice dictation'));
    renderComposerState();
  }

  function cancelDictation() {
    const session = state.speechRecognition;
    if (!session) return;
    // Invalidate callbacks before aborting. Safari can return a final
    // transcript after the user has left the workstream.
    setDictationSession(null);
    try { session.abort(); } catch { /* The browser may have already stopped it. */ }
  }

  function toggleVoiceDictation() {
    if (!SpeechRecognition) return;
    const fallback = localize('Dictation is unavailable. Try the microphone on your keyboard.');
    try {
      if (state.speechRecognition) {
        state.speechRecognition.stop();
        return;
      }
      const session = new SpeechRecognition();
      session.lang = navigator.language || 'en-US';
      session.onresult = event => {
        if (state.speechRecognition !== session) return;
        for (let i = event.resultIndex; i < event.results.length; i++) {
          if (!event.results[i].isFinal) continue;
          const transcript = event.results[i][0].transcript.trim();
          if (!transcript) continue;
          const sep = /\S$/.test(els.promptInput.value) ? ' ' : '';
          els.promptInput.value += sep + transcript;
          onComposerInputChanged();
        }
      };
      session.onend = () => {
        if (state.speechRecognition === session) setDictationSession(null);
      };
      session.onerror = event => {
        if (state.speechRecognition !== session) return;
        setDictationSession(null);
        if (event.error === 'aborted') return;
        showToast(event.error === 'not-allowed' ? localize('Allow microphone access in the browser to dictate.')
          : event.error === 'no-speech' ? localize('No speech detected. Tap the microphone to try again.') : fallback);
      };
      setDictationSession(session);
      session.start();
    } catch {
      setDictationSession(null);
      showToast(fallback);
    }
  }

  // =========================================================================
  // Network & Connection Management
  // =========================================================================

  async function apiFetch(endpoint, options = {}) {
    if (typeof endpoint !== 'string' || !endpoint.startsWith('/api/')) {
      throw new Error('Invalid API endpoint');
    }

    const url = new URL(endpoint, window.location.origin);
    if (url.origin !== window.location.origin) {
      throw new Error('Untrusted origin');
    }

    const requestToken = authToken;
    const headers = Object.assign({}, options.headers || {});
    if (requestToken) {
      headers['Authorization'] = `Bearer ${requestToken}`;
    }

    const fetchOptions = Object.assign({}, options, {
      headers,
      credentials: 'same-origin'
    });

    const res = await fetch(url, fetchOptions);
    if (res.status === 401) {
      if (requestToken === authToken && !options.signal?.aborted && state.wsState !== 'unauthorized') {
        cancelStatusRequest();
        disconnectSocket();
        showOffline('unauthorized');
        openTokenModal();
      }
      const err = new Error('Unauthorized');
      err.code = 'unauthorized';
      throw err;
    }
    return res;
  }

  function setText(element, text) {
    if (element.textContent !== text) element.textContent = text;
  }

  const connectionLabels = {
    connecting: localize('Connecting'), unauthorized: localize('Pair'),
    offline: localize('Offline'), stale: localize('Stale'),
    live: localize('Live'), connected: localize('Connected')
  };

  function renderConnectionUI() {
    const now = Date.now();
    const mode = connectionMode(state, now);
    const pending = mode === 'connecting';
    const needsCode = mode === 'unauthorized';
    const stale = mode === 'stale';
    const offline = mode === 'offline' || needsCode;
    if (!hasFreshStatus()) {
      cancelQueuedKeys();
      els.btnApprove.disabled = els.btnDeny.disabled = els.btnInterruptSafe.disabled = true;
    }
    browserPreview?.connectionChanged(hasFreshStatus(), needsCode);
    if (state.view === 'task' && state.taskTab === 'terminal') {
      updateTerminalKeys(findWorkstream(state.selectedWorkstreamId)?.workstream);
    }

    const noSnapshot = !state.hasSnapshot;
    els.homeControls.hidden = noSnapshot;
    els.homeStartup.hidden = !noSnapshot;
    if (noSnapshot) {
      setText(els.homeStartup, pending ? localize('Connecting to your Mac…')
        : localize('Keep Dockyard open on your Mac and turn on Mobile Companion in Settings.'));
    }
    if (els.inboxPanel.getAttribute('aria-busy') !== String(noSnapshot && pending)) {
      els.inboxPanel.setAttribute('aria-busy', String(noSnapshot && pending));
    }

    setText(els.connectionText, connectionLabels[mode]);
    els.connectionPill.classList.toggle('connected', state.connected && !stale);
    els.connectionPill.classList.toggle('stale', stale);
    els.connectionPill.classList.toggle('offline', offline);
    els.connectionBanner.classList.toggle('offline', offline);

    const showBanner = offline || stale || (pending && !noSnapshot);
    if (!showBanner && els.connectionBanner.contains(document.activeElement)) els.connectionPill.focus();
    els.connectionBanner.hidden = !showBanner;
    if (showBanner) {
      let message;
      if (needsCode) message = localize('Pair this phone with your Mac.');
      else if (pending) message = localize('Reconnecting to your Mac…');
      else if (noSnapshot) message = localize('Cannot reach your Mac.') + (state.lastConfirmedAt
        ? ' ' + localize('Last confirmed {time}.', { time: formatRelativeTime(state.lastConfirmedAt, now) }) : '');
      else if (stale) message = localize('Status may be out of date — last confirmed {time}.', { time: formatRelativeTime(state.lastConfirmedAt, now) });
      else message = localize('Offline — showing last confirmed state.') + ' ' +
        localize('Last confirmed {time}.', { time: formatRelativeTime(state.lastConfirmedAt, now) });
      setText(els.connectionBannerText, message);
      setText(els.btnReconnect, needsCode ? localize('Enter Code') : stale ? localize('Refresh') : localize('Reconnect'));
    }

    // Only announce a change in availability. Timestamps and a switch
    // between polling and WebSocket must not interrupt a screen reader.
    const notice = needsCode ? localize('Pair this phone with your Mac.')
      : stale ? localize('Status may be out of date. Refresh to check your connection.')
      : state.connected ? localize('Connected') : connectionLabels[mode];
    setText(els.connectionNotice, notice);
    if (!els.connectionModal.hidden) renderConnectionDetails();
  }

  function hasFreshStatus() {
    return state.hasSnapshot && state.connected && !isSnapshotStale(state.lastConfirmedAt);
  }

  // =========================================================================
  // Data Lookup & Navigation
  // =========================================================================

  function findWorkstream(id) {
    if (!id) return null;
    for (const p of state.projects) {
      for (const w of (p.workstreams || [])) {
        if (w.id === id) return { project: p, workstream: w };
      }
    }
    return null;
  }

  function rememberTask() {
    const id = state.selectedWorkstreamId;
    if (state.view !== 'task' || !id) return;
    continuity.remember('task', id, state.taskTab, state.homeFilter);
    history.replaceState({
      dockyardFromInbox: history.state?.dockyardFromInbox === true,
      dockyardTask: id, tab: state.taskTab
    }, '', '#task/' + id);
  }

  function isInboxLocation() {
    return !window.location.hash || window.location.hash === '#inbox';
  }

  function restoreDestination() {
    const target = continuity.resolve(state.macWorkstreamId);
    if (!target) return false;
    if (target.view === 'home') {
      if (state.view === 'home' && isInboxLocation()) {
        continuity.remember('home', null, null, state.homeFilter);
        return false;
      }
      navigateToHome();
    } else if (findWorkstream(target.id)) {
      openTask(target.id, { updateHash: false, tab: target.tab, markRead: target.explicit === true });
    } else {
      // Never guess a different task for a removed workstream or a stale link.
      showToast(localize('That workstream was closed on your Mac.'));
      navigateToHome();
    }
    return true;
  }

  function followTaskLink(hash, entry) {
    continuity.link(hash, entry);
    const id = Continuity.taskFromHash(hash);
    if (!id || (findWorkstream(id) && hasFreshStatus())) {
      restoreDestination();
      return;
    }
    // An old poll may predate the notification. Wait for a new snapshot
    // without replacing the requested URL or exposing actions for the old task.
    if (state.view === 'task') navigateToHome(false, false);
    else {
      dismissTaskControls();
      closeSidebar();
    }
    cancelStatusRequest();
    fetchStatusSilently();
  }

  // A browser swipe, notification, or removal on the Mac can navigate
  // without tapping a close button. Don't leave actions for the old task.
  function dismissTaskControls() {
    browserPreview?.show(null);
    cancelDictation();
    if (state.isPromptsSheetOpen) closePromptsSheet();
    if (!els.confirmModal.hidden) closeArchiveModal();
    if (!els.newWsModal.hidden) closeNewWorkstreamModal();
    if (!els.pushModal.hidden) closePushModal();
  }

  function navigateToHome(updateHash = true, remember = true) {
    dismissTaskControls();
    cancelTerminalRequest();
    cancelQueuedKeys();
    state.view = 'home';
    state.selectedWorkstreamId = null;
    if (remember) continuity.remember('home', null, null, state.homeFilter);
    state.failedSendInfo = null;
    state.interruptArmedUntil = 0;
    els.app.dataset.view = 'home';
    els.promptInput.blur();
    setTerminalSettingsOpen(false);
    els.viewHome.hidden = false;
    els.viewTask.hidden = true;
    els.menuBtn.hidden = false;
    els.backInboxBtn.hidden = true;
    els.homeTitleWrap.hidden = false;
    els.taskTitleWrap.hidden = true;

    if (updateHash && !isInboxLocation()) {
      history.replaceState(null, '', window.location.pathname + window.location.search);
    }

    closeSidebar();
    renderAll();
    fetchWaitingPreviews();
  }

  function openTask(workstreamId, options = {}) {
    const { updateHash = true, markRead = true, tab } = options;
    if (!workstreamId || !UUID_REGEX.test(workstreamId)) return;
    const found = findWorkstream(workstreamId);
    if (!found) {
      navigateToHome(updateHash);
      return;
    }

    const fromInbox = state.view === 'home' && isInboxLocation();
    const switchingTask = state.selectedWorkstreamId !== found.workstream.id;
    if (switchingTask || state.view !== 'task') dismissTaskControls();
    state.selectedWorkstreamId = found.workstream.id;
    state.view = 'task';
    state.expandedInboxId = null;
    // A card, drawer item, new task and notification all enter the same live view.
    // Offline sessions have no pane to show, so lead with the reconnect actions.
    state.taskTab = found.workstream.tmuxActive === false || tab === 'overview' ? 'overview' : 'terminal';
    state.interruptArmedUntil = 0;

    if (switchingTask) {
      state.failedSendInfo = null;
      state.outcomeDetailsExpanded = false;
      els.sessionDetails.open = false;
      els.imageInput.value = '';
      els.promptInput.value = loadDraftForWorkstream(found.workstream.id);
      resetTerminal();
    }

    els.app.dataset.view = 'task';
    els.viewHome.hidden = true;
    els.viewTask.hidden = false;
    els.menuBtn.hidden = true;
    els.backInboxBtn.hidden = false;
    els.homeTitleWrap.hidden = true;
    els.taskTitleWrap.hidden = false;
    if (switchingTask) els.panelOverview.scrollTop = 0;
    autoResizeTextarea();

    if (updateHash) {
      const targetHash = `#task/${found.workstream.id}`;
      if (window.location.hash !== targetHash) {
        history.pushState({ dockyardFromInbox: fromInbox }, '', targetHash);
      }
    }
    rememberTask();

    closeSidebar();
    updateTaskTabUI();
    renderAll();
    // Only an intentional open can acknowledge an item. Reloads, background
    // snapshots and reconnects must respect an explicit "Mark as unread".
    if (markRead && document.visibilityState === 'visible' && hasFreshStatus() &&
        isWorkstreamUnread(found.workstream, state.seenAttention)) {
      if (Continuity.validInbox(found.workstream.inbox)) {
        updateInbox(workstreamId, 'unread', false);
      } else {
        state.seenAttention = markAttentionSeen(found.workstream, state.seenAttention);
        saveSeenAttention();
      }
    }
    if (state.taskTab === 'terminal') {
      fetchCurrentTerminal();
    } else {
      fetchWorkstreamActivity(found.workstream.id);
    }
  }

  function setTaskTab(tab) {
    state.taskTab = tab === 'browser' && browserPreview ? 'browser'
      : tab === 'terminal' ? 'terminal' : 'overview';
    // Opening the browser requests a screenshot. Require a new visit
    // after a reload or history navigation, even within the same task.
    if (state.taskTab !== 'browser') rememberTask();
    updateTaskTabUI();
    renderTaskOverview();
    if (state.taskTab === 'terminal') {
      fetchCurrentTerminal();
    } else if (state.taskTab === 'overview' && state.selectedWorkstreamId) {
      fetchWorkstreamActivity(state.selectedWorkstreamId);
    }
  }

  function updateTaskTabUI() {
    cancelQueuedKeys();
    const isTerminal = state.taskTab === 'terminal';
    const isBrowser = state.taskTab === 'browser';
    for (const tab of [els.tabOverview, els.tabTerminal, els.tabBrowser]) {
      setTabSelected(tab, tab.dataset.tab === state.taskTab);
    }
    if (isBrowser) cancelDictation();
    els.taskComposer.hidden = isBrowser;
    browserPreview?.show(isBrowser ? findWorkstream(state.selectedWorkstreamId)?.workstream : null);
    els.panelOverview.hidden = state.taskTab !== 'overview';
    els.panelTerminal.hidden = !isTerminal;
    els.terminalKeys.hidden = !isTerminal;
    els.quickPromptsStrip.hidden = isTerminal;
    els.taskArchiveBtn.hidden = isTerminal || isBrowser;
    els.terminalSettingsBtn.hidden = !isTerminal;
    els.promptInput.setAttribute('autocorrect', isTerminal ? 'off' : 'on');
    els.promptInput.autocapitalize = isTerminal ? 'off' : 'sentences';
    els.promptInput.spellcheck = !isTerminal;
    state.interruptArmedUntil = 0;
    setTerminalSettingsOpen(false);
    if (!isTerminal) cancelTerminalRequest();
    if (isTerminal && state.autoScroll) scrollToBottom();
  }

  // =========================================================================
  // Rendering: Home Inbox, Task Overview, Outbox, Sidebar, Model Usage
  // =========================================================================

  const SECTION_META = {
    needs_you: { label: localize('Needs you'), emptyHint: '' },
    working: { label: localize('Working'), emptyHint: '' },
    ready: { label: localize('Ready & In Review'), emptyHint: '' },
    offline: { label: localize('Offline on Mac'), emptyHint: '' }
  };

  function renderAll() {
    renderConnectionUI();
    renderHeaderBadges();
    if (state.view === 'home') {
      renderModelUsage();
      renderHomeInbox();
      if (!els.sidebarDrawer.inert) renderSidebar();
    } else {
      renderTaskOverview();
      renderComposerState();
    }
  }

  function renderHeaderBadges() {
    // Badges need counts, not another sort of the full inbox on each snapshot.
    let needsYou = 0;
    let otherWaiting = 0;
    for (const proj of state.projects) {
      for (const ws of (proj.workstreams || [])) {
        if (classifyWorkstream(ws) !== 'needs_you') continue;
        needsYou++;
        if (ws.id !== state.selectedWorkstreamId) {
          otherWaiting += 1;
        }
      }
    }
    if (otherWaiting > 0) {
      setText(els.backInboxBadge, String(otherWaiting));
      els.backInboxBadge.hidden = false;
      els.backInboxBtn.setAttribute('aria-label', localize('Back to inbox') + ' · ' + localize('Needs you') + ' ' + otherWaiting);
    } else {
      els.backInboxBadge.hidden = true;
      els.backInboxBtn.setAttribute('aria-label', localize('Back to inbox'));
    }

    // Drawer inbox badge
    if (needsYou > 0) {
      setText(els.drawerInboxCount, String(needsYou));
      els.drawerInboxCount.hidden = false;
    } else {
      els.drawerInboxCount.hidden = true;
    }
    els.drawerInboxBtn.classList.toggle('active', state.view === 'home');
  }

  // Only restore keyboard focus if this exact list held it. Prefer the
  // same action by identity, never a different task now occupying its row.
  function replaceList(list, fragment, fallback) {
    const key = list.contains(document.activeElement) && document.activeElement.dataset.focusKey;
    list.replaceChildren(fragment);
    if (key) {
      const target = [...list.querySelectorAll('[data-focus-key]')].find(el => el.dataset.focusKey === key);
      (target || fallback).focus();
    }
  }

  async function updateInbox(id, field, value) {
    const item = findWorkstream(id)?.workstream.inbox;
    if (!Continuity.validInbox(item) || state.pendingInbox.has(id)) return;
    if (!hasFreshStatus()) {
      showToast(localize('Reconnect to your Mac to change this setting.'));
      return;
    }
    const change = field === 'muted' ? { muted: value } : { unread: value, turn: item.turn };
    state.pendingInbox.add(id);
    renderAll();
    const request = new AbortController();
    const timeout = setTimeout(() => request.abort(), 12000);
    try {
      const response = await apiFetch('/api/workstreams/' + validateWorkstreamId(id) + '/inbox', {
        method: 'PUT', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(change), signal: request.signal
      });
      if (response.status === 409) {
        showToast(localize('This task changed. Check its latest status.'));
        return;
      }
      const result = await response.json();
      if (!response.ok || !Continuity.validInbox(result) || result[field] !== value) {
        throw new Error('Inbox change unconfirmed');
      }
      // Only patch the confirmed field. A different task or turn may already
      // be visible, and the other setting could have changed on the Mac.
      const current = findWorkstream(id)?.workstream.inbox;
      if (current && (field === 'muted' || current.turn === result.turn)) current[field] = value;
    } catch (error) {
      if (error?.code !== 'unauthorized') showToast(localize('Your Mac did not confirm the change. Check the connection and try again.'));
    } finally {
      clearTimeout(timeout);
      state.pendingInbox.delete(id);
      cancelStatusRequest();
      renderAll();
      fetchStatusSilently();
    }
  }

  function renderInboxControls(container, ws) {
    const { id, inbox } = ws;
    container.hidden = !Continuity.validInbox(inbox);
    if (container.hidden) return;
    if (container.dataset.workstreamId !== id) {
      container.replaceChildren();
      container.dataset.workstreamId = id;
      for (const field of ['unread', 'muted']) {
        const button = document.createElement('button');
        button.type = 'button';
        button.dataset.inboxAction = field;
        button.dataset.focusKey = field + '-' + id;
        button.addEventListener('click', () => {
          const current = findWorkstream(id)?.workstream.inbox;
          if (current) updateInbox(id, field, !current[field]);
        });
        container.appendChild(button);
      }
    }
    const pending = state.pendingInbox.has(id);
    container.setAttribute('aria-busy', String(pending));
    for (const button of container.children) {
      const label = button.dataset.inboxAction === 'unread'
        ? (inbox.unread ? localize('Mark as read') : localize('Mark as unread'))
        : (inbox.muted ? localize('Unmute on Mac and phone') : localize('Mute on Mac and phone'));
      if (button.textContent !== label) button.textContent = label;
      button.setAttribute('aria-disabled', String(pending));
    }
  }

  function inboxFlags(ws) {
    const flags = [];
    if (ws.id === state.macWorkstreamId) flags.push(localize('Selected on Mac'));
    if (ws.inbox?.muted) flags.push(localize('Muted'));
    if (state.pendingInbox.has(ws.id)) flags.push(localize('Saving…'));
    const entries = state.outboxByWorkstream.get(ws.id) || [];
    if (hasPendingDelivery(ws.id)) flags.push(localize('Sending to Mac…'));
    else if (entries.some(item => item.unconfirmed && !item.dismissed)) flags.push(localize('Delivery unconfirmed'));
    return flags.join(' · ');
  }

  let lastInboxContent;
  function renderHomeInbox() {
    if (!state.hasSnapshot) return;
    const { sections, counts, totalVisible } = buildInboxGroups(
      state.projects,
      state.seenAttention,
      state.homeFilter
    );

    // Filter pills & counts
    setText(els.countAll, String(counts.all));
    setText(els.countNeedsYou, String(counts.needs_you));
    setText(els.countWorking, String(counts.working));

    const needsFilterBtn = els.homeFilters.querySelector('[data-filter="needs_you"]');
    if (needsFilterBtn) {
      needsFilterBtn.classList.toggle('has-items', counts.needs_you > 0);
    }

    els.homeFilters.querySelectorAll('.filter-pill').forEach((btn) => {
      const active = btn.dataset.filter === state.homeFilter;
      setTabSelected(btn, active);
    });

    els.homeNewWsBtn.hidden = counts.all === 0;
    // Keep button focus, in-progress taps and scroll position across polls.
    // Relative timestamps are the only labels that change on a quiet Mac.
    const content = JSON.stringify([state.homeFilter, state.expandedInboxId, state.projects.length, counts.all, counts.working, sections.map(({bucket, items}) => [
      bucket, items.map(({project, workstream: ws, title, unread}) => [
        ws.id, title, unread, project.name, ws.codingCLI, ws.tmuxActive, ws.agentState,
        Continuity.validInbox(ws.inbox), ws.inbox?.failed, inboxFlags(ws),
        Boolean(ws.agentStateUpdatedAt || ws.lastAccessedAt), ws.stage, ws.pr?.number,
        ws.pr?.state, ws.pr?.isDraft, ws.pr?.checksSummary, ws.pr?.checksPassed,
        ws.pr?.checksTotal, ws.pr?.checksPending, ws.pr?.checksFailed,
        waitingPreview(ws, state.activityByWorkstream.get(ws.id))
      ])
    ])]);
    if (content === lastInboxContent) {
      if (!totalVisible) return;
      const current = new Map(sections.flatMap(section => section.items.map(({ workstream: ws }) =>
        [ws.id, ws.agentStateUpdatedAt || ws.lastAccessedAt])));
      for (const time of els.inboxSections.querySelectorAll('time')) {
        const timestamp = current.get(time.closest('.inbox-card').dataset.workstreamId);
        if (time.dateTime !== timestamp) time.dateTime = timestamp;
        const label = '· ' + formatRelativeTime(time.dateTime);
        if (time.textContent !== label) time.textContent = label;
      }
      return;
    }
    lastInboxContent = content;
    const fragment = document.createDocumentFragment();
    const activeFilter = els.homeFilters.querySelector('.active');
    els.inboxPanel.setAttribute('aria-labelledby', activeFilter.id);

    if (totalVisible === 0) {
      replaceList(els.inboxSections, fragment, activeFilter);
      els.homeEmptyState.hidden = false;
      els.inboxPanel.tabIndex = 0;
      els.inboxPanel.setAttribute('aria-describedby', 'empty-state-title empty-state-body');
      if (state.projects.length === 0) {
        els.emptyStateTitle.textContent = localize('No projects on this Mac');
        els.emptyStateBody.textContent = localize('Add a project in Dockyard on your Mac and your workstreams will appear here automatically.');
        els.emptyStateAction.hidden = true;
      } else if (counts.all === 0) {
        els.emptyStateTitle.textContent = localize('Nothing on deck');
        els.emptyStateBody.textContent = localize('Start a workstream to launch a coding agent from your phone.');
        els.emptyStateAction.textContent = localize('Start a workstream');
        els.emptyStateAction.hidden = false;
      } else if (state.homeFilter === 'needs_you') {
        els.emptyStateTitle.textContent = localize('Nothing needs you right now');
        els.emptyStateBody.textContent = counts.working > 0
          ? countLabel(counts.working, '{count} agent is working in the background.', '{count} agents are working in the background.')
          : localize('All agents are clear. Switch to All to pick up another workstream.');
        els.emptyStateAction.hidden = true;
      } else {
        els.emptyStateTitle.textContent = localize('No agents currently working');
        els.emptyStateBody.textContent = localize('Switch to All to see idle or offline workstreams, or start a new one.');
        els.emptyStateAction.hidden = true;
      }
      return;
    }

    if (els.homeEmptyState.contains(document.activeElement)) activeFilter.focus();
    els.inboxPanel.removeAttribute('aria-describedby');
    els.inboxPanel.tabIndex = -1;
    els.homeEmptyState.hidden = true;

    for (const section of sections) {
      const sectionEl = document.createElement('section');
      sectionEl.className = 'inbox-section';

      const headerEl = document.createElement('h2');
      headerEl.className = 'inbox-section-header';
      headerEl.hidden = state.homeFilter !== 'all';

      const heading = document.createElement('span');
      heading.id = 'inbox-heading-' + section.bucket;
      heading.className = `section-heading ${section.bucket}`;
      heading.textContent = SECTION_META[section.bucket]?.label || section.bucket;

      const countEl = document.createElement('span');
      countEl.id = 'inbox-count-' + section.bucket;
      countEl.className = 'section-count';
      countEl.textContent = String(section.items.length);

      // Expose one named heading in WebKit. A separate count makes a tiny,
      // context-free stop when navigating the inbox with assistive technology.
      headerEl.setAttribute('aria-labelledby', heading.id + ' ' + countEl.id);
      heading.setAttribute('aria-hidden', 'true');
      countEl.setAttribute('aria-hidden', 'true');
      headerEl.appendChild(heading);
      headerEl.appendChild(countEl);
      sectionEl.appendChild(headerEl);

      const listEl = document.createElement('div');
      listEl.className = 'inbox-card-list';

      for (const item of section.items) {
        listEl.appendChild(buildInboxCard(item));
      }

      sectionEl.appendChild(listEl);
      fragment.appendChild(sectionEl);
    }
    replaceList(els.inboxSections, fragment, activeFilter);
  }

  function buildInboxCard({ project, workstream: ws, bucket, unread, title }) {
    const copy = resolveStatusCopy(ws);
    const row = document.createElement('div');
    row.className = 'inbox-row ' + bucket;
    row.dataset.workstreamId = ws.id;
    const card = document.createElement('button');
    card.type = 'button';
    card.className = 'inbox-card ' + bucket;
    card.dataset.workstreamId = ws.id;
    card.dataset.focusKey = 'task-' + ws.id;
    card.addEventListener('click', () => openTask(ws.id));
    row.appendChild(card);

    const titleEl = document.createElement('span');
    titleEl.className = 'inbox-card-title';
    if (unread) {
      const dot = document.createElement('span');
      dot.className = 'unread-indicator';
      dot.setAttribute('aria-label', localize('Unread attention item'));
      titleEl.appendChild(dot);
    }
    titleEl.appendChild(document.createTextNode(title));
    card.appendChild(titleEl);

    const context = document.createElement('span');
    context.className = 'inbox-card-project-row';
    context.appendChild(createProviderIconSpan(ws.codingCLI));
    const projectName = document.createElement('span');
    projectName.className = 'inbox-project-name';
    projectName.textContent = project.name || localize('Project');
    context.appendChild(projectName);

    const time = formatRelativeTime(ws.agentStateUpdatedAt || ws.lastAccessedAt);
    if (time) {
      const timestamp = document.createElement('time');
      timestamp.dateTime = ws.agentStateUpdatedAt || ws.lastAccessedAt;
      timestamp.className = 'inbox-timestamp';
      timestamp.textContent = '· ' + time;
      context.appendChild(timestamp);
    }
    card.appendChild(context);
    const flags = inboxFlags(ws);
    if (flags) {
      const meta = document.createElement('span');
      meta.className = 'inbox-flags';
      meta.textContent = flags;
      card.appendChild(meta);
    }

    // The section already conveys ordinary status. Surface questions and
    // review results here, with branch and git details on the task itself.
    if (bucket === 'needs_you') {
      const preview = document.createElement('span');
      preview.className = 'inbox-card-preview';
      preview.textContent = waitingPreview(ws, state.activityByWorkstream.get(ws.id)) || copy.explanation;
      card.appendChild(preview);
    } else if (ws.pr?.number) {
      const checks = formatChecksBadge(ws.pr);
      const stateLabel = ws.pr.state === 'MERGED' ? localize('merged') : ws.pr.state === 'CLOSED' ? localize('closed')
        : ws.pr.isDraft ? localize('draft') : checks && checks.tone !== 'unknown' ? checks.label.toLowerCase() : localize('open');
      const pr = document.createElement('span');
      pr.className = 'inbox-review ' + (checks?.tone || '');
      pr.textContent = 'PR #' + ws.pr.number + ' · ' + stateLabel;
      card.appendChild(pr);
    } else if (copy.pillClass === 'review' || copy.pillClass === 'unknown') {
      const status = document.createElement('span');
      status.className = 'inbox-review';
      status.textContent = copy.pillLabel;
      card.appendChild(status);
    }

    if (ws.tmuxActive !== false) {
      const terminal = document.createElement('button');
      terminal.type = 'button';
      terminal.className = 'inbox-terminal';
      terminal.dataset.focusKey = 'terminal-' + ws.id;
      terminal.setAttribute('aria-label', localize('Open terminal') + ' · ' + title);
      terminal.innerHTML = '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="4" width="20" height="16" rx="4"/><path d="m6.5 9 3 3-3 3M13 15h4"/></svg>';
      terminal.addEventListener('click', () => openTask(ws.id));
      row.appendChild(terminal);
    }
    if (Continuity.validInbox(ws.inbox)) {
      const expanded = state.expandedInboxId === ws.id;
      const options = document.createElement('button');
      options.type = 'button';
      options.className = 'inbox-options';
      options.dataset.inboxAction = 'options';
      options.dataset.focusKey = 'options-' + ws.id;
      options.textContent = '•••';
      options.setAttribute('aria-label', localize('Inbox options for {title}', { title }));
      options.setAttribute('aria-expanded', String(expanded));
      options.addEventListener('click', () => {
        state.expandedInboxId = expanded ? null : ws.id;
        renderHomeInbox();
      });
      row.appendChild(options);
      if (expanded) {
        const controls = document.createElement('div');
        controls.className = 'inbox-controls';
        renderInboxControls(controls, ws);
        row.appendChild(controls);
      }
    }
    return row;
  }

  function updateTerminalKeys(ws) {
    const enabled = ws && ws.tmuxActive !== false && hasFreshStatus() && !state.isSendingAction;
    if (!enabled) cancelQueuedKeys();
    for (const key of els.terminalKeys.children) key.disabled = !enabled;
    els.terminalKeys.querySelector('[data-key="ctrl-c"]').classList.toggle('armed', Date.now() < state.interruptArmedUntil);
  }

  function fitTaskTitle() {
    const { currentWsName, currentWsProject, taskHeroTitle, taskFullProject } = els;
    if (!currentWsName.clientWidth || state.taskTab !== 'overview') return;
    taskHeroTitle.hidden = taskHeroTitle.textContent === currentWsName.textContent &&
      currentWsName.scrollHeight <= currentWsName.clientHeight + 1;
    taskFullProject.hidden = currentWsProject.scrollHeight <= currentWsProject.clientHeight + 1;
  }

  function renderTaskOverview() {
    if (state.view !== 'task') return;
    const found = findWorkstream(state.selectedWorkstreamId);
    if (!found) {
      navigateToHome(true);
      return;
    }

    const { project, workstream: ws } = found;
    const copy = resolveStatusCopy(ws);
    const activity = state.activityByWorkstream.get(ws.id);

    const displayTitle = workstreamDisplayTitle(ws);
    // Header title
    if (els.currentWsName.textContent !== displayTitle) els.currentWsName.textContent = displayTitle;
    if (els.currentWsProject.textContent !== project.name) els.currentWsProject.textContent = project.name;
    if (state.taskTab === 'browser') return;
    // The approval row is shared by the terminal and command history.
    const showApproval = canShowApprovalControls(ws, activity);
    els.taskApprovalBar.hidden = !showApproval;
    els.btnApprove.disabled = state.isSendingAction || !hasFreshStatus();
    els.btnDeny.disabled = state.isSendingAction || !hasFreshStatus();

    if (state.taskTab === 'terminal') {
      updateTerminalKeys(ws);
      return;
    }

    renderRecentCommands(ws, activity);

    // Status hero card
    els.taskStatusCard.classList.toggle('waiting', copy.pillClass === 'waiting');
    els.taskStatusBadge.className = `status-pill ${copy.pillClass}`;
    els.taskStatusLabel.textContent = copy.pillLabel;
    renderInboxControls(els.taskInboxControls, ws);

    const updatedRef = ws.agentStateUpdatedAt || state.serverGeneratedAt || state.lastConfirmedAt;
    const rel = formatRelativeTime(updatedRef);
    els.taskFreshness.textContent = rel || localize('Live');

    // Only repeat a title in the scrollable area if it did not fit above.
    const description = typeof ws.taskDescription === 'string' ? ws.taskDescription.trim() : '';
    const [fullTitle, ...body] = (description || displayTitle).split(/\r?\n/);
    els.taskHeroTitle.textContent = fullTitle;
    els.taskFullProject.textContent = project.name;
    fitTaskTitle();
    const question = waitingPreview(ws, activity);
    els.taskStatusExplanation.textContent = question || copy.explanation;
    els.taskStatusExplanation.hidden = ['working', 'idle', 'review', 'offline'].includes(copy.pillClass);
    els.taskStatusExplanation.classList.toggle('question', Boolean(question));

    // Task goal / description (only if richer than title or explicitly present)
    const goal = description ? body.join('\n').trim() : ws.initialPromptPreview;
    els.taskGoalText.hidden = !goal || goal === displayTitle;
    els.taskGoalText.textContent = goal || '';

    // Meta chips: provider, branch, ports
    els.taskMetaChips.replaceChildren();

    const providerChip = document.createElement('span');
    providerChip.className = 'meta-pill';
    providerChip.appendChild(createProviderIconSpan(ws.codingCLI));
    providerChip.appendChild(document.createTextNode(ws.codingCLIName || ws.codingCLI || localize('Agent')));
    els.taskMetaChips.appendChild(providerChip);
    if (ws.model) {
      const model = document.createElement('span');
      model.className = 'meta-pill mono';
      model.textContent = ws.model;
      els.taskMetaChips.appendChild(model);
    }

    if (ws.branch) {
      const branchChip = document.createElement('span');
      branchChip.className = 'meta-pill mono';
      branchChip.textContent = ws.branch;
      els.taskMetaChips.appendChild(branchChip);
    }

    if (ws.chromeActive) {
      const chromeChip = document.createElement('span');
      chromeChip.className = 'meta-pill chrome';
      chromeChip.textContent = localize('Browser tool active');
      els.taskMetaChips.appendChild(chromeChip);
    }

    // Secondary Actions: Focus Reply (when waiting without approval buttons) + Safe 2-tap Stop Agent (when working)
    const showFocusReply = ws.agentState === 'waiting' && ws.tmuxActive !== false && !showApproval;
    const showStopAgent = ws.agentState === 'working' && ws.tmuxActive !== false;
    els.btnFocusReply.hidden = !showFocusReply;
    els.btnInterruptSafe.hidden = !showStopAgent;
    els.btnInterruptSafe.disabled = !hasFreshStatus() || state.isSendingAction;

    const isArmed = Date.now() < state.interruptArmedUntil;
    els.btnInterruptSafe.classList.toggle('armed', isArmed);
    els.btnInterruptSafe.textContent = isArmed ? localize('Tap again to interrupt (Ctrl+C)') : localize('Stop agent');

    // Offline notice
    const isOffline = ws.tmuxActive === false;
    els.taskOfflineNotice.hidden = !isOffline;
    if (isOffline) {
      if (state.host && state.host.tmuxInstalled === false) {
        els.taskOfflineText.textContent = localize('Tmux is not installed on your Mac. Install tmux (brew install tmux) to control agents remotely.');
      } else if (state.host && state.host.tmuxEnabled === false) {
        els.taskOfflineText.textContent = localize('Persistent Sessions (Tmux Mode) is disabled in Dockyard Mac settings. Enable it and reopen this workstream to reply from your phone.');
      } else {
        els.taskOfflineText.textContent = localize('This workstream is not currently attached to a tmux session on your Mac, so remote replies cannot be delivered yet.');
      }
    }

    if (!els.sessionDetails.open) return;

    // Verified Helpers Card (ONLY when provider reports real subagent events!)
    const verifiedSubagents = (ws.capabilities?.reportsSubagentState && Array.isArray(ws.subagents))
      ? ws.subagents
      : [];
    if (verifiedSubagents.length > 0) {
      els.taskHelpersCard.hidden = false;
      els.taskHelpersCount.textContent = String(verifiedSubagents.length);
      els.taskHelpersList.replaceChildren();
      for (const sub of verifiedSubagents) {
        const li = document.createElement('li');
        li.className = 'helper-row';
        const nameWrap = document.createElement('span');
        nameWrap.className = 'helper-name';
        const dot = document.createElement('span');
        dot.className = 'helper-dot';
        dot.setAttribute('aria-hidden', 'true');
        nameWrap.appendChild(dot);
        nameWrap.appendChild(document.createTextNode(sub.type || localize('Helper')));

        const timeSpan = document.createElement('span');
        timeSpan.className = 'helper-time';
        timeSpan.textContent = formatRelativeTime(sub.updatedAt) || localize('Active');

        li.appendChild(nameWrap);
        li.appendChild(timeSpan);
        els.taskHelpersList.appendChild(li);
      }
    } else {
      els.taskHelpersCard.hidden = true;
    }

    // Outcome & Evidence Summary Card (P0.3)
    renderOutcomeCard(ws, activity);

    // Activity Timeline Card (P0.3)
    renderActivityCard(ws, activity);

    // Outbox Card
    renderOutboxCard(ws);
  }

  let lastOutcome;
  function renderOutcomeCard(ws, activity) {
    const outcome = (activity && activity.outcome) ? activity.outcome : {
      branch: ws.branch || ws.name,
      baseBranch: 'main',
      commitsAhead: Number(ws.gitSummary?.commitsAhead) || 0,
      uncommittedCount: Number(ws.gitSummary?.uncommittedCount) || 0,
      hasUnpushedCommits: Boolean(ws.gitSummary?.hasUnpushedCommits),
      recentCommits: [],
      changedFiles: [],
      changedFilesTruncated: false,
      pr: ws.pr || null,
      listeningPorts: Array.isArray(ws.listeningPorts) ? ws.listeningPorts : []
    };

    const content = JSON.stringify([ws.id, ws.agentState, outcome, state.outcomeDetailsExpanded]);
    if (content === lastOutcome) return;
    lastOutcome = content;
    if (!hasOutcomeEvidence(outcome)) {
      els.taskOutcomeCard.hidden = true;
      return;
    }

    els.taskOutcomeCard.hidden = false;
    const isCompleteOutcome = Boolean(
      (outcome.pr && outcome.pr.state === 'MERGED') ||
      (ws.agentState === 'idle' && (outcome.commitsAhead > 0 || outcome.pr))
    );
    els.taskOutcomeCard.classList.toggle('complete', isCompleteOutcome);

    // Right-hand outcome badge
    if (outcome.pr && outcome.pr.state === 'MERGED') {
      els.taskOutcomeBadge.textContent = localize('Merged');
    } else if (ws.agentState === 'idle' && (outcome.commitsAhead > 0 || outcome.uncommittedCount > 0)) {
      els.taskOutcomeBadge.textContent = localize('Ready to verify');
    } else if (ws.agentState === 'working') {
      els.taskOutcomeBadge.textContent = localize('In progress');
    } else {
      els.taskOutcomeBadge.textContent = outcome.baseBranch ? localize('vs {branch}', { branch: outcome.baseBranch }) : '';
    }

    // Stats row
    els.taskOutcomeStats.replaceChildren();
    const commitsAhead = Number(outcome.commitsAhead) || 0;
    const uncommittedCount = Number(outcome.uncommittedCount) || 0;
    const recentCommits = Array.isArray(outcome.recentCommits) ? outcome.recentCommits : [];
    const changedFiles = Array.isArray(outcome.changedFiles) ? outcome.changedFiles : [];

    const commitLabel = countLabel(commitsAhead || recentCommits.length, '{count} commit ahead', '{count} commits ahead');
    const fileLabel = countLabel(uncommittedCount || changedFiles.length, '{count} uncommitted file', '{count} uncommitted files');
    if (commitsAhead > 0 && !recentCommits.length) {
      const pill = document.createElement('span');
      pill.className = 'outcome-stat-pill';
      pill.textContent = commitLabel;
      els.taskOutcomeStats.appendChild(pill);
    }

    if (uncommittedCount > 0 && !changedFiles.length) {
      const pill = document.createElement('span');
      pill.className = 'outcome-stat-pill warn';
      pill.textContent = fileLabel;
      els.taskOutcomeStats.appendChild(pill);
    }

    if (outcome.hasUnpushedCommits) {
      const pill = document.createElement('span');
      pill.className = 'outcome-stat-pill';
      pill.textContent = localize('Unpushed commits');
      els.taskOutcomeStats.appendChild(pill);
    }

    if (outcome.pr && outcome.pr.hasConflicts) {
      const pill = document.createElement('span');
      pill.className = 'outcome-stat-pill danger';
      pill.textContent = localize('Merge conflicts');
      els.taskOutcomeStats.appendChild(pill);
    }

    els.taskOutcomeStats.hidden = !els.taskOutcomeStats.childElementCount;

    // Evidence links row (PR, CI checks, GitHub branch, local preview ports)
    els.taskOutcomeLinks.replaceChildren();
    let linkCount = 0;

    if (outcome.pr && outcome.pr.number) {
      const pr = outcome.pr;
      const prState = pr.state === 'MERGED' ? localize('Merged') : (pr.isDraft ? localize('Draft') : (pr.state === 'CLOSED' ? localize('Closed') : localize('open')));
      const safePrUrl = sanitizeGitHostUrl(pr.url);
      if (safePrUrl) {
        const a = document.createElement('a');
        a.className = 'evidence-link-btn';
        a.href = safePrUrl;
        a.target = '_blank';
        a.rel = 'noopener noreferrer';
        a.textContent = `PR #${pr.number} · ${prState} ↗`;
        els.taskOutcomeLinks.appendChild(a);
        linkCount += 1;
      }

      const checks = formatChecksBadge(pr);
      if (checks) {
        const badge = document.createElement('span');
        badge.className = `checks-badge ${checks.tone}`;
        const dot = document.createElement('span');
        dot.className = 'dot';
        dot.setAttribute('aria-hidden', 'true');
        badge.appendChild(dot);
        badge.appendChild(document.createTextNode(checks.label));
        els.taskOutcomeLinks.appendChild(badge);
        linkCount += 1;
      }
    }

    const safeBranchUrl = sanitizeGitHostUrl(outcome.githubBranchUrl);
    if (safeBranchUrl) {
      const a = document.createElement('a');
      a.className = 'evidence-link-btn secondary';
      a.href = safeBranchUrl;
      a.target = '_blank';
      a.rel = 'noopener noreferrer';
      a.textContent = localize('GitHub branch ↗');
      els.taskOutcomeLinks.appendChild(a);
      linkCount += 1;
    }

    if (Array.isArray(outcome.listeningPorts)) {
      for (const port of outcome.listeningPorts) {
        const portNum = parseInt(port, 10);
        if (portNum > 0 && portNum <= 65535) {
          const a = document.createElement('a');
          a.className = 'evidence-link-btn secondary';
          a.href = `http://${window.location.hostname}:${portNum}`;
          a.target = '_blank';
          a.rel = 'noopener noreferrer';
          a.textContent = localize('Preview :{port} ↗', { port: portNum });
          els.taskOutcomeLinks.appendChild(a);
          linkCount += 1;
        }
      }
    }

    els.taskOutcomeLinks.hidden = linkCount === 0;

    // Progressive disclosure for recent commits & modified files
    if (recentCommits.length === 0 && changedFiles.length === 0) {
      els.taskOutcomeDisclosureWrap.hidden = true;
      return;
    }

    els.taskOutcomeDisclosureWrap.hidden = false;
    const summaryParts = [];
    if (recentCommits.length > 0) summaryParts.push(commitLabel);
    if (changedFiles.length > 0) summaryParts.push(fileLabel);
    els.outcomeDisclosureLabel.textContent = summaryParts.join(' · ');
    els.btnToggleOutcomeDetails.setAttribute('aria-expanded', String(state.outcomeDetailsExpanded));
    els.taskOutcomeDetails.hidden = !state.outcomeDetailsExpanded;

    if (state.outcomeDetailsExpanded) {
      els.taskOutcomeDetails.replaceChildren();

      if (recentCommits.length > 0) {
        const block = document.createElement('div');
        const subhead = document.createElement('div');
        subhead.className = 'outcome-subhead';
        subhead.textContent = localize('Recent commits');
        block.appendChild(subhead);

        const ul = document.createElement('ul');
        ul.className = 'outcome-list';
        for (const c of recentCommits) {
          const li = document.createElement('li');
          li.className = 'outcome-commit-row';
          const hash = document.createElement('span');
          hash.className = 'commit-hash';
          hash.textContent = c.hash || '';
          const subj = document.createElement('span');
          subj.className = 'commit-subject';
          subj.textContent = c.subject || '';
          li.appendChild(hash);
          li.appendChild(subj);
          ul.appendChild(li);
        }
        block.appendChild(ul);
        els.taskOutcomeDetails.appendChild(block);
      }

      if (changedFiles.length > 0) {
        const block = document.createElement('div');
        const subhead = document.createElement('div');
        subhead.className = 'outcome-subhead';
        subhead.textContent = localize('Uncommitted changes');
        block.appendChild(subhead);

        const ul = document.createElement('ul');
        ul.className = 'outcome-list';
        for (const f of changedFiles) {
          const li = document.createElement('li');
          li.className = 'outcome-file-row';
          const tag = document.createElement('span');
          const status = f.status === 'untracked' ? 'untracked' : 'modified';
          tag.className = `file-status-tag ${status}`;
          tag.textContent = status === 'untracked' ? localize('NEW') : localize('MOD');
          const filePath = document.createElement('span');
          filePath.className = 'file-path-text';
          filePath.textContent = f.path || '';
          li.appendChild(tag);
          li.appendChild(filePath);
          ul.appendChild(li);
        }
        block.appendChild(ul);
        if (outcome.changedFilesTruncated && uncommittedCount > changedFiles.length) {
          const more = document.createElement('div');
          more.className = 'outcome-truncated-note';
          more.textContent = localize('+{count} more files on disk', { count: uncommittedCount - changedFiles.length });
          block.appendChild(more);
        }
        els.taskOutcomeDetails.appendChild(block);
      }
    }
  }

  let lastCommandContent;
  function renderRecentCommands(ws, activity) {
    const offline = ws.tmuxActive === false || activity?.tmuxActive === false;
    els.commandCard.hidden = offline;
    if (offline) return;
    // A pane capture time is not the time the command ran. Only flag stale data.
    const capturedAt = parseTimestampMs(activity?.capturedAt);
    els.commandTime.textContent = isSnapshotStale(capturedAt)
      ? localize('Updated {time}', { time: formatRelativeTime(capturedAt) }) : '';
    const commands = Array.isArray(activity?.recentCommands) ? activity.recentCommands.slice(0, 8) : [];
    const output = !commands.length && Array.isArray(activity?.lines) ? activity.lines.slice(-8).join('\n') : '';
    const content = JSON.stringify([ws.id, Boolean(activity), commands, output]);
    if (content === lastCommandContent) return;
    if (els.commandCard.dataset.workstreamId === ws.id && hasTerminalSelection(els.commandCard)) return;
    lastCommandContent = content;
    els.commandCard.dataset.workstreamId = ws.id;
    els.commandHeading.textContent = commands.length ? localize('Recent commands') : localize('Latest output');
    els.commandCaption.textContent = commands.length ? localize('From the terminal, newest first')
      : output ? localize('No commands detected in the latest output.')
      : activity ? localize('No recent output lines yet.') : localize('Loading latest activity…');
    els.commandOutput.hidden = !output;
    els.commandOutput.textContent = output;
    els.commandList.hidden = !commands.length;
    els.commandList.replaceChildren(...commands.map(command => {
      const item = document.createElement('li');
      const code = document.createElement('code');
      code.dir = 'ltr';
      code.textContent = command;
      item.appendChild(code);
      return item;
    }));
  }

  let lastActivityContent;
  function renderActivityCard(ws, activity) {
    const isRaw = state.activityMode === 'raw';
    els.taskActivityTime.textContent = activity?.capturedAt ? formatRelativeTime(activity.capturedAt) : '';
    const truthNote = resolveProviderTruthNote(ws, activity?.providerDetail);
    const content = JSON.stringify([
      ws.id, ws.tmuxActive, isRaw, truthNote, activity?.tmuxActive, activity?.groupedNoiseCount,
      isRaw ? activity?.lines : activity?.milestones
    ]);
    if (content === lastActivityContent) return;
    if (isRaw && els.taskActivityBody.dataset.workstreamId === ws.id &&
        hasTerminalSelection(els.taskActivityBody)) return;
    lastActivityContent = content;
    const raw = els.taskActivityBody;
    const wasReading = raw.dataset.workstreamId === ws.id && !raw.hidden &&
      raw.scrollHeight - raw.scrollTop - raw.clientHeight > 12;
    raw.dataset.workstreamId = ws.id;
    const previousTop = raw.scrollTop;
    setTabSelected(els.btnActivityTimeline, !isRaw);
    setTabSelected(els.btnActivityRaw, isRaw);

    els.taskTimelinePanel.hidden = isRaw;
    els.taskActivityBody.hidden = !isRaw;

    if (truthNote) {
      els.taskProviderTruthNote.textContent = truthNote;
      els.taskProviderTruthNote.hidden = false;
    } else {
      els.taskProviderTruthNote.hidden = true;
    }

    els.taskTimelineList.replaceChildren();
    els.taskActivityBody.replaceChildren();
    els.taskActivityBody.classList.remove('muted');

    if (!activity) {
      els.taskActivityTime.textContent = '';
      els.taskTimelineMeta.textContent = '';
      const msg = ws.tmuxActive === false
        ? localize('No live activity while session is offline.')
        : localize('Fetching latest activity…');
      if (isRaw) {
        els.taskActivityBody.classList.add('muted');
        els.taskActivityBody.textContent = msg;
      } else {
        const li = document.createElement('li');
        li.className = 'timeline-empty';
        li.textContent = msg;
        els.taskTimelineList.appendChild(li);
      }
      return;
    }

    if (activity.tmuxActive === false) {
      els.taskTimelineMeta.textContent = localize('Session offline');
      const msg = localize('Session is currently offline on your Mac.');
      if (isRaw) {
        els.taskActivityBody.classList.add('muted');
        els.taskActivityBody.textContent = msg;
      } else {
        const li = document.createElement('li');
        li.className = 'timeline-empty';
        li.textContent = msg;
        els.taskTimelineList.appendChild(li);
      }
      return;
    }

    // Populate raw lines panel
    const lines = Array.isArray(activity.lines) ? activity.lines : [];
    if (isRaw && lines.length === 0) {
      els.taskActivityBody.classList.add('muted');
      els.taskActivityBody.textContent = localize('No recent output lines yet.');
    } else if (isRaw) {
      raw.innerHTML = ansiToHtml(lines.join('\n'));
      raw.scrollTop = wasReading ? previousTop : raw.scrollHeight;
    }
    if (isRaw) return;

    // Populate grouped milestone timeline
    const milestones = Array.isArray(activity.milestones) ? activity.milestones : [];
    const groupedNoise = Number(activity.groupedNoiseCount) || 0;

    if (milestones.length === 0) {
      els.taskTimelineMeta.textContent = '';
      const li = document.createElement('li');
      li.className = 'timeline-empty';
      li.textContent = lines.length > 0
        ? localize('No major milestones yet — switch to Raw to view recent lines.')
        : localize('Waiting for agent activity…');
      els.taskTimelineList.appendChild(li);
      return;
    }

    const metaParts = [countLabel(milestones.length, '{count} milestone', '{count} milestones')];
    if (groupedNoise > 0) {
      metaParts.push(countLabel(groupedNoise, '{count} verbose line grouped', '{count} verbose lines grouped'));
    }
    els.taskTimelineMeta.textContent = metaParts.join(' · ');

    for (const item of milestones) {
      const meta = milestoneKindMeta(item.kind);
      const li = document.createElement('li');
      li.className = `timeline-item ${meta.tone}`;

      const rail = document.createElement('div');
      rail.className = 'timeline-rail';
      rail.setAttribute('aria-hidden', 'true');
      const dot = document.createElement('span');
      dot.className = 'timeline-dot';
      const connector = document.createElement('span');
      connector.className = 'timeline-line';
      rail.appendChild(dot);
      rail.appendChild(connector);

      const content = document.createElement('div');
      content.className = 'timeline-content';

      const topRow = document.createElement('div');
      topRow.className = 'timeline-top-row';
      const kindTag = document.createElement('span');
      kindTag.className = 'timeline-kind-tag';
      kindTag.textContent = meta.label;
      topRow.appendChild(kindTag);

      const grouped = Number(item.groupedCount) || 1;
      if (grouped > 1) {
        const gPill = document.createElement('span');
        gPill.className = 'timeline-grouped-pill';
        gPill.textContent = localize('×{count} grouped', { count: grouped });
        topRow.appendChild(gPill);
      }

      const headline = document.createElement('div');
      headline.className = 'timeline-headline';
      headline.textContent = item.title || '';

      content.appendChild(topRow);
      content.appendChild(headline);

      if (item.detail && item.detail !== item.title) {
        const detail = document.createElement('div');
        detail.className = 'timeline-detail';
        detail.textContent = item.detail;
        content.appendChild(detail);
      }

      li.appendChild(rail);
      li.appendChild(content);
      els.taskTimelineList.appendChild(li);
    }
  }

  function renderOutboxCard(ws) {
    const entries = state.outboxByWorkstream.get(ws.id) || [];
    if (entries.length === 0) {
      els.taskOutboxCard.hidden = true;
      return;
    }

    // Upgrade delivered entries to 'resumed' when agent transitioned to working after delivery
    let mutated = false;
    const stateUpdatedMs = parseTimestampMs(ws.agentStateUpdatedAt);
    for (const entry of entries) {
      if (entry.status === 'delivered' && ws.agentState === 'working') {
        const deliveredMs = parseTimestampMs(entry.deliveredAt) || entry.createdAt;
        if (!stateUpdatedMs || stateUpdatedMs >= deliveredMs - 2000) {
          entry.status = 'resumed';
          mutated = true;
        }
      }
    }
    if (mutated) saveOutbox();

    els.taskOutboxCard.hidden = false;
    const fragment = document.createDocumentFragment();

    // Newest first
    const recent = entries.slice().reverse();
    for (const entry of recent) {
      const li = document.createElement('li');
      li.className = `outbox-item ${entry.status === 'failed' ? 'failed' : ''}`;

      const textDiv = document.createElement('div');
      textDiv.className = 'outbox-item-text';
      textDiv.textContent = entry.label;
      li.appendChild(textDiv);

      const footer = document.createElement('div');
      footer.className = 'outbox-item-footer';

      const statusSpan = document.createElement('span');
      statusSpan.className = `outbox-status ${entry.status}`;
      if (entry.status === 'pending') {
        statusSpan.textContent = localize('Sending to Mac…');
      } else if (entry.status === 'resumed') {
        statusSpan.textContent = localize('Accepted · agent working ({time})', { time: formatRelativeTime(entry.deliveredAt || entry.createdAt) });
      } else if (entry.status === 'delivered') {
        const dupNote = entry.duplicate ? localize(' (already delivered)') : '';
        statusSpan.textContent = localize('Delivered to session') + dupNote + ' · ' + formatRelativeTime(entry.deliveredAt || entry.createdAt);
      } else if (entry.unconfirmed) {
        statusSpan.textContent = localize('Delivery unconfirmed. Check the terminal before retrying.');
      } else {
        statusSpan.textContent = entry.error || localize('Delivery failed');
      }
      footer.appendChild(statusSpan);

      if (entry.status === 'failed' && canRetryDelivery(entry, ws)) {
        const retryBtn = document.createElement('button');
        retryBtn.type = 'button';
        retryBtn.className = 'outbox-retry-btn';
        retryBtn.dataset.focusKey = entry.clientMessageId;
        retryBtn.textContent = localize('Retry');
        retryBtn.addEventListener('click', () => {
          retryOutboxEntry(ws.id, entry.clientMessageId);
        });
        footer.appendChild(retryBtn);
      }

      li.appendChild(footer);
      fragment.appendChild(li);
    }
    replaceList(els.taskOutboxList, fragment, els.promptInput);
  }

  function renderComposerState() {
    const found = findWorkstream(state.selectedWorkstreamId);
    const ws = found ? found.workstream : null;
    const isOffline = !ws || ws.tmuxActive === false;
    const hasText = els.promptInput.value.trim().length > 0;
    const hasReadyAttachment = Boolean(state.pendingAttachment && state.pendingAttachment.status === 'ready');
    const attachmentUnavailable = state.pendingAttachment && !hasReadyAttachment;

    const banner = state.failedSendInfo?.workstreamId === state.selectedWorkstreamId ? state.failedSendInfo : null;
    const delivered = banner?.type === 'success' && !state.speechRecognition && !hasText && !state.pendingAttachment;
    els.sendBtn.classList.toggle('delivered', delivered);
    els.promptInput.classList.toggle('delivered', delivered);
    if (state.speechRecognition) {
      els.promptInput.placeholder = localize('Listening…');
    } else if (delivered) {
      els.promptInput.placeholder = localize('Delivered to session');
    } else if (ws && ws.agentState === 'waiting' && ws.tmuxActive !== false) {
      els.promptInput.placeholder = localize('Reply to agent…');
    } else if (isOffline) {
      els.promptInput.placeholder = localize('Offline — draft saved…');
    } else {
      els.promptInput.placeholder = localize('Message agent…');
    }

    els.sendBtn.disabled = state.isSendingReply || Boolean(state.speechRecognition) || attachmentUnavailable || (!hasText && !hasReadyAttachment);

    els.sendBtn.setAttribute('aria-busy', String(state.isSendingReply));

    const entries = state.outboxByWorkstream.get(ws?.id) || [];
    const pending = hasPendingDelivery(ws?.id);
    const unconfirmed = entries.find(entry => entry.unconfirmed && !entry.dismissed);
    els.composerStatusBanner.classList.toggle('pending', pending);
    els.composerDismissBtn.hidden = pending;
    if (pending || banner?.type === 'error' || unconfirmed) {
      els.composerStatusBanner.hidden = false;
      const text = pending ? localize('Sending to Mac…') : banner?.type === 'error'
        ? banner.message : localize('Delivery unconfirmed. Check the terminal before retrying.');
      setText(els.composerStatusText, text);
      els.promptInput.setAttribute('aria-describedby', 'composer-status-text');
      els.composerRetryBtn.hidden = pending || !banner?.canRetry;
    } else {
      els.promptInput.removeAttribute('aria-describedby');
      if (els.composerStatusBanner.contains(document.activeElement)) els.promptInput.focus();
      els.composerStatusBanner.hidden = true;
    }

    // Attachment preview strip
    const att = state.pendingAttachment;
    els.imageBtn.classList.toggle('uploading', att?.status === 'uploading');
    els.imageBtn.disabled = att?.status === 'uploading';
    if (att) {
      els.attachmentStrip.hidden = false;
      els.attachmentStrip.className = `attachment-strip ${att.status}`;
      if (att.previewUrl && els.attachmentThumb.src !== att.previewUrl) {
        els.attachmentThumb.src = att.previewUrl;
      }
      els.attachmentName.textContent = att.name || localize('Photo');
      if (att.status === 'uploading') {
        els.attachmentState.textContent = localize('Uploading to Mac…');
        els.attachmentRetryBtn.hidden = true;
      } else if (att.status === 'ready') {
        els.attachmentState.textContent = localize('Attached · ready to send');
        els.attachmentRetryBtn.hidden = true;
      } else {
        els.attachmentState.textContent = att.error || localize('Upload failed');
        els.attachmentRetryBtn.hidden = false;
      }
    } else {
      els.attachmentStrip.hidden = true;
    }
  }

  let lastDrawerContent;
  function renderSidebar() {
    const content = !state.hasSnapshot ? state.wsState : JSON.stringify(state.projects.map(proj => [proj.id, proj.name,
      (proj.workstreams || []).map(ws => [ws.id, ws.name, workstreamDisplayTitle(ws), ws.branch,
        ws.agentState, ws.tmuxActive, ws.stage, ws.capabilities?.reportsMainAgentState])]));
    if (content === lastDrawerContent) return;
    lastDrawerContent = content;
    const fragment = document.createDocumentFragment();

    if (!state.projects || state.projects.length === 0) {
      const emptyMsg = document.createElement('div');
      emptyMsg.className = 'empty-projects-msg';
      emptyMsg.textContent = state.hasSnapshot ? localize('No active projects found')
        : state.wsState === 'connecting' ? localize('Connecting to your Mac…') : localize('Not connected');
      replaceList(els.drawerContent, emptyMsg, els.drawerCloseBtn);
      return;
    }

    for (const proj of state.projects) {
      const groupEl = document.createElement('div');
      groupEl.className = 'project-group';

      const headerEl = document.createElement('div');
      headerEl.className = 'project-header';

      const titleEl = document.createElement('div');
      titleEl.className = 'project-title';
      titleEl.textContent = proj.name || localize('Untitled');
      headerEl.appendChild(titleEl);

      const addBtn = document.createElement('button');
      addBtn.type = 'button';
      addBtn.className = 'add-ws-btn';
      addBtn.dataset.focusKey = 'add-' + proj.id;
      addBtn.title = localize('New workstream in {project}', { project: proj.name });
      addBtn.setAttribute('aria-label', addBtn.title);
      addBtn.textContent = '+';
      addBtn.addEventListener('click', (e) => {
        e.stopPropagation();
        openNewWorkstreamModal(proj, addBtn);
      });

      headerEl.appendChild(addBtn);
      groupEl.appendChild(headerEl);

      const titleCounts = new Map();
      for (const ws of (proj.workstreams || [])) {
        const title = workstreamDisplayTitle(ws);
        titleCounts.set(title, (titleCounts.get(title) || 0) + 1);
      }

      for (const ws of (proj.workstreams || [])) {
        const copy = resolveStatusCopy(ws);

        const row = document.createElement('div');
        row.className = 'drawer-ws-row';

        const card = document.createElement('button');
        card.type = 'button';
        card.className = 'workstream-card';
        card.dataset.id = ws.id;
        card.dataset.focusKey = 'task-' + ws.id;

        const nameSpan = document.createElement('span');
        nameSpan.className = 'ws-name';
        nameSpan.textContent = workstreamDisplayTitle(ws);

        const badge = document.createElement('span');
        badge.className = `status-pill ${copy.pillClass}`;
        const dot = document.createElement('span');
        dot.className = 'dot';
        dot.setAttribute('aria-hidden', 'true');
        badge.appendChild(dot);
        badge.appendChild(document.createTextNode(copy.pillLabel));

        card.append(nameSpan, badge);
        // Branches are always in the overview. Keep them here when needed
        // to tell two workstreams with the same title apart.
        if (titleCounts.get(nameSpan.textContent) > 1) {
          const branchEl = document.createElement('span');
          branchEl.className = 'ws-branch';
          branchEl.textContent = ws.branch || ws.name || '';
          card.appendChild(branchEl);
        }

        card.addEventListener('click', () => {
          openTask(ws.id);
        });

        const closeBtn = document.createElement('button');
        closeBtn.type = 'button';
        closeBtn.className = 'close-ws-btn';
        closeBtn.dataset.focusKey = 'archive-' + ws.id;
        closeBtn.title = localize('Archive {name}', { name: ws.name });
        closeBtn.setAttribute('aria-label', closeBtn.title);
        closeBtn.appendChild(els.taskArchiveBtn.querySelector('svg').cloneNode(true));
        closeBtn.addEventListener('click', (e) => {
          e.stopPropagation();
          openArchiveModal(proj, ws, closeBtn);
        });

        row.appendChild(card);
        row.appendChild(closeBtn);
        groupEl.appendChild(row);
      }

      fragment.appendChild(groupEl);
    }
    replaceList(els.drawerContent, fragment, els.drawerCloseBtn);
  }

  function remainingHealthClass(val) {
    if (val === null || val === undefined) return '';
    if (val <= 10) return 'danger';
    if (val <= 20) return 'warning';
    return 'healthy';
  }

  function formatResetTime(isoStr) {
    if (!isoStr) return '';
    try {
      const d = new Date(isoStr);
      if (isNaN(d.getTime())) return isoStr;
      return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) + ' ' + d.toLocaleDateString([], { weekday: 'short' });
    } catch (_) {
      return isoStr;
    }
  }

  async function triggerUsageRefresh() {
    try {
      await apiFetch('/api/usage/refresh', { method: 'POST' });
    } catch (_) {
      // Ignore network errors
    }
  }

  let lastUsageContent;
  function renderModelUsage() {
    if (!els.modelUsageStrip) return;
    const usageList = state.modelUsage || [];
    const content = JSON.stringify(usageList.map(item => [item.provider, item.name, item.fiveHourRemaining,
      item.weeklyRemaining, item.resetsAt5h, item.resetsAtWeekly]));
    if (content === lastUsageContent) return;
    lastUsageContent = content;
    const fragment = document.createDocumentFragment();

    if (!usageList.length) {
      replaceList(els.modelUsageStrip, fragment, els.connectionPill);
      els.modelUsageStrip.hidden = true;
      return;
    }

    els.modelUsageStrip.hidden = false;

    for (const item of usageList) {
      const providerKey = (item.provider || '').toLowerCase();
      const pill = document.createElement('button');
      pill.type = 'button';
      pill.className = 'model-usage-pill';
      pill.setAttribute('data-provider', providerKey);
      pill.dataset.focusKey = providerKey;

      const fiveHourText = (item.fiveHourRemaining !== undefined && item.fiveHourRemaining !== null)
        ? `${item.fiveHourRemaining}%`
        : '--';
      const weeklyText = (item.weeklyRemaining !== undefined && item.weeklyRemaining !== null)
        ? `${item.weeklyRemaining}%`
        : '--';

      const summaryLabel = localize('{model} · {recent} remaining for 5 hours, {weekly} for the week',
        { model: item.name || providerKey, recent: fiveHourText, weekly: weeklyText });
      pill.title = summaryLabel;

      pill.appendChild(createProviderIconSpan(providerKey));
      const name = document.createElement('span');
      name.className = 'sr-only';
      name.textContent = item.name || providerKey;
      pill.appendChild(name);

      const numbersDiv = document.createElement('span');
      numbersDiv.className = 'model-usage-numbers';

      const hSpan = document.createElement('span');
      hSpan.className = `model-usage-val ${remainingHealthClass(item.fiveHourRemaining)}`;
      hSpan.textContent = localize('5h') + ' ' + fiveHourText;

      const wSpan = document.createElement('span');
      wSpan.className = `model-usage-val ${remainingHealthClass(item.weeklyRemaining)}`;
      wSpan.textContent = localize('7d') + ' ' + weeklyText;

      numbersDiv.appendChild(hSpan);
      numbersDiv.appendChild(wSpan);
      pill.appendChild(numbersDiv);

      pill.addEventListener('click', (e) => {
        e.stopPropagation();
        const details = [item.name || providerKey, localize('5h remaining') + ' · ' + fiveHourText, localize('Weekly remaining') + ' · ' + weeklyText];
        if (item.resetsAt5h) details.push(localize('5h resets') + ' · ' + formatResetTime(item.resetsAt5h));
        if (item.resetsAtWeekly) details.push(localize('Weekly resets') + ' · ' + formatResetTime(item.resetsAtWeekly));
        showToast(details.join('\n'));
        triggerUsageRefresh();
      });

      fragment.appendChild(pill);
    }
    replaceList(els.modelUsageStrip, fragment, els.connectionPill);
  }

  // =========================================================================
  // Reliable Idempotent Reply & Action Loop (P0.2)
  // =========================================================================

  function hasPendingDelivery(wsId, type) {
    return state.outboxByWorkstream.get(wsId)?.some(entry =>
      entry.status === 'pending' && (!type || entry.retryPayload?.type === type)) ?? false;
  }

  function recordOutboxEntry(wsId, entry) {
    if (!wsId || !UUID_REGEX.test(wsId)) return;
    let list = state.outboxByWorkstream.get(wsId);
    if (!Array.isArray(list)) {
      list = [];
      state.outboxByWorkstream.set(wsId, list);
    }
    const existingIdx = list.findIndex(item => item.clientMessageId === entry.clientMessageId);
    if (existingIdx >= 0) {
      list[existingIdx] = { ...list[existingIdx], unconfirmed: false, dismissed: false, ...entry };
    } else {
      list.push(entry);
    }
    saveOutbox();
    if (needsActivityDetails(wsId)) {
      const found = findWorkstream(wsId);
      if (found) renderOutboxCard(found.workstream);
      renderComposerState();
    } else if (state.view === 'home') {
      renderHomeInbox();
    }
  }

  function friendlyDeliveryError(status, json, networkErr) {
    if (networkErr) {
      return localize('Connection lost — message was not confirmed. Your draft is safe. Tap Retry when back online.');
    }
    const reason = json && json.reason;
    if (reason === 'session_offline' || status === 409) {
      return localize('Agent session is offline on your Mac. Open this workstream on Mac, then tap Retry.');
    }
    if (reason === 'workstream_not_found' || status === 404) {
      return localize('This workstream was removed on your Mac.');
    }
    if (reason === 'delivery_failed' || status === 502) {
      return localize('Your Mac could not deliver input to the terminal pane. Tap Retry.');
    }
    if (status === 200 && json && json.ok === true && json.delivered === undefined) {
      return localize('Dockyard on your Mac needs a restart to finish updating before mobile confirmations work.');
    }
    return (json && json.error) || localize('Delivery failed (HTTP {status}). Your draft is preserved.', { status });
  }

  function composeReplyPayload() {
    const rawText = els.promptInput.value.trim();
    const attPath = (state.pendingAttachment && state.pendingAttachment.status === 'ready')
      ? state.pendingAttachment.path
      : null;

    if (!rawText && !attPath) return null;

    let combinedText = rawText;
    if (attPath) {
      combinedText = rawText ? `${rawText} ${attPath}` : attPath;
    }

    const displayLabel = attPath
      ? [rawText, localize('[Photo attached]')].filter(Boolean).join(' ')
      : rawText;

    return { text: combinedText, label: displayLabel };
  }

  function recordReplyFailure(wsId, clientMessageId, message, { canRetry = true, unconfirmed = false } = {}) {
    recordOutboxEntry(wsId, { clientMessageId, status: 'failed', error: message, unconfirmed });
    if (state.selectedWorkstreamId !== wsId) return;
    state.failedSendInfo = { workstreamId: wsId, type: 'error', clientMessageId, message, canRetry };
    if (els.tokenModal.hidden) announce(message);
  }

  async function sendPrompt(quickPayload = null, retry = null) {
    const wsId = state.selectedWorkstreamId;
    if (state.view !== 'task' || !wsId || state.isSendingReply) return false;

    const isQuickPrompt = retry ? retry.quickPrompt : Boolean(quickPayload);
    if (!retry && !isQuickPrompt && (state.speechRecognition || (state.pendingAttachment && state.pendingAttachment.status !== 'ready'))) return false;
    const payload = retry ? { text: retry.retryPayload.text, label: retry.label } : quickPayload || composeReplyPayload();
    if (!payload || !payload.text) return false;

    const found = findWorkstream(wsId);
    if (!hasFreshStatus() || found?.workstream.tmuxActive === false) {
      state.failedSendInfo = {
        workstreamId: wsId,
        type: 'error',
        message: hasFreshStatus()
          ? localize('Agent session is offline on your Mac. Your draft is saved — reconnect the session on Mac, then tap Retry.')
          : localize('Reply not sent. Reconnect to your Mac, then tap Retry.'),
        canRetry: true,
        clientMessageId: retry?.clientMessageId,
        retryQuickPayload: isQuickPrompt ? payload : null
      };
      announce(state.failedSendInfo.message);
      renderComposerState();
      return false;
    }

    // Retrying an older message must never send or clear a newer draft.
    const ownsDraft = !isQuickPrompt && (!retry || (composeReplyPayload()?.text === payload.text &&
      (!state.pendingAttachment || state.pendingAttachment.status === 'ready')));
    const submittedDraft = els.promptInput.value;
    const submittedAttachment = state.pendingAttachment;
    const clientMessageId = retry?.clientMessageId || replyIdTracker.getOrCreateId(wsId, payload.text);
    state.failedSendInfo = {
      workstreamId: wsId,
      type: 'info',
      message: isQuickPrompt ? localize('Sending "{label}"…', payload) : localize('Sending reply to your Mac…'),
      canRetry: false
    };
    announce(state.failedSendInfo.message);

    recordOutboxEntry(wsId, {
      clientMessageId,
      label: payload.label,
      status: 'pending',
      createdAt: Date.now(),
      quickPrompt: isQuickPrompt,
      retryPayload: { type: 'input', text: payload.text }
    });

    const request = new AbortController();
    const timeout = setTimeout(() => request.abort(), 15000);
    try {
      const safeId = validateWorkstreamId(wsId);
      const res = await apiFetch(`/api/workstreams/${safeId}/input`, {
        method: 'POST', signal: request.signal,
        headers: {
          'Content-Type': 'application/json',
          'X-Idempotency-Key': clientMessageId
        },
        body: JSON.stringify({
          text: payload.text,
          pressEnter: true,
          clientMessageId
        })
      });

      const json = await res.json().catch(() => ({}));
      if (res.ok && json.delivered) {
        if (replyIdTracker.peek(wsId)?.clientMessageId === clientMessageId) replyIdTracker.clear(wsId);
        // A slow delivery must not erase a newer draft or attachment.
        if (ownsDraft) {
          if (loadDraftForWorkstream(wsId) === submittedDraft) saveDraftForWorkstream(wsId, '');
          if (submittedAttachment && state.attachments.get(wsId) === submittedAttachment) clearAttachment(wsId);
          if (state.selectedWorkstreamId === wsId && els.promptInput.value === submittedDraft) {
            els.promptInput.value = '';
            autoResizeTextarea();
          }
        }
        recordOutboxEntry(wsId, {
          clientMessageId,
          label: payload.label,
          status: 'delivered',
          duplicate: Boolean(json.duplicate),
          deliveredAt: json.deliveredAt || new Date().toISOString(),
          retryPayload: null
        });
        if (state.selectedWorkstreamId !== wsId) return true;
        state.failedSendInfo = {
          workstreamId: wsId,
          type: 'success',
          message: isQuickPrompt
            ? localize('Sent "{label}" to agent session.', payload)
            : (json.duplicate ? localize('Already delivered to session.') : localize('Delivered to agent session.')),
          canRetry: false
        };
        schedulePostActionRefresh(wsId);
        const confirmation = state.failedSendInfo;
        // A preserved draft or attachment occupies the space where the
        // delivery checkmark and placeholder normally appear.
        if (els.promptInput.value.trim() || state.pendingAttachment) {
          showToast(confirmation.message);
        } else {
          announce(confirmation.message);
        }
        setTimeout(() => {
          if (state.failedSendInfo === confirmation) {
            state.failedSendInfo = null;
            renderComposerState();
          }
        }, 2600);
        return true;
      }
      recordReplyFailure(wsId, clientMessageId, friendlyDeliveryError(res.status, json, false), {
        canRetry: res.status !== 404,
        unconfirmed: res.ok
      });
    } catch (err) {
      const message = err?.code === 'unauthorized'
        ? localize('Reply not sent. Reconnect to your Mac, then tap Retry.')
        : friendlyDeliveryError(0, null, err);
      recordReplyFailure(wsId, clientMessageId, message, { unconfirmed: true });
    } finally {
      clearTimeout(timeout);
      if (state.selectedWorkstreamId === wsId) renderComposerState();
    }
    return false;
  }

  async function sendQuickPromptItem(item) {
    if (!item || !item.prompt) return false;
    const cleanText = String(item.prompt).replace(/\r\n/g, '\n').replace(/\s*\n+\s*/g, ' ').trim();
    if (!cleanText) return false;
    return await sendPrompt({
      text: cleanText,
      label: item.title || cleanText
    });
  }

  function draftQuickPrompt(text, label) {
    if (!els.promptInput) return;
    const cleanText = String(text || '').trim();
    if (!cleanText) return;
    const draft = els.promptInput.value;
    els.promptInput.value = draft.trim() ? draft + '\n' + cleanText : cleanText;
    onComposerInputChanged();
    els.promptInput.focus();
    const len = els.promptInput.value.length;
    try {
      els.promptInput.setSelectionRange(len, len);
    } catch (_) {
      // Ignore selection range errors
    }
    if (label) {
      showToast(localize('Loaded "{label}" — edit & send', { label }));
    }
  }

  // =========================================================================
  // Quick Prompts Bar & Slide-Up Manager Sheet
  // =========================================================================

  function quickPromptIconSvg(iconKey) {
    return QUICK_PROMPT_ICONS[iconKey] || QUICK_PROMPT_ICONS.message;
  }

  function syncQuickPromptsFromServer(prompts) {
    if (!Array.isArray(prompts)) return;
    if (JSON.stringify(state.quickPrompts) === JSON.stringify(prompts)) return;
    state.quickPrompts = prompts;
    safeStorageSet(localStorage, QUICK_PROMPTS_STORAGE_KEY, JSON.stringify(prompts));
    renderQuickPromptsStrip();
    if (state.isPromptsSheetOpen && !state.isEditingPrompt) {
      renderPromptsSheetList();
    }
  }

  function renderQuickPromptsStrip() {
    if (!els.quickPromptsStrip) return;
    els.quickPromptsStrip.replaceChildren();

    const prompts = state.quickPrompts || [];
    for (const item of prompts) {
      const chip = document.createElement('button');
      chip.type = 'button';
      chip.className = 'prompt-chip';
      chip.title = item.prompt + '\n' + localize('Hold to draft in input');

      const iconEl = document.createElement('span');
      iconEl.className = 'prompt-chip-icon';
      iconEl.setAttribute('aria-hidden', 'true');
      iconEl.innerHTML = quickPromptIconSvg(item.icon);
      chip.appendChild(iconEl);

      const labelEl = document.createElement('span');
      labelEl.textContent = item.title;
      chip.appendChild(labelEl);

      let holdTimer = null;
      let suppressClick = false;
      let startX = 0;
      let startY = 0;
      let lastSentAt = 0;

      const cancelHold = () => {
        if (holdTimer) {
          clearTimeout(holdTimer);
          holdTimer = null;
        }
      };

      chip.addEventListener('pointerdown', (e) => {
        if (e.button && e.button !== 0) return;
        suppressClick = false;
        startX = e.clientX;
        startY = e.clientY;
        cancelHold();
        holdTimer = setTimeout(() => {
          holdTimer = null;
          suppressClick = true;
          draftQuickPrompt(item.prompt, item.title);
        }, 450);
      });

      chip.addEventListener('pointermove', (e) => {
        if (!holdTimer) return;
        if (Math.hypot(e.clientX - startX, e.clientY - startY) > 10) {
          suppressClick = true;
          cancelHold();
        }
      });

      chip.addEventListener('pointerup', cancelHold);
      chip.addEventListener('pointercancel', cancelHold);
      chip.addEventListener('contextmenu', (e) => e.preventDefault());

      chip.addEventListener('click', async () => {
        cancelHold();
        if (suppressClick) {
          suppressClick = false;
          return;
        }
        const now = Date.now();
        if (now - lastSentAt < 600) return;
        lastSentAt = now;
        const wsId = state.selectedWorkstreamId;
        const ok = await sendQuickPromptItem(item);
        if (ok && state.selectedWorkstreamId === wsId) {
          chip.classList.add('sent');
          setTimeout(() => chip.classList.remove('sent'), 750);
        }
      });

      els.quickPromptsStrip.appendChild(chip);
    }

    const addChip = document.createElement('button');
    addChip.type = 'button';
    addChip.className = 'prompt-chip add-chip';
    addChip.title = localize('Add quick prompt');
    addChip.textContent = localize('+ New');
    addChip.addEventListener('click', () => openPromptsSheet(true));
    els.quickPromptsStrip.appendChild(addChip);
  }

  function openPromptsSheet(startInCreateMode = false) {
    state.isPromptsSheetOpen = true;
    els.promptsSheetBtn.setAttribute('aria-expanded', 'true');
    if (els.promptsOverlay) {
      els.promptsOverlay.classList.add('open');
      els.promptsOverlay.setAttribute('aria-hidden', 'false');
    }
    if (els.promptsSheet) {
      els.promptsSheet.classList.add('open');
      els.promptsSheet.setAttribute('aria-hidden', 'false');
      updateLayerAccess();
    }
    if (startInCreateMode) {
      openPromptEditor(null);
    } else {
      showPromptsListView();
      els.promptsCloseBtn.focus();
    }
  }

  function closePromptsSheet() {
    state.isPromptsSheetOpen = false;
    els.promptsSheetBtn.setAttribute('aria-expanded', 'false');
    state.isEditingPrompt = false;
    state.editingPromptId = null;
    if (els.promptsOverlay) {
      els.promptsOverlay.classList.remove('open');
      els.promptsOverlay.setAttribute('aria-hidden', 'true');
    }
    if (els.promptsSheet) {
      els.promptsSheet.classList.remove('open');
      els.promptsSheet.setAttribute('aria-hidden', 'true');
      updateLayerAccess();
      els.promptsSheetBtn.focus({preventScroll: true});
    }
  }

  function setPromptEditorVisible(editing) {
    state.isEditingPrompt = editing;
    els.promptsListView.hidden = editing;
    els.promptsAddBtn.hidden = editing;
    els.promptsCountBadge.hidden = editing;
    els.promptsEditorView.hidden = !editing;
    els.promptSaveBtn.hidden = !editing;
    els.promptEditorBackBtn.hidden = !editing;
    els.promptsSheetTitle.textContent = editing
      ? (state.editingPromptId ? localize('Edit Prompt') : localize('New Prompt'))
      : localize('Quick Prompts');
  }

  function showPromptsListView() {
    state.editingPromptId = null;
    setPromptEditorVisible(false);
    renderPromptsSheetList();
    if (state.isPromptsSheetOpen) els.promptsAddBtn.focus({preventScroll: true});
  }

  function renderPromptsSheetList() {
    if (!els.promptsList) return;
    els.promptsList.replaceChildren();

    const prompts = state.quickPrompts || [];
    if (els.promptsCountBadge) {
      els.promptsCountBadge.textContent = String(prompts.length);
    }

    if (prompts.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'prompts-empty-state';
      empty.textContent = localize('No quick prompts yet. Tap "+ New" to create one or reset defaults.');
      els.promptsList.appendChild(empty);
      return;
    }

    for (const item of prompts) {
      const card = document.createElement('div');
      card.className = 'prompt-card';

      const mainBtn = document.createElement('button');
      mainBtn.type = 'button';
      mainBtn.className = 'prompt-card-main';
      const sendLabel = document.createElement('span');
      sendLabel.className = 'sr-only';
      sendLabel.textContent = localize('Send immediately');
      mainBtn.appendChild(sendLabel);

      const iconWrap = document.createElement('span');
      iconWrap.className = 'prompt-card-icon';
      iconWrap.setAttribute('aria-hidden', 'true');
      iconWrap.innerHTML = quickPromptIconSvg(item.icon);
      mainBtn.appendChild(iconWrap);

      const copy = document.createElement('div');
      copy.className = 'prompt-card-copy';

      const titleEl = document.createElement('div');
      titleEl.className = 'prompt-card-title';
      titleEl.textContent = item.title;
      copy.appendChild(titleEl);

      const textEl = document.createElement('div');
      textEl.className = 'prompt-card-text';
      textEl.textContent = item.prompt;
      copy.appendChild(textEl);

      mainBtn.appendChild(copy);
      mainBtn.addEventListener('click', async () => {
        closePromptsSheet();
        await sendQuickPromptItem(item);
      });

      const actions = document.createElement('div');
      actions.className = 'prompt-card-actions';

      const draftBtn = document.createElement('button');
      draftBtn.type = 'button';
      draftBtn.className = 'prompt-card-action';
      draftBtn.title = localize('Draft in input');
      draftBtn.setAttribute('aria-label', localize('Draft {title} in input', item));
      draftBtn.innerHTML = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20h9"></path><path d="M16.5 3.5a2.121 2.121 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z"></path></svg>';
      draftBtn.addEventListener('click', (e) => {
        e.stopPropagation();
        closePromptsSheet();
        draftQuickPrompt(item.prompt, item.title);
      });

      const editBtn = document.createElement('button');
      editBtn.type = 'button';
      editBtn.className = 'prompt-card-action';
      editBtn.title = localize('Edit preset');
      editBtn.setAttribute('aria-label', localize('Edit {title}', item));
      editBtn.innerHTML = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"></circle><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"></path></svg>';
      editBtn.addEventListener('click', (e) => {
        e.stopPropagation();
        openPromptEditor(item);
      });

      actions.appendChild(draftBtn);
      actions.appendChild(editBtn);

      card.appendChild(mainBtn);
      card.appendChild(actions);
      els.promptsList.appendChild(card);
    }
  }

  function renderIconPicker() {
    if (!els.promptIconPicker) return;
    els.promptIconPicker.replaceChildren();
    for (const key of QUICK_PROMPT_ICON_KEYS) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `icon-pick-btn${state.editingPromptIcon === key ? ' selected' : ''}`;
      btn.setAttribute('aria-label', localize('Icon {name}', { name: key }));
      btn.setAttribute('aria-pressed', String(state.editingPromptIcon === key));
      btn.innerHTML = quickPromptIconSvg(key);
      btn.addEventListener('click', () => {
        state.editingPromptIcon = key;
        for (const choice of els.promptIconPicker.children) {
          choice.classList.toggle('selected', choice === btn);
          choice.setAttribute('aria-pressed', String(choice === btn));
        }
      });
      els.promptIconPicker.appendChild(btn);
    }
  }

  function updateReorderButtonsState() {
    if (!els.promptReorderControls || !state.editingPromptId) return;
    const idx = (state.quickPrompts || []).findIndex(p => p.id === state.editingPromptId);
    if (idx === -1) {
      els.promptReorderControls.hidden = true;
      return;
    }
    els.promptReorderControls.hidden = false;
    if (els.promptMoveUpBtn) els.promptMoveUpBtn.disabled = idx <= 0 || state.isSavingPrompts;
    if (els.promptMoveDownBtn) els.promptMoveDownBtn.disabled = idx >= state.quickPrompts.length - 1 || state.isSavingPrompts;
  }

  function openPromptEditor(promptItem) {
    state.editingPromptId = promptItem ? promptItem.id : null;
    state.editingPromptIcon = promptItem ? (promptItem.icon || 'message') : 'zap';
    setPromptEditorVisible(true);
    els.promptsEditorView.scrollTop = 0;
    els.promptEditTitle.value = promptItem?.title || '';
    els.promptEditText.value = promptItem?.prompt || '';
    els.promptDeleteBtn.hidden = !promptItem;
    els.promptReorderControls.hidden = !promptItem;
    updateReorderButtonsState();
    renderIconPicker();

    els.promptEditTitle.focus({preventScroll: true});
  }

  async function persistQuickPrompts(updatedPrompts) {
    state.isSavingPrompts = true;
    if (els.promptSaveBtn) {
      els.promptSaveBtn.disabled = true;
      els.promptSaveBtn.textContent = localize('Saving…');
    }
    try {
      const res = await apiFetch('/api/quick-prompts', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ prompts: updatedPrompts })
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (Array.isArray(data.prompts)) {
        syncQuickPromptsFromServer(data.prompts);
      }
      return true;
    } catch (err) {
      console.error('Failed to save quick prompts:', err);
      showToast(localize('Failed to save quick prompts'));
      return false;
    } finally {
      state.isSavingPrompts = false;
      if (els.promptSaveBtn) {
        els.promptSaveBtn.disabled = false;
        els.promptSaveBtn.textContent = localize('Save');
      }
      updateReorderButtonsState();
    }
  }

  async function handlePromptFormSubmit(e) {
    if (e) e.preventDefault();
    if (state.isSavingPrompts) return;

    const title = (els.promptEditTitle ? els.promptEditTitle.value : '').trim();
    const prompt = (els.promptEditText ? els.promptEditText.value : '').trim();
    if (!title || !prompt) {
      showToast(localize('Enter both a label and prompt text'));
      return;
    }

    const wasEditing = Boolean(state.editingPromptId);
    const updated = (state.quickPrompts || []).map(item => ({ ...item }));
    if (state.editingPromptId) {
      const idx = updated.findIndex(item => item.id === state.editingPromptId);
      if (idx !== -1) {
        updated[idx] = { id: state.editingPromptId, title, prompt, icon: state.editingPromptIcon };
      }
    } else {
      updated.push({ title, prompt, icon: state.editingPromptIcon });
    }

    const ok = await persistQuickPrompts(updated);
    if (ok) {
      showPromptsListView();
      showToast(wasEditing ? localize('Prompt updated') : localize('Prompt added'));
    }
  }

  async function handleDeletePrompt() {
    if (!state.editingPromptId || state.isSavingPrompts) return;
    const updated = (state.quickPrompts || []).filter(item => item.id !== state.editingPromptId);
    const ok = await persistQuickPrompts(updated);
    if (ok) {
      showPromptsListView();
      showToast(localize('Prompt removed'));
    }
  }

  async function handleMovePrompt(delta) {
    if (!state.editingPromptId || state.isSavingPrompts) return;
    const updated = (state.quickPrompts || []).map(item => ({ ...item }));
    const idx = updated.findIndex(item => item.id === state.editingPromptId);
    const nextIdx = idx + delta;
    if (idx === -1 || nextIdx < 0 || nextIdx >= updated.length) return;
    const [moved] = updated.splice(idx, 1);
    updated.splice(nextIdx, 0, moved);
    const ok = await persistQuickPrompts(updated);
    if (ok) {
      updateReorderButtonsState();
    }
  }

  async function handleResetQuickPrompts() {
    if (state.isSavingPrompts) return;
    state.isSavingPrompts = true;
    try {
      const res = await apiFetch('/api/quick-prompts/reset', { method: 'POST' });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (Array.isArray(data.prompts)) {
        syncQuickPromptsFromServer(data.prompts);
        renderPromptsSheetList();
        showToast(localize('Default prompts restored'));
      }
    } catch (err) {
      console.error('Failed to reset quick prompts:', err);
      showToast(localize('Failed to reset prompts'));
    } finally {
      state.isSavingPrompts = false;
    }
  }

  function actionTurn(ws) {
    return ws?.agentState === 'waiting' ? ws.inbox?.turn || attentionSignature(ws)
      : ws?.agentStateUpdatedAt;
  }

  function canRetryDelivery(entry, ws) {
    const payload = entry.retryPayload;
    if (payload?.type === 'input') return typeof payload.text === 'string';
    // A previous permission decision cannot be applied to a different prompt.
    return payload?.type === 'action' && payload.turn && payload.turn === actionTurn(ws) &&
      (payload.action === 'interrupt' || canShowApprovalControls(ws, state.activityByWorkstream.get(ws.id)));
  }

  async function retryOutboxEntry(wsId, clientMessageId) {
    if (state.view !== 'task' || state.selectedWorkstreamId !== wsId) return;
    if (!hasFreshStatus()) {
      showToast(localize('Reply not sent. Reconnect to your Mac, then tap Retry.'));
      return;
    }
    const entries = state.outboxByWorkstream.get(wsId) || [];
    const entry = entries.find(item => item.clientMessageId === clientMessageId);
    const ws = findWorkstream(wsId)?.workstream;
    if (entry?.status !== 'failed' || !ws || !canRetryDelivery(entry, ws)) return;

    if (entry.retryPayload.type === 'action') {
      await sendAction(entry.retryPayload.action, clientMessageId);
      return;
    }

    if (entry.retryPayload.type === 'input') await sendPrompt(null, entry);
  }

  async function sendAction(action, explicitMessageId = null) {
    const wsId = state.selectedWorkstreamId;
    if (state.view !== 'task' || !wsId || state.isSendingAction || !hasFreshStatus()) return;

    const safeAction = validateAction(action);
    const found = findWorkstream(wsId);
    const turnSig = actionTurn(found?.workstream);
    const clientMessageId = explicitMessageId || actionIdTracker.getOrCreateId(wsId, `${safeAction}:${turnSig}`);

    const actionLabels = {
      approve: localize('Approved (y)'),
      deny: localize('Denied (n)'),
      interrupt: localize('Sent interrupt (Ctrl+C)')
    };

    recordOutboxEntry(wsId, {
      clientMessageId,
      label: actionLabels[safeAction],
      status: 'pending',
      createdAt: Date.now(),
      retryPayload: { type: 'action', action: safeAction, turn: turnSig }
    });
    renderTaskOverview();

    const request = new AbortController();
    const timeout = setTimeout(() => request.abort(), 15000);
    try {
      const safeId = validateWorkstreamId(wsId);
      const res = await apiFetch(`/api/workstreams/${safeId}/${safeAction}`, {
        method: 'POST', signal: request.signal,
        headers: {
          'Content-Type': 'application/json',
          'X-Idempotency-Key': clientMessageId
        },
        body: JSON.stringify({ clientMessageId })
      });
      const json = await res.json().catch(() => ({}));

      if (res.ok && json.delivered) {
        actionIdTracker.clear(wsId);
        recordOutboxEntry(wsId, {
          clientMessageId,
          label: actionLabels[safeAction],
          status: 'delivered',
          duplicate: Boolean(json.duplicate),
          deliveredAt: json.deliveredAt || new Date().toISOString(),
          retryPayload: null
        });
        if (state.selectedWorkstreamId !== wsId) return;
        state.interruptArmedUntil = 0;
        showToast(actionLabels[safeAction] + (json.duplicate ? localize(' (already delivered)') : ''));
        schedulePostActionRefresh(wsId);
      } else {
        const errMsg = friendlyDeliveryError(res.status, json, false);
        recordOutboxEntry(wsId, {
          clientMessageId,
          label: actionLabels[safeAction],
          status: 'failed',
          error: errMsg
        });
        if (state.selectedWorkstreamId === wsId) showToast(errMsg);
      }
    } catch (err) {
      recordOutboxEntry(wsId, { clientMessageId, status: 'failed', unconfirmed: true, retryPayload: null });
      if (state.selectedWorkstreamId === wsId && err?.code !== 'unauthorized') {
        showToast(localize('Delivery unconfirmed. Check the terminal before retrying.'));
      }
    } finally {
      clearTimeout(timeout);
      if (state.selectedWorkstreamId === wsId) renderTaskOverview();
    }
  }

  let keyQueue = Promise.resolve();
  let keyGeneration = 0;

  function cancelQueuedKeys() {
    ++keyGeneration;
    keyQueue = Promise.resolve();
    state.interruptArmedUntil = 0;
  }

  async function sendRawKey(workstreamId, input, generation) {
    if (generation !== keyGeneration) return;
    if (state.view !== 'task' || state.taskTab !== 'terminal' || !hasFreshStatus() ||
        state.selectedWorkstreamId !== workstreamId || findWorkstream(workstreamId)?.workstream.tmuxActive === false) return;
    try {
      const wsId = validateWorkstreamId(workstreamId);
      const res = await apiFetch(`/api/workstreams/${wsId}/input`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(input)
      });
      const json = await res.json().catch(() => ({}));
      if (generation !== keyGeneration) return;
      if (!res.ok || !json.delivered) {
        // Never send a queued Enter if a preceding arrow failed.
        cancelQueuedKeys();
        showToast(friendlyDeliveryError(res.status, json, false));
      } else {
        scheduleFastTerminalUpdates();
      }
    } catch (err) {
      if (generation !== keyGeneration) return;
      cancelQueuedKeys();
      if (!err || err.code !== 'unauthorized') {
        showToast(localize('Could not send key — check connection.'));
      }
    }
  }

  function schedulePostActionRefresh(wsId) {
    fetchStatusSilently();
    fetchWorkstreamActivity(wsId);
    setTimeout(() => {
      fetchStatusSilently();
      fetchWorkstreamActivity(wsId);
    }, 350);
    setTimeout(() => {
      fetchStatusSilently();
      fetchWorkstreamActivity(wsId);
    }, 1000);
    if (state.taskTab === 'terminal') {
      scheduleFastTerminalUpdates();
    }
  }

  // =========================================================================
  // Photo / Image Upload Attachment Chip (P0.2)
  // =========================================================================

  function clearAttachment(wsId = state.selectedWorkstreamId) {
    const attachment = state.attachments.get(wsId);
    if (attachment?.previewUrl) URL.revokeObjectURL(attachment.previewUrl);
    state.attachments.delete(wsId);
    if (wsId !== state.selectedWorkstreamId) return;
    if (els.imageInput) els.imageInput.value = '';
    renderComposerState();
  }

  async function downscaleImageIfNeeded(file) {
    if (!file || !file.type || !file.type.startsWith('image/')) {
      return { blob: file, type: file?.type || 'image/png' };
    }

    return new Promise((resolve) => {
      const img = new Image();
      const objectUrl = URL.createObjectURL(file);

      img.onload = () => {
        URL.revokeObjectURL(objectUrl);
        const MAX_DIM = 2048;
        let { width, height } = img;

        // Safari may supply an HEIC photo even when it already fits.
        const supported = /^image\/(png|jpe?g|gif|webp)$/i.test(file.type);
        if (supported && width <= MAX_DIM && height <= MAX_DIM) {
          resolve({ blob: file, type: file.type || 'image/png' });
          return;
        }

        const scale = Math.min(1, MAX_DIM / Math.max(width, height));
        width = Math.max(1, Math.round(width * scale));
        height = Math.max(1, Math.round(height * scale));

        const canvas = document.createElement('canvas');
        canvas.width = width;
        canvas.height = height;
        const ctx = canvas.getContext('2d');
        if (!ctx) {
          resolve({ blob: file, type: file.type || 'image/png' });
          return;
        }
        ctx.drawImage(img, 0, 0, width, height);

        const mime = /^image\/(heif|heic|jpe?g)$/i.test(file.type) ? 'image/jpeg'
          : file.type === 'image/webp' ? 'image/webp' : 'image/png';
        canvas.toBlob((blob) => {
          resolve(blob ? { blob, type: blob.type || mime } : { blob: file, type: file.type || 'image/png' });
        }, mime, 0.85);
      };

      img.onerror = () => {
        URL.revokeObjectURL(objectUrl);
        resolve({ blob: file, type: file.type || 'image/png' });
      };

      img.src = objectUrl;
    });
  }

  async function uploadImageFile(file) {
    if (!state.selectedWorkstreamId || !file || !file.type || !file.type.startsWith('image/')) {
      return;
    }

    if (state.pendingAttachment && state.pendingAttachment.previewUrl) {
      URL.revokeObjectURL(state.pendingAttachment.previewUrl);
    }

    const wsId = validateWorkstreamId(state.selectedWorkstreamId);
    const previewUrl = URL.createObjectURL(file);
    const attachment = {
      file,
      name: file.name || 'Screenshot.png',
      previewUrl,
      status: 'uploading',
      path: null,
      error: null
    };
    state.attachments.set(wsId, attachment);
    renderComposerState();

    try {
      const { blob, type } = await downscaleImageIfNeeded(file);
      if (state.attachments.get(wsId) !== attachment) return;

      const res = await apiFetch(`/api/workstreams/${wsId}/image`, {
        method: 'POST',
        headers: { 'Content-Type': type },
        body: blob
      });

      const json = await res.json().catch(() => ({}));
      if (state.attachments.get(wsId) !== attachment) return;
      if (!res.ok || !json.ok || !json.path) {
        if (res.status === 400) throw new Error(localize('Unsupported image. Try a JPEG or PNG.'));
        throw new Error(json.error || localize('Upload failed (HTTP {status})', { status: res.status }));
      }

      attachment.status = 'ready';
      attachment.path = json.path;
      if (state.pendingAttachment === attachment) announce(localize('Photo attached and ready to send'));
    } catch (err) {
      attachment.status = 'error';
      attachment.error = (err && err.message) || localize('Upload failed — tap Retry');
    } finally {
      if (state.pendingAttachment === attachment) {
        if (els.imageInput) els.imageInput.value = '';
        renderComposerState();
      }
    }
  }

  function handlePaste(e) {
    if (state.view !== 'task' || state.taskTab === 'browser' || e.defaultPrevented) return;
    const items = (e.clipboardData || e.originalEvent?.clipboardData)?.items;
    if (!items) return;

    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (item.type && item.type.startsWith('image/')) {
        const file = item.getAsFile();
        if (file) {
          e.preventDefault();
          uploadImageFile(file);
          return;
        }
      }
    }
  }

  // =========================================================================
  // Server Fetching: Status, Activity Excerpts, Terminal Mirror
  // =========================================================================

  function applySnapshot(data, fromSocket = false) {
    // Both transports can deliver status. A delayed frame must not roll
    // back a newer receipt or remove a task just opened by a deep link.
    const generated = parseTimestampMs(data.generatedAt);
    if (generated && hasFreshStatus() && generated < parseTimestampMs(state.serverGeneratedAt)) return;
    if (fromSocket) {
      lastSocketSnapshotAt = Date.now();
      cancelStatusRequest();
    }
    if (!state.hasSnapshot && authToken) safeStorageSet(localStorage, 'dockyard_token', authToken);
    state.projects = data.projects;
    state.macWorkstreamId = Continuity.workstreamId(data.activeWorkstreamId);
    for (const id of state.attachments.keys()) {
      if (!findWorkstream(id)) clearAttachment(id);
    }
    if (data.host) state.host = data.host;
    if (Array.isArray(data.modelUsage)) state.modelUsage = data.modelUsage;
    if (Array.isArray(data.quickPrompts)) syncQuickPromptsFromServer(data.quickPrompts);
    if (data.push && typeof data.push === 'object') {
      const changed = !state.connected || data.push.vapidPublicKey !== state.pushVapidPublicKey
        || data.push.subscriptionCount !== state.pushSubscriptionCount
        || data.push.enabled !== state.pushEnabledOnServer;
      // Avoid interrupting VoiceOver and keyboard focus on every heartbeat.
      if (changed) {
        applyPushConfig(data.push);
        renderPushHeaderIndicator();
        refreshLocalPushSubscription();
      }
    }
    if (data.generatedAt) state.serverGeneratedAt = data.generatedAt;
    state.lastConfirmedAt = Date.now();
    continuity.rememberConfirmation(state.lastConfirmedAt, !state.hasSnapshot);
    state.hasSnapshot = true;
    state.connected = true;
    state.wsState = hasLiveSnapshots(lastSocketSnapshotAt) ? 'live' : 'connected';
    if (restoreDestination()) return;

    // If viewing a task that was removed, return gracefully to Inbox
    if (state.view === 'task' && state.selectedWorkstreamId && !findWorkstream(state.selectedWorkstreamId)) {
      showToast(localize('That workstream was closed on your Mac.'));
      navigateToHome(true);
      return;
    }

    renderAll();
  }

  let networkOffline = false;
  let statusRequest = null;

  function cancelStatusRequest() {
    statusRequest?.abort();
    statusRequest = null;
  }

  // Reads from a previous connection must not overwrite the next snapshot
  // or keep the same workstream from refreshing after a quick reconnect.
  const inFlightActivity = new Map();
  function cancelContentRequests() {
    cancelTerminalRequest();
    for (const request of inFlightActivity.values()) request.abort();
    inFlightActivity.clear();
  }

  function showOffline(reason = 'offline') {
    state.connected = false;
    state.wsState = reason;
    cancelContentRequests();
    renderConnectionUI();
    if (state.view === 'task') renderTaskOverview();
    if (!els.sidebarDrawer.inert) renderSidebar();
  }

  // Boot, resume and polling share one bounded request. A newer socket
  // snapshot, offline event or re-pair can invalidate it before it completes.
  async function fetchStatusSilently() {
    if (statusRequest || networkOffline || document.visibilityState !== 'visible') return;
    if (!els.tokenModal.hidden || state.wsState === 'unauthorized') return;
    const request = statusRequest = new AbortController();
    const timeout = setTimeout(() => request.abort(), 8000);
    let data;
    try {
      const res = await apiFetch('/api/status', { cache: 'no-store', signal: request.signal });
      if (!res.ok) throw new Error('Status unavailable');
      data = await res.json();
      if (request !== statusRequest || request.signal.aborted) return;
      if (!Continuity.validSnapshot(data)) throw new Error('Invalid status');
    } catch (err) {
      if (request === statusRequest && err?.code !== 'unauthorized' && !hasLiveSnapshots(lastSocketSnapshotAt)) {
        showOffline();
      }
      return;
    } finally {
      clearTimeout(timeout);
      if (statusRequest === request) statusRequest = null;
    }
    acceptStatus(data);
  }

  function acceptStatus(data) {
    const recovering = !state.connected;
    applySnapshot(data);
    setupWebSocket();
    if (recovering) {
      if (state.view === 'home') fetchWaitingPreviews();
      else if (state.taskTab === 'terminal') fetchCurrentTerminal();
      else fetchWorkstreamActivity(state.selectedWorkstreamId);
    }
  }

  function reconnect() {
    if (state.wsState === 'unauthorized') {
      openTokenModal(els.btnReconnect);
      return;
    }
    networkOffline = false;
    if (!hasLiveSnapshots(lastSocketSnapshotAt)) disconnectSocket();
    if (!state.connected) {
      state.wsState = 'connecting';
      renderConnectionUI();
    }
    fetchStatusSilently();
  }

  function needsActivityDetails(wsId) {
    return state.view === 'task' && state.selectedWorkstreamId === wsId &&
      state.taskTab === 'overview' && els.sessionDetails.open;
  }

  // Several waiting tasks can receive previews in a single frame.
  let previewFrame = null;
  function scheduleInboxPreview() {
    if (previewFrame !== null) return;
    previewFrame = requestAnimationFrame(() => {
      previewFrame = null;
      if (state.view === 'home') renderHomeInbox();
    });
  }

  async function fetchWorkstreamActivity(wsId) {
    if (!state.connected || !wsId || inFlightActivity.has(wsId) || document.visibilityState !== 'visible') return;
    const request = new AbortController();
    const timeout = setTimeout(() => request.abort(), 10000);
    inFlightActivity.set(wsId, request);
    const includeDetails = needsActivityDetails(wsId);
    try {
      const safeId = validateWorkstreamId(wsId);
      const res = await apiFetch(`/api/workstreams/${safeId}/activity?lines=14&details=${includeDetails ? 1 : 0}`, {
        signal: request.signal
      });
      if (res.ok) {
        const data = await res.json();
        if (request.signal.aborted) return;
        state.activityByWorkstream.set(safeId, Object.assign({}, data, { fetchedAt: Date.now() }));
        if (state.view === 'home') {
          scheduleInboxPreview();
        } else if (state.view === 'task' && state.selectedWorkstreamId === wsId) {
          renderTaskOverview();
        }
      }
    } catch (_) {
      // Ignore transient activity poll failures
    } finally {
      clearTimeout(timeout);
      if (inFlightActivity.get(wsId) === request) {
        inFlightActivity.delete(wsId);
        // A user may expand details while a compact request is still in flight.
        if (!includeDetails && needsActivityDetails(wsId)) fetchWorkstreamActivity(wsId);
      }
    }
  }

  function fetchWaitingPreviews() {
    if (!state.connected) return;
    const now = Date.now();
    for (const proj of state.projects) {
      for (const ws of (proj.workstreams || [])) {
        if (ws.agentState === 'waiting' && ws.tmuxActive !== false) {
          const cached = state.activityByWorkstream.get(ws.id);
          if (!cached || now - cached.fetchedAt > 3500) {
            fetchWorkstreamActivity(ws.id);
          }
        }
      }
    }
  }

  // Only the visible workstream may update the mirror. Hold the most recent
  // snapshot while someone is reading scrollback or copying a selection.
  let terminalRequest = null;
  let terminalRefreshTimers = [];
  let latestTerminalText = null;
  let displayedTerminalText = null;
  let displayedWrapMode = null;

  function cancelTerminalRequest() {
    terminalRequest?.abort();
    terminalRequest = null;
    terminalRefreshTimers.forEach(clearTimeout);
    terminalRefreshTimers = [];
  }

  function resetTerminal() {
    cancelTerminalRequest();
    latestTerminalText = displayedTerminalText = null;
    displayedWrapMode = null;
    state.autoScroll = true;
    els.scrollBottomBtn.hidden = true;
    els.terminalMirror.textContent = localize('Loading terminal…');
    els.terminalMirror.scrollLeft = 0;
  }

  async function fetchCurrentTerminal() {
    if (!state.connected || !state.selectedWorkstreamId || terminalRequest) return;
    if (state.view !== 'task' || state.taskTab !== 'terminal') return;
    if (document.visibilityState !== 'visible') return;
    const wsId = validateWorkstreamId(state.selectedWorkstreamId);
    const request = new AbortController();
    terminalRequest = request;
    const timeout = setTimeout(() => request.abort(), 10000);
    try {
      const query = state.wrapMode ? '?lines=150&join=1' : '?lines=150';
      const res = await apiFetch('/api/workstreams/' + wsId + '/terminal' + query, { signal: request.signal });
      if (!res.ok) throw new Error('HTTP ' + res.status);
      const text = await res.text();
      if (request.signal.aborted || state.selectedWorkstreamId !== wsId) return;
      renderTerminal(text);
    } catch (err) {
      if (request === terminalRequest && latestTerminalText === null && err.code !== 'unauthorized') {
        setText(els.terminalMirror, localize('Reconnecting to terminal…'));
      }
    } finally {
      clearTimeout(timeout);
      if (terminalRequest === request) terminalRequest = null;
    }
  }

  function scheduleFastTerminalUpdates() {
    fetchCurrentTerminal();
    terminalRefreshTimers.forEach(clearTimeout);
    terminalRefreshTimers = [160, 450, 950].map(ms => setTimeout(fetchCurrentTerminal, ms));
  }

  function hasTerminalSelection(container = els.terminalMirror) {
    const selection = window.getSelection();
    return selection && !selection.isCollapsed && container.contains(selection.anchorNode);
  }

  function terminalProgress() {
    const mirror = els.terminalMirror;
    return mirror.scrollTop / Math.max(1, mirror.scrollHeight - mirror.clientHeight);
  }

  function renderTerminal(text) {
    const modeChanged = displayedWrapMode !== state.wrapMode;
    // Clear affects this view only. Resume automatically with new output.
    if (displayedTerminalText === null && latestTerminalText !== null && latestTerminalText !== text) {
      state.autoScroll = true;
      els.scrollBottomBtn.hidden = true;
    }
    latestTerminalText = text;
    if (hasTerminalSelection() || (!modeChanged && (!state.autoScroll || displayedTerminalText === text))) return;
    const progress = state.autoScroll ? 1 : terminalProgress();
    displayedTerminalText = text;
    displayedWrapMode = state.wrapMode;
    els.terminalMirror.innerHTML = ansiToHtml(text, state.wrapMode);
    restoreTerminalScroll(progress);
  }

  let followedHeight = 0;
  function scrollToBottom() {
    const mirror = els.terminalMirror;
    followedHeight = mirror.clientHeight;
    const last = mirror.lastElementChild;
    if (!followedHeight || !last) return;

    // Fit whole rows between the header and keyboard. Only adjust the space
    // after the last line, so scrolling back to read never moves earlier text.
    const css = getComputedStyle(mirror);
    const top = last.offsetTop + last.offsetHeight + parseFloat(css.paddingBottom) - followedHeight;
    let first = last;
    while (first && first.offsetTop > top) first = first.previousElementSibling;
    let space = 0;
    if (first?.firstChild && first.offsetTop + first.offsetHeight > top) {
      const rows = Math.max(1, Math.round(first.offsetHeight / parseFloat(css.lineHeight)));
      const lineHeight = first.offsetHeight / rows;
      const cut = (top - first.offsetTop) % lineHeight;
      if (cut > 0) space = lineHeight - cut;
    }
    last.style.marginBottom = space + 'px';
    mirror.scrollTop = mirror.scrollHeight;
  }

  function restoreTerminalScroll(progress) {
    if (state.autoScroll) scrollToBottom();
    else {
      const mirror = els.terminalMirror;
      mirror.scrollTop = progress * (mirror.scrollHeight - mirror.clientHeight);
    }
  }

  function followTerminal() {
    state.autoScroll = true;
    els.scrollBottomBtn.hidden = true;
    if (latestTerminalText !== null) renderTerminal(latestTerminalText);
    scrollToBottom();
  }

  function setTerminalSettingsOpen(open) {
    els.terminalSettings.hidden = !open;
    els.terminalSettingsBtn.setAttribute('aria-expanded', String(open));
  }

  function updateTerminalViewMode() {
    const mirror = els.terminalMirror;
    const progress = terminalProgress();
    mirror.classList.toggle('wrap-mode', state.wrapMode);
    mirror.classList.toggle('raw-mode', !state.wrapMode);
    mirror.style.fontSize = state.fontSize + 'px';
    els.taskActivityBody.style.fontSize = state.fontSize + 'px';
    els.btnToggleWrap.setAttribute('aria-pressed', String(state.wrapMode));
    els.terminalFontSize.value = state.fontSize + ' px';
    els.btnFontSmaller.disabled = state.fontSize <= 12;
    els.btnFontLarger.disabled = state.fontSize >= 20;
    if (state.wrapMode) mirror.scrollLeft = 0;
    restoreTerminalScroll(progress);
  }

  function toggleWrapMode() {
    state.wrapMode = !state.wrapMode;
    safeStorageSet(localStorage, 'dockyard_term_wrap', String(state.wrapMode));
    cancelTerminalRequest();
    updateTerminalViewMode();
    fetchCurrentTerminal();
  }

  function changeTerminalSize(delta) {
    state.fontSize = Math.max(12, Math.min(20, state.fontSize + delta));
    safeStorageSet(localStorage, 'dockyard_term_fontsize', String(state.fontSize));
    updateTerminalViewMode();
  }

  // =========================================================================
  // Accessible drawer, sheets and dialogs
  // =========================================================================

  let activeLayer = null;
  const modalTriggers = new WeakMap();

  // Inert also prevents VoiceOver and keyboard users from activating a
  // background action while the drawer, a sheet or a nested dialog is open.
  function updateLayerAccess() {
    const dialogs = [els.tokenModal, els.confirmModal, els.newWsModal, els.connectionModal, els.pushModal];
    const dialog = dialogs.find(node => !node.hidden);
    const drawerOpen = els.sidebarDrawer.classList.contains('open');
    for (const node of dialogs) node.inert = Boolean(dialog && node !== dialog);
    els.promptsSheet.inert = Boolean(dialog) || !state.isPromptsSheetOpen;
    els.sidebarDrawer.inert = Boolean(dialog) || state.isPromptsSheetOpen || !drawerOpen;
    activeLayer = dialog || (state.isPromptsSheetOpen ? els.promptsSheet : drawerOpen ? els.sidebarDrawer : null);
    for (const node of [els.header, els.connectionBanner, els.viewHome, els.viewTask]) node.inert = Boolean(activeLayer);
  }

  // A 401 can open pairing on top of a form opened from the drawer. Each
  // layer needs its own return target, including buttons tapped in Safari.
  function setModalOpen(dialog, open, trigger) {
    if (open === !dialog.hidden) return;
    if (open && trigger) modalTriggers.set(dialog, trigger);
    const restore = !open && dialog === activeLayer && modalTriggers.has(dialog);
    dialog.hidden = !open;
    updateLayerAccess();
    if (restore) {
      const target = modalTriggers.get(dialog);
      if (target && target !== document.body && !target.disabled && target.getClientRects().length &&
          !target.closest('[inert]')) {
        target.focus();
      } else {
        const fallback = activeLayer?.querySelector('button:not(:disabled), input:not(:disabled)');
        (fallback || els.connectionPill).focus();
      }
    }
    if (!open) modalTriggers.delete(dialog);
  }

  function containTab(event) {
    const items = [...activeLayer.querySelectorAll('button, input, select, textarea, a[href], summary, [tabindex]')]
      .filter(el => el.tabIndex >= 0 && !el.disabled && !el.closest('[inert]') && el.getClientRects().length);
    if (!items.length) return;
    const index = items.indexOf(document.activeElement);
    const next = index < 0 ? (event.shiftKey ? items.length - 1 : 0)
      : (index + (event.shiftKey ? -1 : 1) + items.length) % items.length;
    event.preventDefault();
    items[next].focus();
  }

  function setTabSelected(button, selected) {
    if (button.getAttribute('aria-selected') === String(selected)) return;
    button.classList.toggle('active', selected);
    button.setAttribute('aria-selected', String(selected));
    button.tabIndex = selected ? 0 : -1;
  }

  function moveTabFocus(event) {
    const tabs = [...event.target.closest('[role="tablist"]').querySelectorAll('[role="tab"]:not([hidden]):not(:disabled)')];
    const index = tabs.indexOf(event.target);
    const next = {
      Home: 0, End: tabs.length - 1,
      ArrowLeft: (index + tabs.length - 1) % tabs.length,
      ArrowRight: (index + 1) % tabs.length
    }[event.key];
    if (!Number.isInteger(next)) return;
    event.preventDefault();
    tabs[next].focus();
    tabs[next].click();
  }

  function openSidebar(triggerEl = els.menuBtn) {
    renderSidebar();
    state.lastDrawerTrigger = triggerEl || els.menuBtn;
    els.sidebarDrawer.setAttribute('aria-hidden', 'false');
    els.menuBtn.setAttribute('aria-expanded', 'true');
    els.sidebarDrawer.classList.add('open');
    els.sidebarOverlay.classList.add('open');
    updateLayerAccess();
    els.drawerCloseBtn.focus();
  }

  function closeSidebar() {
    const wasOpen = els.sidebarDrawer.classList.contains('open');
    els.sidebarDrawer.classList.remove('open');
    els.sidebarOverlay.classList.remove('open');
    updateLayerAccess();
    els.sidebarDrawer.setAttribute('aria-hidden', 'true');
    els.menuBtn.setAttribute('aria-expanded', 'false');
    if (wasOpen) {
      const target = (state.lastDrawerTrigger && !state.lastDrawerTrigger.hidden)
        ? state.lastDrawerTrigger
        : (!els.menuBtn.hidden ? els.menuBtn : els.backInboxBtn);
      if (target) target.focus();
    }
  }

  let agentCatalog = null;
  let catalogRequest = 0;

  function selectedAgent() {
    if (!agentCatalog) return null;
    const id = els.wsAgentSelect.value || agentCatalog.defaultAgent;
    return agentCatalog.agents.find(agent => agent.id === id);
  }

  function updateModelOptions() {
    const agent = selectedAgent();
    els.wsModelWrap.hidden = !agent;
    els.wsCustomModelWrap.hidden = true;
    els.wsCustomModel.value = '';
    els.wsModelSelect.replaceChildren(new Option(localize('Agent default'), ''));
    if (!agent) return;
    for (const model of agent.models) {
      els.wsModelSelect.add(new Option(model.name, model.id));
    }
    els.wsModelSelect.add(new Option(localize('Custom model…'), '__custom'));
  }

  async function loadAgentOptions() {
    const request = ++catalogRequest;
    agentCatalog = null;
    els.agentOptions.hidden = true;
    els.wsAgentSelect.replaceChildren();
    updateModelOptions();
    const permissions = state.host?.defaultBypass ? localize('YOLO permissions') : localize('Default permissions');
    els.modalDefaultsText.textContent = localize('Default agent') + ' • ' + permissions;
    els.agentRetry.hidden = true;
    try {
      const response = await apiFetch('/api/agents', { cache: 'no-store', signal: AbortSignal.timeout(8000) });
      if (!response.ok) throw new Error('agents');
      const catalog = await response.json();
      if (request !== catalogRequest) return;
      if (!Array.isArray(catalog.agents) || !catalog.agents.length) throw new Error('agents');
      agentCatalog = catalog;
      const defaultAgent = catalog.agents.find(agent => agent.id === catalog.defaultAgent);
      const label = defaultAgent ? localize('Mac default ({agent})', { agent: defaultAgent.name }) : localize('Default agent');
      els.wsAgentSelect.add(new Option(label, ''));
      for (const agent of catalog.agents) {
        els.wsAgentSelect.add(new Option(agent.name, agent.id));
      }
      updateModelOptions();
      els.agentOptions.hidden = false;
      els.modalDefaultsText.textContent = permissions;
    } catch {
      if (request !== catalogRequest) return;
      // Older Macs can still create a workstream with their configured defaults.
      agentCatalog = null;
      els.modalDefaultsText.textContent = localize('Agent list unavailable. Using Mac defaults.');
      els.agentRetry.hidden = false;
    }
  }

  function openNewWorkstreamModal(proj, triggerEl) {
    const targetProject = proj || state.projects[0];
    if (!targetProject) return;

    state.activeNewWsProjectId = targetProject.id;
    els.newWsError.hidden = true;

    if (!proj && state.projects.length > 1) {
      els.modalProjectSelectWrap.hidden = false;
      els.modalProjectName.hidden = true;
      els.wsProjectSelect.replaceChildren();
      for (const p of state.projects) {
        const opt = document.createElement('option');
        opt.value = p.id;
        opt.textContent = p.name || localize('Untitled Project');
        els.wsProjectSelect.appendChild(opt);
      }
      els.wsProjectSelect.value = targetProject.id;
    } else {
      els.modalProjectSelectWrap.hidden = true;
      els.modalProjectName.hidden = false;
      els.modalProjectName.textContent = targetProject.name || localize('Untitled Project');
    }

    // Let the first keystroke replace the suggestion, even on iOS where
    // tapping a preselected value moves the caret instead.
    els.wsNameInput.value = '';
    els.wsNameInput.placeholder = generateRandomWorkstreamName();
    loadAgentOptions();
    setModalOpen(els.newWsModal, true, triggerEl);
    els.wsNameInput.focus({preventScroll: true});
  }

  function closeNewWorkstreamModal() {
    catalogRequest++;
    state.activeNewWsProjectId = null;
    setModalOpen(els.newWsModal, false);
    els.newWsError.hidden = true;
    els.modalSubmitBtn.disabled = false;
    els.modalSubmitBtn.textContent = localize('Create');
  }

  async function handleNewWorkstreamSubmit(e) {
    if (e) e.preventDefault();
    const projectId = (!els.modalProjectSelectWrap.hidden && els.wsProjectSelect.value)
      ? els.wsProjectSelect.value
      : state.activeNewWsProjectId;
    if (!projectId || els.modalSubmitBtn.disabled) return;

    const requestedName = els.wsNameInput.value.trim() || els.wsNameInput.placeholder;
    const payload = requestedName ? { name: requestedName } : {};
    const agent = selectedAgent();
    if (agent) {
      const custom = els.wsModelSelect.value === '__custom';
      const model = custom ? els.wsCustomModel.value.trim() : els.wsModelSelect.value;
      if (custom && !/^[a-zA-Z0-9][a-zA-Z0-9._+/@:-]{0,159}$/.test(model)) {
        els.newWsError.textContent = localize('Enter a model ID without spaces or options.');
        els.newWsError.hidden = false;
        els.wsCustomModel.focus();
        return;
      }
      // Pin the agent as well when overriding the model of the Mac default.
      if (els.wsAgentSelect.value || model) payload.codingCLI = agent.id;
      if (model) payload.model = model;
    }
    els.modalSubmitBtn.disabled = true;
    els.modalSubmitBtn.textContent = localize('Creating…');
    els.newWsError.hidden = true;

    try {
      const projId = validateProjectId(projectId);
      const res = await apiFetch(`/api/projects/${projId}/workstreams`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload)
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && data.ok && data.workstream) {
        // A notification or Back may have closed this form during creation.
        // Refresh the list without stealing the newer selection.
        cancelStatusRequest();
        if (els.newWsModal.hidden) {
          fetchStatusSilently();
          return;
        }
        const proj = state.projects.find(p => p.id === projId);
        if (proj && !findWorkstream(data.workstream.id)) {
          if (!proj.workstreams) proj.workstreams = [];
          proj.workstreams.push({
            id: data.workstream.id,
            name: data.workstream.name,
            branch: data.workstream.branch,
            codingCLI: data.workstream.codingCLI,
            model: data.workstream.model,
            agentState: 'idle',
            tmuxActive: true,
            hasLiveAgent: false,
            activeSubagents: 0,
            subagents: [],
            listeningPorts: [],
            lastAccessedAt: new Date().toISOString()
          });
        }
        closeNewWorkstreamModal();
        openTask(data.workstream.id);
        fetchStatusSilently();
      } else {
        els.newWsError.textContent = data.error || localize('Could not create workstream.');
        els.newWsError.hidden = false;
        els.modalSubmitBtn.disabled = false;
        els.modalSubmitBtn.textContent = localize('Create');
      }
    } catch (err) {
      els.newWsError.textContent = (err && err.message) || localize('Network error while creating workstream.');
      els.newWsError.hidden = false;
      els.modalSubmitBtn.disabled = false;
      els.modalSubmitBtn.textContent = localize('Create');
    }
  }

  function openArchiveModal(proj, ws, triggerEl) {
    state.pendingArchiveTarget = { project: proj, workstream: ws };
    els.confirmModalTitle.textContent = localize('Archive "{name}"?', ws);
    els.confirmModalBody.textContent = localize('This stops the workstream session and removes it from your active list. Your git worktree and branch remain safely on disk.');
    els.confirmModalError.hidden = true;
    els.confirmOkBtn.disabled = false;
    els.confirmOkBtn.textContent = localize('Archive');
    setModalOpen(els.confirmModal, true, triggerEl);
    els.confirmCancelBtn.focus();
  }

  function closeArchiveModal() {
    state.pendingArchiveTarget = null;
    setModalOpen(els.confirmModal, false);
    els.confirmModalError.hidden = true;
  }

  async function confirmArchiveWorkstream() {
    const target = state.pendingArchiveTarget;
    if (!target || els.confirmOkBtn.disabled) return;

    els.confirmOkBtn.disabled = true;
    els.confirmOkBtn.textContent = localize('Archiving…');
    els.confirmModalError.hidden = true;

    try {
      const wsId = validateWorkstreamId(target.workstream.id);
      const res = await apiFetch(`/api/workstreams/${wsId}/close`, { method: 'POST' });
      if (!res.ok) {
        const json = await res.json().catch(() => ({}));
        throw new Error(json.error || localize('Archive failed (HTTP {status})', { status: res.status }));
      }

      if (target.project.workstreams) {
        target.project.workstreams = target.project.workstreams.filter(w => w.id !== wsId);
      }
      const wasSelected = state.selectedWorkstreamId === wsId;
      closeArchiveModal();
      if (wasSelected) {
        state.selectedWorkstreamId = null;
        navigateToHome(true);
      } else {
        renderAll();
      }
      showToast(localize('Archived {name}', target.workstream));
    } catch (err) {
      els.confirmModalError.textContent = (err && err.message) || localize('Could not archive workstream.');
      els.confirmModalError.hidden = false;
      els.confirmOkBtn.disabled = false;
      els.confirmOkBtn.textContent = localize('Archive');
    }
  }

  // Clone the already localized, ID-free guide so both entry points share
  // the same instructions and each disclosure keeps its own open state.
  const pairingHelp = els.connectionHelp.cloneNode(true);
  els.tokenFallbackDetails.before(pairingHelp);
  let pairingRequest = null;

  function setPairingError(input, message = '', invalid = Boolean(message)) {
    const error = input === els.pairCodeInput ? els.pairError : els.tokenError;
    error.hidden = !message;
    setText(error, message);
    if (invalid) input.setAttribute('aria-invalid', 'true');
    else input.removeAttribute('aria-invalid');
    if (message && document.activeElement === input) error.scrollIntoView({ block: 'nearest' });
  }

  function setPairingBusy(input) {
    for (const field of [els.pairCodeInput, els.tokenInput]) {
      field.readOnly = Boolean(input);
      field.form.setAttribute('aria-busy', String(field === input));
    }
    els.pairCodeSubmitBtn.disabled = els.tokenSubmitBtn.disabled = Boolean(input);
    setText(els.pairCodeSubmitBtn, input === els.pairCodeInput ? localize('Pairing…') : localize('Pair Device'));
    setText(els.tokenSubmitBtn, input === els.tokenInput ? localize('Pairing…') : localize('Connect with Token'));
  }

  function openTokenModal(trigger = document.activeElement) {
    if (!els.tokenModal.hidden) return;
    if (!els.pushModal.hidden) closePushModal();
    state.pushSubscription = null;
    state.pushVapidPublicKey = null;
    renderPushHeaderIndicator();
    pairingHelp.open = els.tokenFallbackDetails.open = false;
    setModalOpen(els.tokenModal, true, trigger);
    els.pairCodeInput.focus();
  }

  function closeTokenModal() {
    pairingRequest?.abort();
    pairingRequest = null;
    setPairingBusy(null);
    for (const field of [els.pairCodeInput, els.tokenInput]) {
      field.value = '';
      setPairingError(field);
    }
    setModalOpen(els.tokenModal, false);
  }

  async function submitPairing(input) {
    if (pairingRequest || els.tokenModal.hidden) return;
    const code = input === els.pairCodeInput;
    const value = code ? normalizePairingCodeInput(input.value) : input.value.trim();
    if (code ? value.length !== 6 : !isValidToken(value)) {
      setPairingError(input, code ? localize('Enter all 6 digits shown in Dockyard on your Mac.')
        : localize('Enter a valid pairing token (letters, numbers, underscores or hyphens).'));
      input.focus();
      return;
    }

    const request = pairingRequest = new AbortController();
    const timeout = setTimeout(() => request.abort(), 10000);
    setPairingError(input);
    setPairingBusy(input);
    try {
      // Check a pasted token independently of the current cookie. A typo
      // must not replace a working credential or dismiss the error field.
      const res = code ? await fetch('/api/pair', {
        method: 'POST', credentials: 'same-origin', signal: request.signal,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ code: value })
      }) : await fetch('/api/status', {
        credentials: 'omit', cache: 'no-store', signal: request.signal,
        headers: { Authorization: 'Bearer ' + value }
      });
      const data = await res.json().catch(() => null);
      if (request !== pairingRequest) return;
      if (!res.ok || (code ? !data?.ok || !isValidToken(data.token) : !Continuity.validSnapshot(data))) {
        const message = !code && res.status === 401
          ? localize('This token did not work. Copy the current token or use the pairing code.')
          : pairingFailure(res.status, data, res.headers.get('Retry-After'));
        setPairingError(input, message, res.status === 401 || data?.reason === 'invalid_format');
        if (document.activeElement === document.body) input.focus();
        if (document.activeElement === input && res.status === 401) input.select();
        return;
      }

      cancelStatusRequest();
      cancelContentRequests();
      disconnectSocket();
      networkOffline = false;
      state.connected = false;
      authToken = code ? data.token.trim() : value;
      safeStorageSet(localStorage, 'dockyard_token', authToken);
      if (!els.connectionModal.hidden) closeConnectionModal();
      closeTokenModal();
      showToast(localize('Paired with Dockyard Mac'));
      if (code) {
        state.wsState = 'connecting';
        renderConnectionUI();
        fetchStatusSilently();
      } else {
        acceptStatus(data);
      }
    } catch (_) {
      if (request === pairingRequest) setPairingError(input, pairingFailure(0), false);
    } finally {
      clearTimeout(timeout);
      if (request === pairingRequest) {
        pairingRequest = null;
        setPairingBusy(null);
      }
    }
  }

  function renderConnectionDetails() {
    const mode = connectionMode(state);
    const rows = [
      [localize('Host'), state.host?.name || localize('Not connected')],
      [localize('Link'), mode === 'live' ? localize('Live WebSocket') : mode === 'connected' ? localize('Polling') : connectionLabels[mode]],
      [localize('Last confirmed'), state.lastConfirmedAt ? formatRelativeTime(state.lastConfirmedAt) : localize('Never')],
      [localize('Tmux sessions'), state.host ? (state.host.tmuxInstalled ? (state.host.tmuxEnabled ? localize('Enabled') : localize('Disabled in Settings')) : localize('Not installed')) : localize('Unknown')]
    ];
    const list = els.connectionDetailsList;
    rows.forEach(([label, value], index) => {
      if (!list.children[index * 2]) list.append(document.createElement('dt'), document.createElement('dd'));
      setText(list.children[index * 2], label);
      setText(list.children[index * 2 + 1], value);
    });
    els.connectionRefreshBtn.hidden = mode === 'unauthorized';
  }

  function openConnectionModal(trigger, showHelp = false) {
    renderConnectionDetails();
    els.connectionHelp.open = showHelp;
    setModalOpen(els.connectionModal, true, trigger);
    if (showHelp) els.connectionHelp.querySelector('summary').focus();
    else if (els.connectionRefreshBtn.hidden) els.connectionTokenBtn.focus();
    else els.connectionRefreshBtn.focus();
  }

  function closeConnectionModal() {
    setModalOpen(els.connectionModal, false);
  }

  function closeAnyOpenModal() {
    if (!els.tokenModal.hidden) { closeTokenModal(); return true; }
    if (!els.newWsModal.hidden) { closeNewWorkstreamModal(); return true; }
    if (!els.confirmModal.hidden) { closeArchiveModal(); return true; }
    if (!els.connectionModal.hidden) { closeConnectionModal(); return true; }
    if (els.pushModal && !els.pushModal.hidden) { closePushModal(); return true; }
    return false;
  }

  // =========================================================================
  // W3C Web Push Notifications (iOS 16.4+ Standalone PWA & Browsers)
  // =========================================================================

  function urlBase64ToUint8Array(base64String) {
    const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
    const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
    const rawData = window.atob(base64);
    const outputArray = new Uint8Array(rawData.length);
    for (let i = 0; i < rawData.length; i += 1) {
      outputArray[i] = rawData.charCodeAt(i);
    }
    return outputArray;
  }

  function detectPushEnvironment() {
    const ua = navigator.userAgent || '';
    const isIOS = /iPad|iPhone|iPod/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
    const isStandalone = (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches)
      || window.navigator.standalone === true;

    if (!window.isSecureContext) {
      return { status: 'insecure', isIOS, isStandalone };
    }
    if (isIOS && !isStandalone) {
      return { status: 'ios_needs_install', isIOS, isStandalone };
    }
    if (typeof Notification === 'undefined' || (!window.pushManager && (!navigator.serviceWorker || !window.PushManager))) {
      return { status: 'unsupported', isIOS, isStandalone };
    }
    if (Notification.permission === 'denied') {
      return { status: 'denied', isIOS, isStandalone };
    }
    return { status: 'ready', isIOS, isStandalone };
  }

  function inferDeviceLabel() {
    const ua = navigator.userAgent || '';
    if (/iPhone/.test(ua)) return 'iPhone PWA';
    if (/iPad/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)) return 'iPad PWA';
    if (/Android/.test(ua)) return 'Android Browser';
    return 'Web Browser';
  }

  function renderPushHeaderIndicator() {
    if (!els.pushBtn) return;
    const isActive = Boolean(state.pushSubscription) && state.pushEnabledOnServer
      && detectPushEnvironment().status === 'ready';
    els.pushBtn.classList.toggle('subscribed', isActive);
    if (els.pushBtnDot) {
      els.pushBtnDot.hidden = !isActive;
    }
    els.pushBtn.setAttribute(
      'aria-label',
      isActive ? localize('Mobile push notifications active') : localize('Enable mobile push notifications')
    );
  }

  function setPushFeedback(message, tone = '') {
    if (!els.pushFeedback) return;
    if (!message) {
      els.pushFeedback.hidden = true;
      els.pushFeedback.textContent = '';
      els.pushFeedback.className = 'push-feedback';
      return;
    }
    els.pushFeedback.textContent = message;
    els.pushFeedback.className = tone ? `push-feedback ${tone}` : 'push-feedback';
    els.pushFeedback.hidden = false;
  }

  function renderPushModal() {
    if (!els.pushModal || !els.pushStatusCard) return;
    const env = detectPushEnvironment();
    const isSubscribed = Boolean(state.pushSubscription);

    els.pushStatusCard.className = 'push-status-card';
    if (els.pushIosGuide) els.pushIosGuide.hidden = true;
    if (els.pushEnableBtn) { els.pushEnableBtn.hidden = true; els.pushEnableBtn.disabled = state.pushBusy; }
    if (els.pushTestBtn) { els.pushTestBtn.hidden = true; els.pushTestBtn.disabled = state.pushBusy; }
    if (els.pushDisableBtn) { els.pushDisableBtn.hidden = true; els.pushDisableBtn.disabled = state.pushBusy; }

    if (env.status === 'insecure') {
      els.pushStatusCard.classList.add('warning');
      els.pushStatusTitle.textContent = localize('HTTPS required for Push');
      els.pushStatusSubtitle.textContent = localize('Use a trusted HTTPS address for the Companion. On your Mac, set the Custom Base URL in Settings → Mobile Companion, then scan the new QR code.');
    } else if (env.status === 'ios_needs_install') {
      els.pushStatusCard.classList.add('warning');
      els.pushStatusTitle.textContent = localize('Add to Home Screen first');
      els.pushStatusSubtitle.textContent = localize('On iPhone and iPad, Apple only delivers Web Push notifications to web apps opened from the Home Screen.');
      if (els.pushIosGuide) els.pushIosGuide.hidden = false;
    } else if (env.status === 'unsupported') {
      els.pushStatusCard.classList.add('error');
      els.pushStatusTitle.textContent = localize('Not supported in this browser');
      els.pushStatusSubtitle.textContent = localize('Update to iOS 16.4+ or open Dockyard in a browser with Service Worker and Push API support.');
    } else if (env.status === 'denied') {
      els.pushStatusCard.classList.add('error');
      els.pushStatusTitle.textContent = localize('Notifications blocked on this device');
      els.pushStatusSubtitle.textContent = localize('Re-enable notifications for Dockyard in your device Settings → Notifications, then return here.');
    } else if (state.pushChecking) {
      els.pushStatusTitle.textContent = localize('Checking support…');
      els.pushStatusSubtitle.textContent = localize('Checking this device with your Mac…');
    } else if (state.pushCheckFailed || !state.pushManager || !state.pushVapidPublicKey) {
      els.pushStatusCard.classList.add('error');
      els.pushStatusTitle.textContent = localize('Could not check notifications');
      els.pushStatusSubtitle.textContent = localize('Check your connection to Dockyard on the Mac and try again.');
      els.pushEnableBtn.hidden = false;
      els.pushEnableBtn.textContent = localize('Retry');
    } else if (!state.pushEnabledOnServer) {
      els.pushStatusCard.classList.add('warning');
      els.pushStatusTitle.textContent = localize('Paused in Dockyard Mac Settings');
      els.pushStatusSubtitle.textContent = localize('Turn on push notifications in Dockyard on your Mac under Settings → Mobile Companion.');
      els.pushDisableBtn.hidden = !isSubscribed;
    } else if (isSubscribed) {
      els.pushStatusCard.classList.add('active');
      els.pushStatusTitle.textContent = localize('Push active on this device');
      els.pushStatusSubtitle.textContent = localize('Your Mac will alert you when a workstream needs input or stops with an error. Finished turns stay in the inbox.');
      els.pushTestBtn.hidden = false;
      els.pushDisableBtn.hidden = false;
    } else {
      els.pushStatusTitle.textContent = localize('Ready to enable');
      els.pushStatusSubtitle.textContent = localize('Get lock-screen alerts when agents need input or stop with an error. Alerts include project and workstream names.');
      if (els.pushEnableBtn) {
        els.pushEnableBtn.hidden = false;
        els.pushEnableBtn.textContent = state.pushBusy ? localize('Enabling…') : localize('Enable Push');
      }
    }
  }

  function openPushModal() {
    if (!els.pushModal) return;
    setPushFeedback('');
    renderPushModal();
    setModalOpen(els.pushModal, true);
    els.pushCloseBtn.focus();
    refreshLocalPushSubscription();
  }

  function closePushModal() {
    if (!els.pushModal) return;
    setModalOpen(els.pushModal, false);
    els.pushBtn.focus();
  }

  function applyPushConfig(config) {
    if (config.vapidPublicKey) state.pushVapidPublicKey = config.vapidPublicKey;
    if (typeof config.subscriptionCount === 'number') state.pushSubscriptionCount = config.subscriptionCount;
    if (typeof config.enabled === 'boolean') state.pushEnabledOnServer = config.enabled;
  }

  function subscriptionMatchesKey(subscription, publicKey) {
    const key = subscription.options?.applicationServerKey;
    if (!key) return true; // Older browsers may not expose the original key.
    const expected = urlBase64ToUint8Array(publicKey);
    const actual = new Uint8Array(key);
    return actual.length === expected.length && actual.every((byte, i) => byte === expected[i]);
  }

  async function preparePushManager() {
    // Declarative Web Push (iOS 18.4+) shares the root worker's subscription
    // and keeps working even when iOS has removed the service worker.
    if (window.pushManager) return window.pushManager;

    // An unsuccessful install can leave serviceWorker.ready pending forever.
    let timer;
    try {
      const ready = navigator.serviceWorker.register('/sw.js', { scope: '/' })
        .then(() => navigator.serviceWorker.ready);
      const registration = await Promise.race([
        ready,
        new Promise((_, reject) => { timer = setTimeout(reject, 10000); })
      ]);
      return registration.pushManager;
    } finally {
      clearTimeout(timer);
    }
  }

  async function refreshLocalPushSubscription() {
    if (state.pushBusy || state.pushChecking) return;
    if (detectPushEnvironment().status !== 'ready') {
      state.pushSubscription = null;
      renderPushHeaderIndicator();
      if (!els.pushModal.hidden) renderPushModal();
      return;
    }
    state.pushChecking = true;
    state.pushCheckFailed = false;
    if (!els.pushModal.hidden) renderPushModal();
    try {
      // Prepare the manager and public key before the user taps Enable.
      if (!state.pushManager) state.pushManager = await preparePushManager();
      const existing = await state.pushManager.getSubscription();
      if (existing || !state.pushVapidPublicKey || !state.connected) {
        const response = await apiFetch('/api/push/config', {
          cache: 'no-store',
          signal: AbortSignal.timeout(10000),
          headers: existing ? { 'X-Dockyard-Push-Endpoint': existing.endpoint } : {}
        });
        if (!response.ok) throw new Error('push config');
        const config = await response.json();
        if (!config.vapidPublicKey || typeof config.subscribed !== 'boolean') throw new Error('push config');
        applyPushConfig(config);
        if (existing && (!config.subscribed || !subscriptionMatchesKey(existing, config.vapidPublicKey))) {
          // A cleared or expired registration must not be silently re-added.
          await existing.unsubscribe();
          state.pushSubscription = null;
          return;
        }
      }
      state.pushSubscription = Notification.permission === 'granted' ? existing : null;
    } catch {
      state.pushSubscription = null;
      state.pushCheckFailed = true;
    } finally {
      state.pushChecking = false;
      renderPushHeaderIndicator();
      if (!els.pushModal.hidden) renderPushModal();
    }
  }

  async function enableMobilePush() {
    if (state.pushBusy || state.pushChecking || detectPushEnvironment().status !== 'ready') return;
    setPushFeedback('');
    if (state.pushCheckFailed || !state.pushManager || !state.pushVapidPublicKey) {
      return refreshLocalPushSubscription();
    }
    if (!state.pushEnabledOnServer) return;
    state.pushBusy = true;
    renderPushModal();

    try {
      // Safari prompts for permission here. An intervening fetch, permission
      // request, or service worker lookup can lose the tap's user activation.
      const sub = await state.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: urlBase64ToUint8Array(state.pushVapidPublicKey)
      });
      const { endpoint, keys } = sub.toJSON();
      if (!endpoint || !keys?.p256dh || !keys?.auth) {
        setPushFeedback(localize('Browser did not return encryption keys for push subscription.'), 'error');
        return;
      }

      const res = await apiFetch('/api/push/subscribe', {
        method: 'POST',
        signal: AbortSignal.timeout(10000),
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ endpoint, keys, deviceLabel: inferDeviceLabel(), companionOrigin: location.origin })
      });
      const json = await res.json().catch(() => ({}));
      if (!res.ok || !json.ok) {
        setPushFeedback(localize('Failed to save subscription (HTTP {status})', { status: res.status }), 'error');
        return;
      }

      applyPushConfig(json);
      state.pushSubscription = sub;
      renderPushHeaderIndicator();
      if (state.pushEnabledOnServer) {
        setPushFeedback(localize('Push notifications enabled! Tap "Send Test" to verify lock-screen delivery.'), 'success');
        showToast(localize('Push notifications enabled'));
      }
    } catch (error) {
      setPushFeedback(error.name === 'NotAllowedError'
        ? localize('Notification permission was not granted.')
        : localize('Could not enable push notifications.'), 'error');
    } finally {
      state.pushBusy = false;
      renderPushModal();
    }
  }

  async function disableMobilePush() {
    if (state.pushBusy || state.pushChecking || !state.pushSubscription) return;
    state.pushBusy = true;
    setPushFeedback('');
    renderPushModal();

    try {
      const sub = state.pushSubscription;
      const response = await apiFetch('/api/push/unsubscribe', {
        method: 'POST',
        signal: AbortSignal.timeout(10000),
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ endpoint: sub.endpoint })
      });
      const result = await response.json();
      if (!response.ok || !result.ok) throw new Error('unsubscribe');
      applyPushConfig(result);
      state.pushSubscription = null;
      renderPushHeaderIndicator();
      await sub.unsubscribe();
      setPushFeedback(localize('Push notifications disabled on this device.'));
      showToast(localize('Push disabled'));
    } catch {
      setPushFeedback(localize('Could not finish disabling notifications. Check your connection and try again.'), 'error');
    } finally {
      state.pushBusy = false;
      renderPushModal();
    }
  }

  async function sendTestMobilePush() {
    if (state.pushBusy || state.pushChecking || !state.pushSubscription || !state.pushEnabledOnServer) return;
    state.pushBusy = true;
    let recheck = false;
    setPushFeedback(localize('Sending test push through Apple / browser push service…'));
    renderPushModal();

    try {
      const res = await apiFetch('/api/push/test', {
        method: 'POST',
        signal: AbortSignal.timeout(20000),
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ endpoint: state.pushSubscription.endpoint })
      });
      const json = await res.json().catch(() => ({}));
      if (res.ok && json.ok) {
        setPushFeedback(localize('Test accepted by the push service. Check Notification Center on this device.'), 'success');
      } else {
        if (json.removedExpired > 0) {
          const stale = state.pushSubscription;
          state.pushSubscription = null;
          renderPushHeaderIndicator();
          await stale.unsubscribe().catch(() => {});
          setPushFeedback(localize('Subscription expired. Enable notifications again.'), 'error');
        } else {
          // A test with no send attempts means this phone was removed or the
          // Mac paused push while the dialog was open.
          recheck = res.ok && json.failed === 0;
          setPushFeedback(json.error || localize('Could not deliver test push.'), 'error');
        }
      }
    } catch (err) {
      setPushFeedback(localize('Network error sending test push.'), 'error');
    } finally {
      state.pushBusy = false;
      if (recheck) await refreshLocalPushSubscription();
      else renderPushModal();
    }
  }

  // =========================================================================
  // Composer Textarea Helpers
  // =========================================================================

  function autoResizeTextarea() {
    const ta = els.promptInput;
    if (!ta) return;
    ta.style.height = 'auto';
    ta.style.height = ta.scrollHeight + 'px';
    if (ta.selectionStart === ta.value.length) ta.scrollTop = ta.scrollHeight;
    // Measuring a multiline draft briefly shrinks it back to one row.
    // WebKit can clamp the mirror scroll position during that layout.
    if (state.taskTab === 'terminal' && state.autoScroll) scrollToBottom();
  }

  function onComposerInputChanged() {
    autoResizeTextarea();
    if (state.selectedWorkstreamId) {
      saveDraftForWorkstream(state.selectedWorkstreamId, els.promptInput.value);
    }
    if (state.failedSendInfo && state.failedSendInfo.type !== 'info') {
      // Editing starts a new message.
      state.failedSendInfo = null;
    }
    renderComposerState();
  }

  // =========================================================================
  // WebSocket Connection
  // =========================================================================

  let activeSocket = null;
  let lastSocketSnapshotAt = 0;
  let wsReconnectTimer = null;

  function disconnectSocket() {
    clearTimeout(wsReconnectTimer);
    wsReconnectTimer = null;
    lastSocketSnapshotAt = 0;
    const previous = activeSocket;
    activeSocket = null;
    previous?.close();
  }

  function scheduleSocketReconnect() {
    wsReconnectTimer = setTimeout(() => {
      wsReconnectTimer = null;
      setupWebSocket();
    }, 5000);
  }

  function setupWebSocket() {
    if (!state.connected || activeSocket || wsReconnectTimer || document.hidden) return;

    const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
    const wsUrl = `${protocol}//${window.location.host}/ws?token=${encodeURIComponent(authToken)}`;

    let ws = null;
    let pingTimer = null;
    try {
      ws = new WebSocket(wsUrl);
      activeSocket = ws;
    } catch (_) {
      scheduleSocketReconnect();
      return;
    }

    ws.onopen = () => {
      if (activeSocket !== ws) return;
      pingTimer = setInterval(() => {
        if (ws && ws.readyState === WebSocket.OPEN) {
          ws.send('ping');
        }
      }, 8000);
    };

    ws.onmessage = (event) => {
      if (ws !== activeSocket || state.wsState === 'unauthorized' || event.data === 'pong') return;
      try {
        const msg = JSON.parse(event.data);
        if (msg.type === 'snapshot' && Continuity.validSnapshot(msg)) {
          // A socket frame queued before a tap cannot establish that the
          // target is gone. Let the fresh HTTP lookup resolve that case.
          if (statusRequest && continuity.missingTarget(msg)) return;
          applySnapshot(msg, true);
          if (state.view === 'home') fetchWaitingPreviews();
        } else if (msg.type === 'state_change') {
          // A delta does not carry the new turn or its read receipt.
          fetchStatusSilently();
        } else if (msg.type === 'terminal_chunk') {
          if (state.view === 'task' && state.taskTab === 'terminal' && msg.workstreamId === state.selectedWorkstreamId && msg.text) {
            renderTerminal(msg.text);
          }
        }
      } catch (err) {
        console.error('Error handling WebSocket message:', err);
      }
    };

    ws.onclose = () => {
      if (pingTimer) clearInterval(pingTimer);
      if (activeSocket !== ws) return;
      activeSocket = null;
      lastSocketSnapshotAt = 0;
      scheduleSocketReconnect();
      // Some proxies only support HTTP. Keep the confirmed inbox usable.
      if (state.wsState === 'live') {
        state.wsState = 'connected';
        renderConnectionUI();
        fetchStatusSilently();
      }
    };

    ws.onerror = () => {
      if (pingTimer) clearInterval(pingTimer);
      ws.close();
    };
  }

  // =========================================================================
  // Event Listeners
  // =========================================================================

  els.menuBtn.addEventListener('click', () => openSidebar(els.menuBtn));
  els.drawerCloseBtn.addEventListener('click', closeSidebar);
  els.sidebarOverlay.addEventListener('click', closeSidebar);
  els.drawerInboxBtn.addEventListener('click', () => navigateToHome(true));
  els.backInboxBtn.addEventListener('click', () => {
    // Reuse the original entry on internal visits. Deep links must stay
    // inside the Companion even if the previous page was another site.
    if (history.state?.dockyardFromInbox && Continuity.taskFromHash(window.location.hash)) {
      // Back may reload the previous document instead of firing hashchange.
      continuity.remember('home', null, null, state.homeFilter);
      history.back();
    } else navigateToHome(true);
  });

  els.connectionPill.addEventListener('click', () => openConnectionModal(els.connectionPill));
  els.connectionHelpBtn.addEventListener('click', () => openConnectionModal(els.connectionHelpBtn, true));
  els.btnReconnect.addEventListener('click', reconnect);

  // Home filters & create
  els.homeFilters.querySelectorAll('.filter-pill').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.homeFilter = btn.dataset.filter || 'all';
      continuity.remember('home', null, null, state.homeFilter);
      if (window.location.hash) history.replaceState(null, '', window.location.pathname + window.location.search);
      els.viewHome.scrollTop = 0;
      renderHomeInbox();
    });
  });

  els.homeNewWsBtn.addEventListener('click', () => openNewWorkstreamModal(null, els.homeNewWsBtn));
  els.emptyStateAction.addEventListener('click', () => openNewWorkstreamModal(null, els.emptyStateAction));

  // Task view tabs & controls
  els.sessionDetails.addEventListener('toggle', () => {
    if (needsActivityDetails(state.selectedWorkstreamId)) {
      renderTaskOverview();
      fetchWorkstreamActivity(state.selectedWorkstreamId);
    }
  });
  els.tabOverview.addEventListener('click', () => setTaskTab('overview'));
  els.tabTerminal.addEventListener('click', () => setTaskTab('terminal'));
  els.tabBrowser.addEventListener('click', () => setTaskTab('browser'));
  els.btnOpenTerminal.addEventListener('click', () => setTaskTab('terminal'));
  els.btnActivityTimeline.addEventListener('click', () => {
    state.activityMode = 'timeline';
    if (state.view === 'task') renderTaskOverview();
  });
  els.btnActivityRaw.addEventListener('click', () => {
    state.activityMode = 'raw';
    if (state.view === 'task') renderTaskOverview();
  });
  els.btnToggleOutcomeDetails.addEventListener('click', () => {
    state.outcomeDetailsExpanded = !state.outcomeDetailsExpanded;
    if (state.view === 'task') renderTaskOverview();
  });
  els.btnRefreshActivity.addEventListener('click', () => {
    if (state.selectedWorkstreamId) {
      fetchWorkstreamActivity(state.selectedWorkstreamId);
    }
  });

  els.taskArchiveBtn.addEventListener('click', () => {
    const found = findWorkstream(state.selectedWorkstreamId);
    if (found) openArchiveModal(found.project, found.workstream, els.taskArchiveBtn);
  });

  els.btnApprove.addEventListener('click', () => sendAction('approve'));
  els.btnDeny.addEventListener('click', () => sendAction('deny'));
  els.btnFocusReply.addEventListener('click', () => {
    els.promptInput.focus();
  });

  function requestInterrupt() {
    const now = Date.now();
    if (now < state.interruptArmedUntil) {
      state.interruptArmedUntil = 0;
      sendAction('interrupt');
    } else {
      state.interruptArmedUntil = now + 4000;
      if (state.taskTab === 'terminal') showToast(localize('Tap again to interrupt (Ctrl+C)'));
      renderTaskOverview();
      setTimeout(() => {
        if (Date.now() >= state.interruptArmedUntil) {
          state.interruptArmedUntil = 0;
          if (state.view === 'task') renderTaskOverview();
        }
      }, 4100);
    }
  }
  els.btnInterruptSafe.addEventListener('click', requestInterrupt);

  // Composer events
  els.promptInput.addEventListener('input', onComposerInputChanged);
  els.promptInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) {
      e.preventDefault();
      sendPrompt();
    }
  });
  els.sendBtn.addEventListener('click', () => sendPrompt());
  els.micBtn.addEventListener('click', toggleVoiceDictation);

  els.composerRetryBtn.addEventListener('click', () => {
    const failure = state.failedSendInfo;
    if (!failure?.canRetry || state.selectedWorkstreamId !== failure.workstreamId) return;
    if (failure.clientMessageId) retryOutboxEntry(failure.workstreamId, failure.clientMessageId);
    else sendPrompt(failure.retryQuickPayload);
  });
  els.composerDismissBtn.addEventListener('click', () => {
    state.failedSendInfo = null;
    for (const entry of state.outboxByWorkstream.get(state.selectedWorkstreamId) || []) {
      if (entry.unconfirmed) entry.dismissed = true;
    }
    saveOutbox();
    renderComposerState();
  });

  els.imageBtn.addEventListener('click', () => els.imageInput.click());
  els.imageInput.addEventListener('change', () => {
    const file = els.imageInput.files && els.imageInput.files[0];
    if (file) uploadImageFile(file);
  });
  els.attachmentRetryBtn.addEventListener('click', () => {
    if (state.pendingAttachment && state.pendingAttachment.file) {
      uploadImageFile(state.pendingAttachment.file);
    }
  });
  els.attachmentRemoveBtn.addEventListener('click', () => clearAttachment());

  els.promptInput.addEventListener('paste', handlePaste);
  document.addEventListener('paste', handlePaste);

  // Keep the keyboard in place when using the terminal accessory keys.
  els.terminalKeys.addEventListener('pointerdown', event => {
    if (document.activeElement === els.promptInput) event.preventDefault();
  });
  els.terminalKeys.addEventListener('click', event => {
    const button = event.target.closest('[data-key]');
    if (!button || button.disabled) return;
    const key = button.dataset.key;
    if (key === 'ctrl-c') {
      requestInterrupt();
      return;
    }
    const input = terminalKeyInput(key);
    if (!input) return;
    if (state.interruptArmedUntil) {
      state.interruptArmedUntil = 0;
      document.getElementById('usage-toast')?.classList.remove('visible');
      button.parentElement.querySelector('.armed')?.classList.remove('armed');
    }
    // Preserve tap order for sequences such as Down, Down, Enter.
    const wsId = state.selectedWorkstreamId;
    const generation = keyGeneration;
    keyQueue = keyQueue.then(() => sendRawKey(wsId, input, generation));
  });

  els.terminalSettingsBtn.addEventListener('click', () => setTerminalSettingsOpen(els.terminalSettings.hidden));
  els.btnFontSmaller.addEventListener('click', () => changeTerminalSize(-1));
  els.btnFontLarger.addEventListener('click', () => changeTerminalSize(1));
  els.btnToggleWrap.addEventListener('click', toggleWrapMode);
  els.btnClearTerminal.addEventListener('click', () => {
    displayedTerminalText = null;
    els.terminalMirror.replaceChildren();
    setTerminalSettingsOpen(false);
    state.autoScroll = false;
    els.scrollBottomBtn.hidden = false;
  });

  els.terminalMirror.addEventListener('scroll', () => {
    const mirror = els.terminalMirror;
    if (!mirror.clientHeight || displayedTerminalText === null) return;
    if (state.autoScroll && mirror.clientHeight !== followedHeight) {
      scrollToBottom();
      return;
    }
    const atBottom = mirror.scrollHeight - mirror.scrollTop - mirror.clientHeight <= 12;
    if (atBottom && !state.autoScroll) followTerminal();
    else if (!atBottom) {
      state.autoScroll = false;
      els.scrollBottomBtn.hidden = false;
    }
  }, {passive: true});

  els.scrollBottomBtn.addEventListener('click', followTerminal);
  document.addEventListener('selectionchange', () => {
    if (state.view === 'task' && state.taskTab === 'terminal' && state.autoScroll &&
        latestTerminalText !== null && !hasTerminalSelection()) renderTerminal(latestTerminalText);
  });

  // Keyboard, multiline drafts, attachments and display controls all resize
  // the mirror independently of window resize events.
  if ('ResizeObserver' in window) {
    // WebKit can report a zero-width title on the first frame after navigation.
    new ResizeObserver(fitTaskTitle).observe(els.taskTitleWrap);
    new ResizeObserver(() => {
      if (state.autoScroll && !hasTerminalSelection()) scrollToBottom();
    }).observe(els.terminalMirror);
    // Rotation and dictation support change the available line width.
    let inputWidth;
    new ResizeObserver(([entry]) => {
      const { width } = entry.contentRect;
      if (width && width !== inputWidth) {
        inputWidth = width;
        requestAnimationFrame(autoResizeTextarea);
      }
    }).observe(els.promptInput);
  }

  // Modals
  els.newWsModal.addEventListener('click', (e) => { if (e.target === els.newWsModal) closeNewWorkstreamModal(); });
  els.modalCloseBtn.addEventListener('click', closeNewWorkstreamModal);
  els.modalCancelBtn.addEventListener('click', closeNewWorkstreamModal);
  els.agentRetry.addEventListener('click', loadAgentOptions);
  els.agentOptions.addEventListener('input', () => { els.newWsError.hidden = true; });
  els.wsAgentSelect.addEventListener('change', updateModelOptions);
  els.wsModelSelect.addEventListener('change', () => {
    const custom = els.wsModelSelect.value === '__custom';
    els.wsCustomModelWrap.hidden = !custom;
    if (custom) els.wsCustomModel.focus();
  });
  els.newWsForm.addEventListener('submit', handleNewWorkstreamSubmit);
  els.wsDiceBtn.addEventListener('click', () => {
    els.wsNameInput.value = '';
    els.wsNameInput.placeholder = generateRandomWorkstreamName();
    els.wsNameInput.focus();
  });

  els.confirmModal.addEventListener('click', (e) => { if (e.target === els.confirmModal) closeArchiveModal(); });
  els.confirmCloseBtn.addEventListener('click', closeArchiveModal);
  els.confirmCancelBtn.addEventListener('click', closeArchiveModal);
  els.confirmOkBtn.addEventListener('click', confirmArchiveWorkstream);

  els.tokenModal.addEventListener('click', (e) => { if (e.target === els.tokenModal) closeTokenModal(); });
  els.tokenCloseBtn.addEventListener('click', closeTokenModal);
  els.tokenCancelBtn.addEventListener('click', closeTokenModal);

  els.pairCodeInput.addEventListener('input', () => {
    const input = els.pairCodeInput;
    const formatted = formatPairingCodeInput(input.value);
    if (input.value !== formatted) input.value = formatted;
    setPairingError(input);
    if (normalizePairingCodeInput(formatted).length === 6) submitPairing(input);
  });
  els.tokenInput.addEventListener('input', () => setPairingError(els.tokenInput));

  for (const input of [els.pairCodeInput, els.tokenInput]) {
    input.form.addEventListener('submit', event => {
      event.preventDefault();
      submitPairing(input);
    });
  }

  els.connectionModal.addEventListener('click', (e) => { if (e.target === els.connectionModal) closeConnectionModal(); });
  els.connectionCloseBtn.addEventListener('click', closeConnectionModal);
  els.connectionTokenBtn.addEventListener('click', () => openTokenModal(els.connectionTokenBtn));
  els.connectionRefreshBtn.addEventListener('click', () => {
    closeConnectionModal();
    reconnect();
  });

  // Mobile Push modal & Service Worker listeners
  if (els.pushBtn) els.pushBtn.addEventListener('click', openPushModal);
  if (els.pushModal) els.pushModal.addEventListener('click', (e) => { if (e.target === els.pushModal) closePushModal(); });
  if (els.pushCloseBtn) els.pushCloseBtn.addEventListener('click', closePushModal);
  if (els.pushEnableBtn) els.pushEnableBtn.addEventListener('click', enableMobilePush);
  if (els.pushDisableBtn) els.pushDisableBtn.addEventListener('click', disableMobilePush);
  if (els.pushTestBtn) els.pushTestBtn.addEventListener('click', sendTestMobilePush);

  if (navigator.serviceWorker) {
    navigator.serviceWorker.addEventListener('message', (event) => {
      const msg = event && event.data;
      if (msg?.type !== 'dockyard_open_workstream') return;
      const id = Continuity.workstreamId(msg.workstreamId);
      if (!id) return;
      const hash = '#task/' + id;
      if (window.location.hash !== hash) history.pushState(null, '', hash);
      followTaskLink(hash);
    });
  }

  // Quick Prompts event listeners
  if (els.promptsSheetBtn) els.promptsSheetBtn.addEventListener('click', () => openPromptsSheet(false));
  if (els.promptsOverlay) els.promptsOverlay.addEventListener('click', closePromptsSheet);
  if (els.promptsCloseBtn) els.promptsCloseBtn.addEventListener('click', closePromptsSheet);
  if (els.promptsAddBtn) els.promptsAddBtn.addEventListener('click', () => openPromptEditor(null));
  if (els.promptEditorBackBtn) els.promptEditorBackBtn.addEventListener('click', showPromptsListView);
  if (els.promptsEditorView) els.promptsEditorView.addEventListener('submit', handlePromptFormSubmit);
  if (els.promptDeleteBtn) els.promptDeleteBtn.addEventListener('click', handleDeletePrompt);
  if (els.promptMoveUpBtn) els.promptMoveUpBtn.addEventListener('click', () => handleMovePrompt(-1));
  if (els.promptMoveDownBtn) els.promptMoveDownBtn.addEventListener('click', () => handleMovePrompt(1));
  if (els.promptsResetBtn) els.promptsResetBtn.addEventListener('click', handleResetQuickPrompts);

  // Keep the browser's own keyboard commands and IME composition intact.
  document.addEventListener('keydown', (event) => {
    if (event.defaultPrevented || event.isComposing || event.altKey || event.ctrlKey || event.metaKey) return;
    if (event.key === 'Tab' && activeLayer) return containTab(event);
    if (event.target.matches?.('[role="tab"]')) moveTabFocus(event);
    if (event.key === 'Escape') {
      if (closeAnyOpenModal()) return;
      if (state.isPromptsSheetOpen) {
        closePromptsSheet();
        return;
      }
      if (!els.terminalSettings.hidden) {
        setTerminalSettingsOpen(false);
        els.terminalSettingsBtn.focus();
        return;
      }
      if (els.sidebarDrawer.classList.contains('open')) {
        closeSidebar();
      }
    }
  });

  // Browser back/forward hash sync
  window.addEventListener('hashchange', () => {
    followTaskLink(window.location.hash, history.state);
  });

  // iOS pans the visual viewport to reveal a focused field while keeping the
  // layout viewport full-height. Fit the entire shell to the visible area.
  // Leave native pinch zoom and panning alone.
  const viewport = window.visualViewport;
  if (viewport) {
    let frame;
    const fitViewport = () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => {
        if (viewport.scale !== 1) return;
        // Standalone iOS reports the keyboard-reduced innerHeight as well
        // as visualViewport.height. The root keeps its layout height.
        const keyboard = document.documentElement.clientHeight - viewport.height > 100;
        els.app.classList.toggle('keyboard-visible', keyboard);
        els.app.classList.toggle('compact-keyboard', keyboard && viewport.width >= 640 && viewport.height < 180);
        els.app.style.height = keyboard ? viewport.height + 'px' : '';
        els.app.style.top = keyboard ? viewport.offsetTop + 'px' : '';
      });
    };
    viewport.addEventListener('resize', fitViewport);
    viewport.addEventListener('scroll', fitViewport);
    window.addEventListener('resize', fitViewport);
    window.addEventListener('pageshow', fitViewport);
    fitViewport();
  }

  // Network & visibility lifecycle
  window.addEventListener('offline', () => {
    networkOffline = true;
    cancelStatusRequest();
    disconnectSocket();
    if (state.wsState !== 'unauthorized') showOffline();
  });

  function resumeConnection() {
    if (navigator.onLine) networkOffline = false;
    if (networkOffline || state.wsState === 'unauthorized' || document.visibilityState !== 'visible') return;
    // Safari can keep a suspended socket marked OPEN and leave a poll pending.
    if (!hasFreshStatus()) {
      cancelStatusRequest();
      disconnectSocket();
      renderConnectionUI();
    }
    fetchStatusSilently();
  }

  window.addEventListener('online', () => {
    networkOffline = false;
    resumeConnection();
  });
  window.addEventListener('pageshow', event => { if (event.persisted) resumeConnection(); });

  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      cancelDictation();
      cancelQueuedKeys();
      cancelStatusRequest();
      if (state.hasSnapshot) continuity.rememberConfirmation(state.lastConfirmedAt, true);
    }
    if (document.visibilityState === 'visible') {
      resumeConnection();
      if (state.connected) refreshLocalPushSubscription();
      if (state.view === 'task' && state.selectedWorkstreamId) {
        fetchWorkstreamActivity(state.selectedWorkstreamId);
        if (state.taskTab === 'terminal') fetchCurrentTerminal();
      } else {
        fetchWaitingPreviews();
      }
    }
  });

  window.addEventListener('focus', () => {
    fetchStatusSilently();
    if (state.view === 'task' && state.selectedWorkstreamId) {
      fetchWorkstreamActivity(state.selectedWorkstreamId);
    }
  });

  // Poll the visible pane and refresh approval prompts while an agent waits.
  setInterval(() => {
    if (document.visibilityState === 'visible' && state.view === 'task' && state.taskTab === 'terminal' && state.selectedWorkstreamId) {
      fetchCurrentTerminal();
    }
  }, 900);

  setInterval(() => {
    if (document.visibilityState !== 'visible') return;
    if (state.view === 'task' && state.selectedWorkstreamId) {
      const ws = findWorkstream(state.selectedWorkstreamId)?.workstream;
      if (state.taskTab === 'overview' || (ws?.agentState === 'waiting' && !ws.capabilities?.supportsLivePermissionControl)) {
        fetchWorkstreamActivity(state.selectedWorkstreamId);
      }
    } else if (state.view === 'home') {
      fetchWaitingPreviews();
    }
  }, 2500);

  setInterval(() => {
    if (document.visibilityState === 'visible' && !hasLiveSnapshots(lastSocketSnapshotAt)) {
      fetchStatusSilently();
    }
  }, 2000);

  // Fresh snapshots already render all labels. Only age them on a quiet link.
  setInterval(() => {
    if (document.visibilityState === 'visible' && !hasLiveSnapshots(lastSocketSnapshotAt)) {
      renderConnectionUI();
      if (state.view === 'home') {
        renderHomeInbox();
      } else if (state.view === 'task') {
        renderTaskOverview();
      }
    }
  }, 5000);

  // Boot
  updateTerminalViewMode();
  renderQuickPromptsStrip();
  renderPushHeaderIndicator();
  renderConnectionUI();
  fetchStatusSilently();
})(typeof window !== 'undefined' ? window : globalThis);
