# Mobile Companion quality checks

Use the isolated fixture for browser checks and device timings. It embeds the web client with 24 synthetic workstreams and 150 terminal lines. It replaces storage, HTTP and WebSocket in memory, disables speech and notification APIs, and blocks outgoing connections with CSP. It never reads request bodies. Keep real links, tokens, drafts and project data out of this lab. The [paired Home Screen checks](#paired-home-screen-checks) require a separate test environment.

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

The default matrix covers every viewport and profile in English. Use `--language ca` for Catalan. To keep a shared Mac available between short batches, filter the matrix to one combination.

```sh
~/.local/bin/mac-torn --estimate-mib 960 -- node scripts/measure_companion_mobile.js 5 --language ca --viewport 393x852 --profile wifi
```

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

Generate a fresh kit from a checkout with clean web and localization files. The command prints a private directory under `build/`. It starts no server. Serve **only** that directory from a dedicated, private, log-free static origin without a service worker. Never serve the repository or use a Companion origin.

```sh
node scripts/companion_mobile_lab.js
```

### Device timings with synthetic profiles

Open `index.html` in English or `index-ca.html` in Catalan. Use a fresh worksheet for each device, viewport, build, language and launch method. Test small and large iPhones when available. Start with Safari. Check the Home Screen experience separately. Each profile simulates API latency, even if the device is on Wi-Fi. Record actual network conditions separately.

1. Tap **New run**. Keep the new page in the foreground. Tap the first card, wait for terminal lines, type `ok` and tap Send.
2. Record the viewport shown with the results. Enter both times in the matching row on the worksheet. Discard interrupted runs. If Safari discards a tab, start a fresh set.
3. Repeat five times for each profile. The worksheet shows minimum, median and maximum in milliseconds after five complete rows. Keep only the aggregates. It never submits the numbers or saves them to browser storage. Record the results before closing or reloading it.

To generate one baseline page from local `main` separately, use `node scripts/measure_companion_mobile.js --html wifi en --main`. Keep that output separate from the kit under test.

### Untimed device checks

1. Open **Manual checks** (`#manual`) in both languages. With VoiceOver, confirm the dialog name, code label and instructions. Try three invented digits and Pair. Hear the error once. Explore Connection help and use six invented digits to pair. Swipes must stay inside the top dialog and return to the opener on dismissal.
2. Open **Try an expired code** (`#expired`). The fixture rejects the first six-digit attempt without reading the code. Verify the localized error, then retry with six dummy digits. This simulates the server response entirely on the phone.
3. With a hardware keyboard, try Tab, Shift+Tab and Escape in the drawer and nested dialogs. Verify that focus cannot enter a closed drawer. Check Left, Right, Home and End on tabs. With Reduce Motion on, check that panels, press effects and the sending indicator stay still. Pinch to 200%, pan, rotate and type one-handed. Scroll the terminal, then show and dismiss the keyboard. Check the header, safe areas and access to Send, Retry and Close.
4. Open a fresh manual fixture, pair with invented digits and tap the first card. Check the last terminal line for **Replies received · 0** or **Respostes rebudes · 0**. Start a draft and go offline on the test phone. Confirm that the last state is marked offline, the draft remains and Send offers Retry. Restore connectivity. Check that the counter stays at zero until you tap Retry once, then stays at one. Note if Safari does not signal the network change. The automated test dispatches the events explicitly.

Use the VoiceOver rotor to visit headings in the inbox. Each section should
announce its name and count together, such as “Working 12” or “Treballant 12”.
Open a task and confirm that the first-level heading includes both the task and
project names. Swiping forward should skip redundant fragments of the same
heading. Check that the adjacent buttons still have their own names and actions.

### Paired Home Screen checks

The static kit disables notifications and replaces network calls. Use a separately authorized test Mac, a trusted private HTTPS origin and a paired test workstream for these checks. Follow [iPhone notifications](../README.md#iphone-notifications). Keep real workstreams, credentials and other subscribers out of the test. Leave a row pending if a prerequisite is missing.

1. Verify English and Catalan connection help. On the test setup, check recovery after changing the **Custom Base URL**. Confirm that the new address works in Safari and from the Home Screen. Check both HTTP requests and live updates. Record only the outcome.
2. Test while the Home Screen app is open on a different task and again with the app closed. Keep Dockyard running and the test agent unfocused on the Mac. If the agent has focus, alerts pause until the Mac has been idle for 45 seconds.
3. For each state, have the test agent request approval and, in a separate turn, report an error. Tap each alert. Confirm that the correct task opens. Close a disposable test workstream after an alert arrives, then tap it. Expect a closed-task message and the inbox.
4. Verify that ordinary completion, terminal activity and a muted task produce no phone alert. Restore the test settings when finished. **Send Test** checks basic delivery. Use task alerts to verify routing.

### Evidence for #296

Report browser emulation, on-device synthetic profiles and real network observations separately. Include the model, OS, locale, build, viewport, launch method and conditions for each set. Keep task names, transcripts, codes, tokens and private addresses out of the report.

| Synthetic profile | Valid runs | First content, min/median/max (ms) | Confirmed reply, min/median/max (ms) |
| --- | ---: | --- | --- |
| Wi-Fi | 0/5 | Unmeasured | Unmeasured |
| Cellular | 0/5 | Unmeasured | Unmeasured |
| Degraded | 0/5 | Unmeasured | Unmeasured |

Record pass, fail or pending for each untimed check, including both Home Screen states. Describe any reproducible failure using synthetic steps. List all untested device and language combinations explicitly.
