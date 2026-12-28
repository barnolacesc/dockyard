# Mobile Companion quality checks

Use the isolated fixture only. It embeds the web client with 24 synthetic workstreams and 150 terminal lines. It replaces storage, HTTP and WebSocket in memory, disables speech and notification APIs, and blocks outgoing connections with CSP. It never reads request bodies. Keep real links, tokens, drafts and project data out of this lab.

## Run the checks

Run from the worktree root with the Playwright and WebKit artifacts prepared as in the `companion-web` CI job. Set `PLAYWRIGHT_BROWSERS_PATH` only if the artifacts use a custom path. A skipped browser test is unverified. These examples use the optional local resource queue on a shared Mac. If the wrapper is absent, run the commands beginning with `node` directly.

```sh
export NODE_PATH="$PWD/build/companion-tests/node_modules"
~/.local/bin/mac-torn --small -- node --test --test-concurrency=1 scripts/test_companion_web.js
~/.local/bin/mac-torn --serial -- node --test --test-concurrency=1 --test-name-pattern='^#296 ' scripts/test_companion_mobile.js
~/.local/bin/mac-torn --serial -- node --test --test-concurrency=1 scripts/test_companion_mobile.js
~/.local/bin/mac-torn -- node scripts/measure_companion_mobile.js 5 --compare-main
```

The last command runs one page at a time. It alternates local `main` (read with `git show`) and the worktree in fresh contexts. Omit `--compare-main` for the worktree alone. The default engine is WebKit. Set `COMPANION_BROWSER=chromium` for a second engine.

## Measurements

Each synthetic API response waits one round trip plus its UTF-8 transfer time. The same three profiles run at 320×568, 393×852 and 430×932 CSS pixels with touch and reduced motion.

| Profile | Round trip | Download |
| --- | ---: | ---: |
| `wifi` | 20 ms | 20 Mbit/s |
| `cellular` | 120 ms | 4 Mbit/s |
| `degraded` | 600 ms | 0.75 Mbit/s |

- `firstUsefulMs` runs from navigation start to the first visible, enabled inbox card. A loading message or an open socket cannot end it.
- `replyMs` runs from the Send click to the visible delivery checkmark after the fixture acknowledges the reply. It excludes typing and agent execution.

Both endpoints use two animation frames to allow a paint. They approximate visible feedback. Record min, median and max per build, profile, viewport and engine with the sample count. Compare like for like. The fixture inlines assets, delays API responses only and omits DNS, TLS, packet loss, contention, proxy setup, tmux and Mac processing. Browser emulation cannot establish handset CPU cost, physical display timing, software keyboard behavior or VoiceOver speech.

## Physical iPhone

Generate self-contained pages and serve **only** the generated directory from a dedicated, private, log-free static origin without a service worker. Never serve the repository or use a Companion origin.

```sh
mkdir -p build/companion-lab
for profile in wifi cellular degraded; do
  node scripts/measure_companion_mobile.js --html "$profile" en > "build/companion-lab/$profile.html"
  node scripts/measure_companion_mobile.js --html "$profile" ca > "build/companion-lab/$profile-ca.html"
done
```

1. In Safari, use a small and a current large iPhone if available. Load a fresh page for each run. Wait for cards, tap the first one, wait for terminal lines, type `ok` and tap Send. Read the two numbers on screen. Repeat five times per profile in the foreground. Discard interrupted runs. Keep only device model, iOS version, build, profile, locale and aggregate timings. Add `--main` after the language to generate the baseline page separately.
2. Open a fresh URL ending in `#manual` for untimed checks in both languages. With VoiceOver, confirm the dialog name, code label and instructions, then try three digits and Pair. Hear the error once. Explore Connection help and use six dummy digits to pair. Swipes must stay inside the top dialog and return to the opener on dismissal.
3. With a hardware keyboard, try Tab, Shift+Tab and Escape in the drawer and nested dialogs. Check Left, Right, Home and End on tabs. With Reduce Motion on, check that panels, press effects and the sending indicator stay still. Pinch to 200%, pan, rotate and type one-handed. Check safe areas, scrolling and access to Send, Retry and Close.
4. With the fixture loaded and a draft in progress, go offline on the test phone. Confirm that the last state is marked offline, the draft remains and Send offers Retry. Restore connectivity and confirm that only a deliberate Retry delivers it. Note if Safari does not signal the network change. The automated test dispatches the events explicitly.

Use the VoiceOver rotor to visit headings in the inbox. Each section should
announce its name and count together, such as “Working 12” or “Treballant 12”.
Open a task and confirm that the first-level heading includes both the task and
project names. Swiping forward should skip redundant fragments of the same
heading. Check that the adjacent buttons still have their own names and actions.

Report pending runs as unmeasured. Keep device results separate from browser results.
