// One authenticated request per explicit view or refresh. No background capture
// and no use of the terminal, the inbox snapshot, or persistent browser storage.
(function (scope) {
  'use strict';

  const MAX_BASE64 = 384 * 1024 * 4 / 3;
  const MAX_RESPONSE = MAX_BASE64 + 1024;
  const STALE_MS = 15000;
  const LIFETIME_MS = 30000;
  const COOLDOWN_MS = 3000;
  const TIMEOUT_MS = 8000;
  const KINDS = ['opened', 'link', 'form', 'reload', 'navigation'];

  function parseFrame(data, id, now) {
    const captured = Date.parse(data?.capturedAt);
    const expires = Date.parse(data?.expiresAt);
    if (data?.source !== 'agentChromium' || 'reason' in data || data.workstreamId !== id ||
        typeof data.capturedAt !== 'string' || typeof data.expiresAt !== 'string' ||
        !Number.isInteger(data.port) || data.port < 1 || data.port > 65535 ||
        !Number.isFinite(captured) || !Number.isFinite(expires) ||
        captured > now + 5000 || expires <= now || expires <= captured || expires - captured > LIFETIME_MS ||
        !Array.isArray(data.milestones) || !data.milestones.length || data.milestones.length > 6 ||
        !data.milestones.every(kind => KINDS.includes(kind)) ||
        typeof data.jpeg !== 'string' || data.jpeg.length > MAX_BASE64 || data.jpeg.length % 4 ||
        !/^\/9j\/[A-Za-z0-9+/]+={0,2}$/.test(data.jpeg)) return null;
    return {
      captured, expires: Math.min(expires, now + LIFETIME_MS), port: data.port,
      milestones: data.milestones, src: 'data:image/jpeg;base64,' + data.jpeg
    };
  }

  // Also bound chunked responses. A proxy may omit Content-Length.
  async function readResponse(response) {
    if (Number(response.headers.get('Content-Length')) > MAX_RESPONSE) {
      await response.body?.cancel();
      throw new RangeError();
    }
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let text = '', size = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) return JSON.parse(text + decoder.decode());
      size += value.byteLength;
      if (size > MAX_RESPONSE) {
        await reader.cancel();
        throw new RangeError();
      }
      text += decoder.decode(value, { stream: true });
    }
  }

  function create({ apiFetch, localize }) {
    const element = id => document.getElementById('browser-' + id);
    const panel = document.getElementById('panel-browser');
    const refresh = element('refresh');
    const figure = element('frame');
    const image = element('image');
    const time = element('time');
    const source = element('source');
    const history = element('history');
    const list = element('milestones');
    const message = element('message');
    const labels = {
      opened: localize('Opened the preview'),
      link: localize('Followed a link'),
      form: localize('Submitted a form'),
      reload: localize('Reloaded the page'),
      navigation: localize('Navigated to a page')
    };
    const reasons = {
      notInstalled: localize('Terminal Browser is unavailable on your Mac.'),
      notOpen: localize('Open Agent Browser in this workstream on your Mac, then tap Refresh.'),
      embeddedOnly: localize('Only your private Browser is open. Open Agent Browser on your Mac to share a preview.'),
      ambiguous: localize('More than one Agent Browser is open. Keep only the one you want to share in this workstream.'),
      unverified: localize('Could not verify the original Agent Browser tab. Select it on your Mac and try again.'),
      outsidePreview: localize('Return the agent’s tab to this workstream’s local site to share a screenshot.'),
      loading: localize('The page is loading. Tap Refresh when it finishes.'),
      changed: localize('The page changed during capture. Tap Refresh to try again.'),
      workstreamMissing: localize('That workstream was closed on your Mac.'),
      timedOut: localize('The screenshot timed out. Tap Refresh to try again.'),
      captureFailed: localize('Could not load a screenshot. Tap Refresh to try again.'),
      tooLarge: localize('The screenshot is too large. Make the Agent Browser smaller and try again.'),
      busy: localize('Please wait a moment before refreshing.')
    };

    let task = null, frame = null, pending = null, feedback = '';
    let connected = false, unauthorized = false, readyAt = 0, wake, timeout;
    const control = scope.DockyardBrowserControl?.create({
      apiFetch, localize, renderPreview: render,
      spendFrame() {
        if (frame) frame.used = true;
        render();
      }
    });

    function clearFrame() {
      frame = null;
      control?.forgetFrame();
      figure.hidden = history.hidden = true;
      image.removeAttribute('src');
      time.removeAttribute('datetime');
      time.textContent = source.textContent = '';
      list.replaceChildren();
    }

    function cancel() {
      clearTimeout(timeout);
      pending?.abort();
      pending = null;
    }

    // Only schedule state transitions. Timers never make a network request.
    function render() {
      clearTimeout(wake);
      if (!task || document.hidden) return;
      const tick = performance.now();
      // A wall-clock correction must never extend the lifetime of a screenshot.
      const now = frame ? Math.max(Date.now(), frame.received + (tick - frame.tick)) : Date.now();
      if (frame && now >= frame.expires) {
        clearFrame();
        feedback = localize('Screenshot expired. Tap Refresh for a new one.');
      }
      const stale = frame && (frame.used || !connected || feedback || pending || now >= frame.captured + STALE_MS);
      figure.classList.toggle('is-stale', Boolean(stale));
      control?.render(Boolean(frame && !stale));
      if (frame) {
        const clock = new Date(frame.captured).toLocaleTimeString(document.documentElement.lang);
        time.textContent = stale ? localize('Old screenshot · {time}', { time: clock }) : localize('Captured at {time}', { time: clock });
      }
      refresh.disabled = !connected || unauthorized || !!pending || tick < readyAt || !!control?.busy();
      panel.setAttribute('aria-busy', String(!!pending));
      message.textContent = unauthorized ? localize('Pair again to see the agent’s browser.')
        : !connected ? localize('Offline. You can refresh after reconnecting.')
        : pending ? localize('Getting a screenshot…')
        : feedback || (stale && !frame.used ? localize('Tap Refresh for a current screenshot.') : '');
      const next = Math.min(
        readyAt > tick ? readyAt - tick : Infinity,
        frame && !stale ? frame.captured + STALE_MS - now : Infinity,
        frame ? frame.expires - now : Infinity
      );
      if (Number.isFinite(next)) wake = setTimeout(render, Math.ceil(next));
    }

    function display(snapshot, received, tick) {
      frame = { captured: snapshot.captured, expires: snapshot.expires, received, tick };
      image.src = snapshot.src;
      time.dateTime = new Date(snapshot.captured).toISOString();
      source.textContent = localize('{name} · Port {port}', { name: task.name, port: snapshot.port });
      list.replaceChildren(...snapshot.milestones.map((kind, index) => {
        const item = document.createElement('li');
        item.textContent = labels[kind];
        if (index === 0) {
          const badge = document.createElement('span');
          badge.textContent = localize('Current page');
          item.append(badge);
        }
        return item;
      }));
      feedback = '';
      figure.hidden = history.hidden = false;
    }

    async function capture() {
      if (!task || document.hidden || !connected || unauthorized || pending || control?.busy()) return;
      if (performance.now() < readyAt) {
        feedback = reasons.busy;
        render();
        return;
      }
      const request = new AbortController();
      control?.forgetFrame();
      pending = request;
      const id = task.id.toLowerCase();
      readyAt = performance.now() + COOLDOWN_MS;
      timeout = setTimeout(() => {
        cancel();
        feedback = reasons.timedOut;
        render();
      }, TIMEOUT_MS);
      render();
      try {
        const response = await apiFetch('/api/workstreams/' + id + '/browser-preview', {
          headers: { 'X-Dockyard-Preview': '1', ...control?.headers() }, cache: 'no-store', redirect: 'error',
          referrerPolicy: 'no-referrer', signal: request.signal
        });
        const receivedAt = Date.now();
        const data = await readResponse(response);
        if (request !== pending) return;
        if (response.status === 429) {
          readyAt = performance.now() + COOLDOWN_MS;
          feedback = reasons.busy;
          return;
        }
        const received = Date.now(), tick = performance.now();
        const snapshot = response.ok && parseFrame(data, id, received);
        if (!snapshot) {
          clearFrame();
          feedback = Object.hasOwn(reasons, data?.reason) ? reasons[data.reason] : reasons.captureFailed;
          return;
        }
        const candidate = new Image();
        candidate.src = snapshot.src;
        await candidate.decode();
        if (request !== pending) return;
        if (candidate.naturalWidth > 1440 || candidate.naturalHeight > 1440 || snapshot.expires <= Date.now()) {
          throw new RangeError();
        }
        display(snapshot, received, tick);
        control?.display(id, response.headers, snapshot.captured + STALE_MS, receivedAt);
      } catch (error) {
        if (request !== pending) return;
        request.abort();
        if (error instanceof RangeError || error instanceof SyntaxError || error?.code === 'unauthorized') clearFrame();
        feedback = reasons.captureFailed;
      } finally {
        if (request === pending) {
          clearTimeout(timeout);
          pending = null;
          render();
        }
      }
    }

    function show(workstream) {
      if (task?.id === workstream?.id) return;
      control?.leave();
      cancel();
      clearTimeout(wake);
      clearFrame();
      task = workstream;
      feedback = '';
      panel.hidden = !task;
      panel.scrollTop = 0;
      if (task) {
        render();
        capture();
      }
    }

    function connectionChanged(online, denied) {
      if (online === connected && denied === unauthorized) return;
      connected = online;
      unauthorized = denied;
      if (!task) return;
      if (!online || denied) cancel();
      if (!online || denied) control?.leave(!denied);
      if (denied) clearFrame();
      feedback = online ? localize('Reconnected. Tap Refresh for a new screenshot.') : '';
      render();
    }

    function suspend() {
      if (!task) return;
      control?.leave();
      cancel();
      clearTimeout(wake);
      clearFrame();
      feedback = localize('Preview paused. Tap Refresh for a new screenshot.');
    }

    refresh.addEventListener('click', capture);
    document.addEventListener('visibilitychange', () => document.hidden ? suspend() : render());
    window.addEventListener('pagehide', suspend);
    window.addEventListener('pageshow', render);
    return { show, connectionChanged };
  }

  const preview = { create, parseFrame, readResponse };
  if (typeof module !== 'undefined' && module.exports) module.exports = preview;
  else scope.DockyardBrowserPreview = preview;
})(globalThis);
