// Self-contained Companion lab for both Playwright and a physical phone.
// The generated page is a test artifact. None of this runs in the shipped app.
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const root = path.resolve(__dirname, '..');

const profiles = {
  wifi: { rttMs: 20, downMbps: 20 },
  cellular: { rttMs: 120, downMbps: 4 },
  degraded: { rttMs: 600, downMbps: 0.75 }
};

function syntheticStatus() {
  const id = n => '11111111-2222-4333-a444-' + String(n).padStart(12, '0');
  return {
    type: 'snapshot',
    host: { name: 'Fixture', tmuxInstalled: true, tmuxEnabled: true },
    projects: Array.from({ length: 3 }, (_, p) => ({
      id: id(100 + p), name: 'Project ' + p,
      workstreams: Array.from({ length: 8 }, (_, w) => ({
        id: id(8 * p + w), name: 'Task ' + p + '-' + w, codingCLI: 'codex',
        tmuxActive: w !== 7, agentState: w === 7 ? 'offline' : w === 0 ? 'waiting' : w < 5 ? 'working' : 'idle',
        agentStateUpdatedAt: new Date(Date.UTC(2026, 0, 1, 0, w)).toISOString()
      }))
    }))
  };
}

function sourceFile(file, fromMain) {
  if (fromMain) return execFileSync('git', ['show', 'main:' + file], { cwd: root, encoding: 'utf8' });
  return fs.readFileSync(path.join(root, file), 'utf8');
}

function mobileStrings(language, fromMain = false) {
  if (language === 'en') return {};
  if (language !== 'ca') throw new Error('Expected en or ca');
  const source = sourceFile('Localization/ca.lproj/MobileCompanion.strings', fromMain);
  return Object.fromEntries(source.split('\n').filter(line => line.startsWith('"')).map(line => {
    const [, key, value] = line.match(/^("(?:[^"\\]|\\.)*") = (".*");$/);
    return [JSON.parse(key), JSON.parse(value)];
  }));
}

// Serialized into the fixture before app.js. Never inspect a request body,
// forward a request, access device storage or subscribe to any OS service.
function installFixture(profile, status, strings) {
  const manual = location.hash === '#manual';
  let paired = !manual;
  for (const name of ['localStorage', 'sessionStorage']) {
    const memory = new Map();
    Object.defineProperty(window, name, { value: {
      getItem: key => memory.get(key) ?? null,
      setItem: (key, value) => memory.set(key, String(value)),
      removeItem: key => memory.delete(key)
    } });
  }
  for (const name of ['SpeechRecognition', 'webkitSpeechRecognition', 'Notification']) {
    Object.defineProperty(window, name, { value: undefined });
  }
  Object.defineProperty(navigator, 'serviceWorker', { value: undefined });
  window.WebSocket = class { close() {} };
  if (strings) window.DOCKYARD_STRINGS = strings;

  const output = Array.from({ length: 150 }, (_, n) => 'Line ' + n + ' · ' + 'x'.repeat(64)).join('\n');
  window.fetch = async (url, options = {}) => {
    const endpoint = new URL(url, location.origin).pathname;
    let response, code = 200;
    if (endpoint === '/api/pair') {
      paired = true;
      response = { ok: true, token: 'fixture' };
    } else if (endpoint === '/api/status') {
      if (!paired) code = 401;
      response = paired ? status : {};
    } else if (endpoint.endsWith('/activity')) response = { tmuxActive: true, lines: ['Ready'] };
    else if (endpoint.endsWith('/terminal')) response = output;
    else if (endpoint.endsWith('/input') && options.method === 'POST') response = { delivered: true };
    else return new Response(null, { status: 404 });

    const body = typeof response === 'string' ? response : JSON.stringify(response);
    const bytes = new TextEncoder().encode(body).length;
    const delay = profile.rttMs + Math.ceil(8 * bytes / (profile.downMbps * 1000));
    await new Promise(resolve => setTimeout(resolve, delay));
    options.signal?.throwIfAborted();
    return new Response(body, { status: code });
  };

  if (manual) return;
  const timings = window.companionTimings = {};
  let sendingAt, measuringInbox = false, measuringReply = false;
  const afterFrame = fn => requestAnimationFrame(() => requestAnimationFrame(fn));
  const visible = node => {
    if (!node || node.closest('[hidden], [inert]')) return false;
    const box = node.getBoundingClientRect();
    const top = window.visualViewport?.offsetTop || 0;
    const height = window.visualViewport?.height || innerHeight;
    return box.width > 0 && box.height > 0 && box.top < top + height && box.bottom > top;
  };
  // Capture the DOM action, excluding human reading, typing and driver time.
  document.addEventListener('click', event => {
    if (sendingAt === undefined && event.target.closest('#send-btn') && !document.querySelector('#send-btn').disabled) {
      sendingAt = performance.now();
    }
  }, true);
  const observer = new MutationObserver(() => {
    if (!measuringInbox) {
      const card = document.querySelector('.inbox-card');
      if (!visible(card) || card.disabled) return;
      measuringInbox = true;
      afterFrame(() => {
        if (visible(document.querySelector('.inbox-card:enabled'))) timings.firstUsefulMs = Math.round(performance.now());
        else measuringInbox = false;
      });
    }
    if (sendingAt === undefined || measuringReply) return;
    const delivered = document.querySelector('#send-btn.delivered[aria-busy="false"]');
    if (!visible(delivered)) return;
    measuringReply = true;
    afterFrame(() => {
      if (!visible(delivered) || !delivered.classList.contains('delivered')) return;
      timings.replyMs = Math.round(performance.now() - sendingAt);
      observer.disconnect();
      const result = document.createElement('pre');
      result.style.cssText = 'position:fixed;inset:0;padding:24px;z-index:200;background:#11141c';
      result.textContent = JSON.stringify(timings, null, 2);
      document.body.append(result);
    });
  });
  observer.observe(document.getElementById('app'), { childList: true, attributes: true, subtree: true });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && timings.replyMs === undefined) {
      observer.disconnect();
      timings.invalid = true;
    }
  });
}

function fixtureHTML(name, language = 'en', fromMain = false) {
  if (!Object.hasOwn(profiles, name)) throw new Error('Expected wifi, cellular or degraded');
  if (!['en', 'ca'].includes(language)) throw new Error('Expected en or ca');
  const read = file => sourceFile('Resources/Web/' + file, fromMain);
  const args = [profiles[name], syntheticStatus(), language === 'ca' ? mobileStrings(language, fromMain) : null];
  const setup = '(' + installFixture.toString() + ')(...' + JSON.stringify(args).replaceAll('<', '\\u003c') + ');';
  const html = read('index.html');
  // Bundle the exact scripts and styles used by each revision in document order.
  // Limit reads to flat, local web assets even when comparing a different revision.
  const scripts = [...html.matchAll(/<script\b[^>]*\bsrc="\/([\w-]+\.js)(?:\?[^"]*)?"/g)].map(match => read(match[1]));
  const styles = [...html.matchAll(/<link\b[^>]*\bhref="\/([\w-]+\.css)(?:\?[^"]*)?"/g)].map(match => read(match[1]));
  if (!scripts.length || !styles.length) throw new Error('Missing local Companion resources');
  const script = [setup, ...scripts].join(';\n').replace(/<\/script/gi, '<\\/script');
  const policy = "default-src 'none'; connect-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; form-action 'none'; base-uri 'none'";
  return html
    .replace('<html lang="en">', '<html lang="' + language + '">')
    .replace('<head>', '<head><meta http-equiv="Content-Security-Policy" content="' + policy + '">')
    .replace(/^\s*<(?:link\b[^>]*|script\b[^>]*><\/script)>/gm, '')
    .replace('</head>', () => '<style>' + styles.join('\n') + '</style></head>')
    .replace('</body>', () => '<script>' + script + '</script></body>');
}

module.exports = { profiles, syntheticStatus, mobileStrings, fixtureHTML };
