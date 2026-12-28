# Agent Browser on Mobile Companion

Open one **Agent Browser** in the workstream on the Mac. Keep its original
Chromium tab selected on the workstream’s local site. On a paired phone, open
the task and tap **Browser**. **Refresh** requests another viewport screenshot.
The image can contain sensitive page content. The regular **Browser** (WKWebView),
other tabs, the Mac desktop and camera are never capture sources.

The phone marks the image old after 15 seconds or a disconnect and removes it
at 30 seconds. Leaving the view, backgrounding the phone or losing authorization
clears the image and history immediately. After reconnecting, tap **Refresh**.
There is no background polling or persistent frame cache.

## Capture contract

`GET /api/workstreams/:id/browser-preview` uses Companion authentication and
requires `X-Dockyard-Preview: 1`. The response is private and uncached. A frame
contains `source: agentChromium`, `workstreamId`, `port`, ISO 8601 `capturedAt`
and `expiresAt`, a base64 `jpeg` and up to six navigation types, newest first.
The types come from the tab’s back history. They exclude forward entries and
stop at a different site or port. URLs, titles, logs and debugger handles stay
off the wire. An unavailable source returns a reason without image data.

One capture can run at a time across paired devices. Starts are at least
three seconds apart (HTTP 429 with `Retry-After`). The Mac allows six seconds
and the phone eight. The image is capped at 1440 pixels on its longest side
and 384 KiB before base64 encoding.

## Session identity and #294

`BrowserBridge.agentBrowserSource` checks the live workstream and dedicated
surface. `AgentBrowserSource.resolve()` matches the marked foreground client’s
TTY and start time to Terminal Browser’s read-only instance registry. The
adapter targets the packaged 0.11.1 layout. Missing or incompatible metadata,
an ambiguous session or a changed tab makes the preview unavailable. Running
the CLI’s global listing can invoke setup and inspect unrelated tabs.

`AgentBrowserTarget` is a Mac-only identity. `AgentBrowserCapture.read` uses
the existing loopback debugger for that target with `Page.getNavigationHistory`
and `Page.captureScreenshot` only. The server rechecks the target, surface and
authorization before release. A future handoff can reuse this resolution and
comparison behind a separate, explicitly authorized operation. Viewing a frame
grants no control and exposes no selector for clients to retarget.
