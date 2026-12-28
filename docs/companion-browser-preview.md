# Agent Browser on Mobile Companion

Open one **Agent Browser** in the workstream on the Mac. Keep its original
Chromium tab selected on the workstream’s local site. On a paired phone, open
the task and tap **Browser**. **Refresh** requests another viewport screenshot.
The image can contain sensitive page content. The regular **Browser** (WKWebView),
other tabs, the Mac desktop and camera are never capture sources.

The phone marks the image old after 15 seconds or a disconnect and removes it
at 30 seconds. Leaving the view, backgrounding the phone or losing authorization
clears the image and history immediately. After reconnecting, tap **Refresh**.
There is no background capture or persistent frame cache.

## Temporary phone control

The agent starts in control. With a fresh screenshot, tap **Request control**.
Compare the six characters on the phone and Mac, check the project, workstream
and port, then choose **Allow control** or **Deny** in Dockyard on the Mac.
The agent keeps control until approval. Only the requesting phone can act.

1. After approval, tap **Refresh**. Each new screenshot permits at most one action.
2. Choose **Scroll up** or **Scroll down** for a short scroll. To tap, choose
   **Choose a point** and touch a disclosure or an explicit non-submit button
   directly. Links, text entry, submissions, embedded frames and unverified
   viewport geometry are unsupported. Dynamic pages may require a new screenshot.
3. Use **Return to agent** on either device at any time. The same browser tab
   stays open. The Mac also takes back control after 20 actions or two minutes.

Dockyard blocks its own keyboard, pointer, paste and programmatic input to the
leased surface. An independent tool connected directly to Chromium can still
act. A local page can run its own handlers in response to a gesture. Use this
only on a trusted local site. Changing the document or losing verification
ends control. After a lost acknowledgement, check the page before trying again.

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

## Session identity

`BrowserBridge.agentBrowserSource` checks the live workstream and dedicated
surface. `AgentBrowserSource.resolve()` matches the marked foreground client’s
TTY and start time to Terminal Browser’s read-only instance registry. The
adapter targets the packaged 0.11.1 layout. Missing or incompatible metadata,
an ambiguous session or a changed tab makes the preview unavailable. Running
the CLI’s global listing can invoke setup and inspect unrelated tabs.

`AgentBrowserTarget` is a Mac-only identity. `AgentBrowserCapture.read` uses
the existing loopback debugger for that target with `Page.getNavigationHistory`
and `Page.captureScreenshot` only. The server rechecks the target, surface and
authorization before release. Viewing a frame grants no control and exposes
no selector for clients to retarget.

## Control contract

An authenticated preview with the additional `X-Dockyard-Control: 1` header
may return an opaque frame receipt, its remaining lifetime and the current
phase in response headers. The preview body is unchanged. The Mac keeps a
digest of the original JPEG, dimensions, history entry and verified target in
memory. It discards stale receipts, including captures begun before approval
or a previous action. The phone must refresh within each new turn.

`POST /api/workstreams/:id/browser-control` requires a bearer credential,
the same custom header, a matching Origin and a JSON body up to 1 KiB. Preserve
Host and Origin through HTTPS proxies or configure the public HTTPS base URL.
The supported actions are `request`, `status`, `scrollUp`, `scrollDown`, `tap`
and `handBack`. Only the request response returns the server-issued client
secret. Subsequent requests carry it in `X-Dockyard-Browser-Client`. The client
keeps it in memory. Observers receive no command or secret.

The Mac binds each receipt to one session, authorization generation and
single-use command sequence for at most 15 seconds. Before dispatch it checks
the current document, exact screenshot bytes, 1× or 2× CSS viewport, hit
target, native session, authorization and lease again. Hand-back echoes the
current command. Stale or conflicting actions return HTTP 409. No endpoint
accepts a Mac decision, raw CDP, script, URL, keystroke or tab selector.

While a handoff is visible the phone checks status every two seconds.
An unanswered request expires after 30 seconds. Leaving the view attempts
immediate hand-back. Twelve seconds without contact, a credential change,
sleep, server stop or a replaced surface invalidates the lease. A fresh request
and Mac approval are required to resume.

## Checking a handoff locally

Use an isolated workstream with a trusted local preview. Give its start script
a page with a disclosure and enough height to scroll. This example needs no
JavaScript or external resources.

```html
<!doctype html>
<meta name="viewport" content="width=device-width">
<style>body { min-height: 180vh } summary { padding: 2rem }</style>
<details><summary>Test task</summary><p>Opened</p></details>
```

1. Open that page in the workstream’s Agent Browser. On the phone, type a
   draft in the same task and switch to **Browser**. Check the source and port.
2. Request control. With a long workstream name, narrow the Mac window and
   check that every digit of the port, the six-character code and both actions
   remain visible. Confirm the agent still has control and phone input is
   unavailable until the matching request is approved on the Mac.
3. After approval, refresh and tap the disclosure using **Choose a point**.
   One action should be consumed. Refresh again and check that **Opened** is
   visible in the original tab. This catches failures where Chromium accepts
   a connection but exits during the gesture.
4. Scroll down once and check that another action requires a fresh image.
   Return control. Check the owner on both devices, the original tab on the Mac
   and the unsent draft in the phone’s **Terminal** view.
