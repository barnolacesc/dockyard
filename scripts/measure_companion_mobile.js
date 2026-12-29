#!/usr/bin/env node
// Usage and the physical iPhone procedure are in docs/companion-mobile-qa.md.
'use strict';

const { parseArgs } = require('node:util');
const { fixtureHTML, profiles } = require('./companion_fixture');

const viewports = [[320, 568], [393, 852], [430, 932]];

function measurementOptions(args) {
  const { values, positionals } = parseArgs({ args, allowPositionals: true, options: {
    'compare-main': { type: 'boolean', default: false },
    language: { type: 'string', default: 'en' },
    viewport: { type: 'string' },
    profile: { type: 'string' }
  } });
  const count = Number(positionals[0] ?? 5);
  if (positionals.length > 1 || !Number.isSafeInteger(count) || count < 1) throw new Error('Expected a positive run count');
  if (!['en', 'ca'].includes(values.language)) throw new Error('Expected en or ca');
  const sizes = viewports.filter(size => values.viewport === undefined || size.join('x') === values.viewport);
  if (!sizes.length) throw new Error('Expected 320x568, 393x852 or 430x932');
  const names = Object.keys(profiles).filter(name => values.profile === undefined || values.profile === name);
  if (!names.length) throw new Error('Expected wifi, cellular or degraded');
  return { count, compare: values['compare-main'], language: values.language, sizes, names };
}

function summary(values) {
  const sorted = [...values].sort((a, b) => a - b);
  const n = sorted.length;
  const median = (sorted[Math.floor((n - 1) / 2)] + sorted[Math.floor(n / 2)]) / 2;
  return { min: sorted[0], median, max: sorted[n - 1] };
}

async function sample(browser, device, viewport, html) {
  const url = 'https://companion.test/';
  const page = await browser.newPage({ ...device, viewport, serviceWorkers: 'block', reducedMotion: 'reduce' });
  try {
    page.setDefaultTimeout(15000);
    await page.routeWebSocket('**/*', socket => socket.close());
    await page.route('**/*', route => route.request().url() === url
      ? route.fulfill({ contentType: 'text/html; charset=utf-8', body: html })
      : route.abort());
    await page.goto(url);
    await page.waitForFunction(() => window.companionTimings?.firstUsefulMs > 0);
    await page.locator('.inbox-card').first().tap();
    await page.waitForSelector('.term-line');
    await page.fill('#prompt-input', 'ok');
    await page.tap('#send-btn');
    await page.waitForFunction(() => window.companionTimings?.replyMs > 0);
    const result = await page.evaluate(() => window.companionTimings);
    if (result.invalid) throw new Error('Sample lost foreground visibility');
    return result;
  } finally {
    await page.close();
  }
}

async function run(args) {
  const { count, compare, language, sizes, names } = measurementOptions(args);
  const playwright = require('playwright');
  const engine = process.env.COMPANION_BROWSER || 'webkit';
  if (!['webkit', 'chromium'].includes(engine)) throw new Error('Expected webkit or chromium');
  const browser = await playwright[engine].launch();
  try {
    for (const [width, height] of sizes) {
      for (const name of names) {
        const builds = compare ? ['main', 'worktree'] : ['worktree'];
        const fixtures = new Map(builds.map(build => [build, fixtureHTML(name, language, build === 'main')]));
        const samples = new Map(builds.map(build => [build, []]));
        for (let i = 0; i < count; i++) {
          // Alternate order so that one build does not always start first.
          for (const build of builds) {
            samples.get(build).push(await sample(browser, playwright.devices['iPhone 15'], { width, height }, fixtures.get(build)));
          }
          builds.reverse();
        }
        for (const [build, results] of samples) {
          console.log(JSON.stringify({
            build, engine, language, viewport: width + 'x' + height, profile: name, ...profiles[name], count,
            firstUsefulMs: summary(results.map(result => result.firstUsefulMs)),
            replyMs: summary(results.map(result => result.replyMs))
          }));
        }
      }
    }
  } finally {
    await browser.close();
  }
}

if (require.main === module) {
  if (process.argv[2] === '--html') {
    process.stdout.write(fixtureHTML(process.argv[3], process.argv[4], process.argv[5] === '--main'));
  } else {
    run(process.argv.slice(2)).catch(error => {
      console.error(error.message);
      process.exitCode = 1;
    });
  }
}

module.exports = { summary, measurementOptions };
