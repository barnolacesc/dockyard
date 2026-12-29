#!/usr/bin/env node
// Generates a private static iPhone lab. Nothing here is bundled with Dockyard.
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { fixtureHTML, profiles } = require('./companion_fixture');
const { summary } = require('./measure_companion_mobile');

const runs = 5;

// Embedded in the worksheet. The only state is the numbers on this page.
// Never read the tested page, use browser storage or post results anywhere.
function installWorksheet(summarize) {
  const ca = document.documentElement.lang === 'ca';
  document.getElementById('viewport').textContent =
    document.documentElement.clientWidth + ' × ' + document.documentElement.clientHeight + ' CSS px';
  for (const section of document.querySelectorAll('section[data-profile]')) {
    const rows = [...section.querySelectorAll('tr[data-row]')];
    const output = section.querySelector('output');
    const min = Number(section.dataset.min);
    function refresh() {
      const pairs = [];
      let invalid = false;
      for (const row of rows) {
        const times = [...row.querySelectorAll('input')].map(field => {
          const value = Number(field.value);
          const valid = /^\d+$/.test(field.value) && Number.isSafeInteger(value) && value >= min;
          const error = Boolean(field.value) && !valid;
          field.setAttribute('aria-invalid', String(error));
          invalid ||= error;
          return valid ? value : null;
        });
        if (times.every(value => value !== null)) pairs.push(times);
      }

      const lines = [pairs.length + '/' + rows.length];
      if (invalid) {
        lines.push((ca ? 'Introdueix nombres enters a partir de ' : 'Enter whole numbers of at least ') + min + ' ms.');
      }
      if (pairs.length === rows.length) {
        for (const [i, label] of (ca ? ['Contingut', 'Resposta'] : ['Content', 'Reply']).entries()) {
          const { min, median, max } = summarize(pairs.map(pair => pair[i]));
          lines.push(label + ' ' + [min, median, max].join(' / ') + ' ms');
        }
      }
      output.textContent = lines.join('\n');
    }
    section.addEventListener('input', refresh);
    refresh();
  }
}

function worksheetHTML(language, revision) {
  if (!['en', 'ca'].includes(language) || !/^[0-9a-f]{7,40}$/.test(revision)) {
    throw new Error('Expected en or ca and a Git revision');
  }
  const ca = language === 'ca';
  const suffix = ca ? '-ca' : '';
  const t = (en, cat) => ca ? cat : en;
  const labels = [t('Content', 'Contingut'), t('Reply', 'Resposta')];
  const titles = { wifi: 'Wi-Fi', cellular: t('Cellular', 'Xarxa mòbil'), degraded: t('Degraded', 'Connexió degradada') };
  const blank = 'target="_blank" rel="noopener noreferrer"';
  const html = ['<!doctype html>', '<html lang="' + language + '"><head><meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">',
    '<meta name="referrer" content="no-referrer">',
    '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; connect-src \'none\'; script-src \'unsafe-inline\'; style-src \'unsafe-inline\'; form-action \'none\'; base-uri \'none\'">',
    '<title>Dockyard · #296 · ' + language.toUpperCase() + '</title><style>',
    '* {box-sizing:border-box} body {font:1rem/1.48 -apple-system,system-ui,sans-serif;background:#10171e;color:#eef6ff;margin:0;',
    'padding:max(16px,env(safe-area-inset-top)) max(16px,env(safe-area-inset-right)) env(safe-area-inset-bottom) max(16px,env(safe-area-inset-left))}',
    'main {max-width:38rem;margin:auto} h1 {font-size:1.55rem} h2 {font-size:1.25rem;margin:0}',
    'section {border-top:1px solid #728596;margin-top:1rem;padding:1rem 0} p {margin:.5rem 0} li {margin-bottom:.55rem}',
    'a {display:inline-flex;align-items:center;color:#8ce5e1;min-height:44px;padding:.2rem .3rem}',
    'a.run {background:#a2f4ed;color:#102835;font-weight:650;border-radius:.5rem;text-decoration:none;padding:.35rem .65rem}',
    'small {display:block;color:#b9cddd;margin:.35rem 0} table {width:100%;margin-top:.65rem;table-layout:fixed}',
    'th:first-child {width:10%} th {font-size:.875rem;overflow-wrap:anywhere}',
    'input {width:100%;min-height:44px;font:inherit;border:1px solid #839caa;border-radius:6px;padding:.3em .6em;color:inherit;background:#182933}',
    'input[aria-invalid=true] {border:2px solid #ffab95} a:focus-visible,input:focus-visible {outline:3px solid #ffdc72;outline-offset:1px}',
    'output {font-variant-numeric:tabular-nums;display:block;white-space:pre-line;font-weight:620;color:#ace4f9}',
    '</style></head><body><main><header><small>Dockyard · ' + revision + ' · #296 · ' + language.toUpperCase() + '</small>',
    '<h1>' + t('iPhone test sheet', 'Full de proves de l’iPhone') + '</h1>',
    '<a href="index' + (ca ? '' : '-ca') + '.html" ' + blank + ' lang="' + (ca ? 'en' : 'ca') + '">' +
      t('Obre el full en català ↗', 'Open the English sheet ↗') + '</a>',
    '<p>' + t('Synthetic profiles on your device. Use dummy data only. Closing or reloading this page clears the sheet.',
      'Perfils simulats al dispositiu. Fes servir només dades fictícies. En tancar o recarregar la pàgina es perd el full.') + '</p>',
    '<p>' + t('Use a separate sheet per device and language. Note the model, iOS version and test method. This sheet opened at',
      'Fes servir un full per dispositiu i idioma. Anota el model, la versió d’iOS i el mètode de prova. Aquest full s’ha obert a') +
      ' <span id="viewport"></span>.</p>',
    '<ol><li>' + t('Open a fresh run in the foreground. Tap the first card and wait for terminal lines.',
      'Obre una prova nova en primer pla. Toca la primera targeta i espera el text de la terminal.') + '</li>',
    '<li>' + t('Type <b>ok</b> and tap Send. Wait for both numbers. Discard interrupted runs.',
      'Escriu <b>ok</b> i toca Envia. Espera els dos números. Descarta els intents interromputs.') + '</li>',
    '<li>' + t('Return here and enter both times in milliseconds. After five runs keep only the minimum, median and maximum.',
      'Torna al full i anota els dos temps en mil·lisegons. Després de cinc proves conserva només el mínim, la mediana i el màxim.') + '</li></ol></header>'
  ];

  for (const [key, profile] of Object.entries(profiles)) {
    const title = titles[key];
    const url = key + suffix + '.html';
    html.push('<section data-profile="' + key + '" data-min="' + profile.rttMs + '"><h2>' + title + '</h2>',
      '<small>' + profile.rttMs + ' ms RTT · ' + profile.downMbps + ' Mbit/s</small>',
      '<a class="run" href="' + url + '" ' + blank + '>' + t('New run ↗', 'Prova nova ↗') + '</a>',
      '<a href="' + url + '#manual" ' + blank + '>' + t('Manual checks ↗', 'Proves manuals ↗') + '</a>',
      '<table><thead><tr><th scope="col">#</th>',
      ...labels.map(label => '<th scope="col">' + label + ' (ms)</th>'),
      '</tr></thead><tbody>');
    for (let i = 1; i <= runs; i++) {
      html.push('<tr data-row><th scope="row">' + i + '</th>');
      for (const label of labels) {
        html.push('<td><input inputmode="numeric" pattern="[0-9]*" autocomplete="off" maxlength="7" aria-label="' +
          title + ' · ' + i + ' · ' + label + ' (ms)"></td>');
      }
      html.push('</tr>');
    }
    html.push('</tbody></table><small>' + t('Minimum / median / maximum', 'Mínim / mediana / màxim') + '</small>',
      '<output aria-live="polite"></output></section>');
  }
  html.push('<section><h2>' + t('Manual checks', 'Proves manuals') + '</h2><p>',
    t('Use three invented digits, then six. Check VoiceOver, keyboard focus, 200% zoom, reduced motion and a draft through offline recovery.',
      'Fes servir tres dígits ficticis i després sis. Comprova VoiceOver, el focus del teclat, el zoom del 200%, la reducció de moviment i l’esborrany sense connexió.'),
    t('Check real networks and push separately. Alerts are disabled here.',
      'Comprova la xarxa real i les notificacions a part. Aquí les alertes estan desactivades.') + '</p>',
    '<a href="wifi' + suffix + '.html#expired" ' + blank + '>' + t('Try an expired code ↗', 'Prova un codi caducat ↗') + '</a>',
    '<p>' + t('The first six-digit attempt fails and the next succeeds. Never enter real credentials.',
      'El primer intent de sis dígits falla i el següent funciona. No hi introdueixis mai credencials reals.') + '</p>',
    '</section></main><script>(' + installWorksheet.toString() + ')(' + summary.toString() + ')</script></body></html>');
  return html.join('\n');
}

function generateLab() {
  const cwd = path.resolve(__dirname, '..');
  const git = (...args) => execFileSync('git', args, { cwd, encoding: 'utf8' }).trim();
  const revision = git('rev-parse', '--short', 'HEAD');
  const changes = git('status', '--porcelain', '--', 'Resources/Web', 'Localization');
  if (changes) throw new Error('Use a clean web client and localization checkout for a labeled device run.');

  const pages = new Map();
  for (const language of ['en', 'ca']) {
    const suffix = language === 'ca' ? '-ca.html' : '.html';
    pages.set('index' + suffix, worksheetHTML(language, revision));
    for (const name of Object.keys(profiles)) {
      pages.set(name + suffix, fixtureHTML(name, language));
    }
  }

  // Never reuse a directory that might hold logs, app credentials or a service worker.
  const build = path.join(cwd, 'build');
  fs.mkdirSync(build, { recursive: true });
  const dir = fs.mkdtempSync(path.join(build, 'companion-lab-'));
  for (const [file, html] of pages) {
    fs.writeFileSync(path.join(dir, file), html, { flag: 'wx', mode: 0o600 });
  }
  return dir;
}

if (require.main === module) console.log(generateLab());
module.exports = { worksheetHTML };
