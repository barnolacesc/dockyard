// Control is opt-in. The client secret and frame receipt live only in this page.
// The only recurring request is a status check while a handoff is visible.
(function (scope) {
  'use strict';

  const UUID = /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i;
  const validID = value => typeof value === 'string' && UUID.test(value);
  const phases = ['agent', 'pending', 'user'];

  function validCommand(command) {
    return validID(command?.id) && validID(command?.sessionID) &&
      Number.isSafeInteger(command?.sequence) && command.sequence > 0;
  }

  function point(event, bounds) {
    const x = (event.clientX - bounds.left) / bounds.width;
    const y = (event.clientY - bounds.top) / bounds.height;
    return x >= 0 && x < 1 && y >= 0 && y < 1 ? { x, y } : null;
  }

  function create({ apiFetch, localize, renderPreview, spendFrame }) {
    const el = key => document.getElementById('browser-' + key);
    const panel = el('control'), mode = el('mode'), owner = el('owner'), limit = el('limit');
    const message = el('control-message'), request = el('request'), release = el('return');
    const up = el('up'), down = el('down'), tap = el('tap'), image = el('image');
    const reasons = {
      denied: localize('The Mac declined the request. Refresh before asking again.'),
      reclaimed: localize('The Mac returned control to the agent.'),
      returned: localize('Control returned to the agent.'),
      expired: localize('Control expired. The agent has control again.'),
      disconnected: localize('The phone disconnected. Refresh to request control again.'),
      limit: localize('Action limit reached. The agent has control again.'),
      staleFrame: localize('The screenshot changed or expired. Refresh before acting.'),
      staleCommand: localize('That command is out of date. Check who has control.'),
      unsafe: localize('This point or viewport is unsupported. Refresh and try a different control.'),
      busy: localize('Another request is in progress. Refresh to check control.'),
      revoked: localize('This phone no longer has control. Refresh to check the browser.'),
      changed: localize('The browser changed. Refresh and request control again.'),
      failed: localize('Could not confirm the action. Refresh to check the page.')
    };

    let id = null, client = null, command = null, frame = null, phase = 'agent', code = '';
    let frameUsable = false, armed = false, press = null, remaining = null, seconds = null;
    let generation = 0, pending = null, poll = null, feedback = '', refreshing = false;
    let expiry = null, uncertain = false;

    function headers(identity = client) {
      const result = { 'X-Dockyard-Control': '1' };
      if (identity) result['X-Dockyard-Browser-Client'] = identity;
      return result;
    }

    function post(taskID, identity, body, options = {}) {
      return apiFetch('/api/workstreams/' + taskID + '/browser-control', {
        method: 'POST', mode: 'same-origin', cache: 'no-store', redirect: 'error',
        referrerPolicy: 'strict-origin', headers: { ...headers(identity), 'Content-Type': 'application/json' },
        body: JSON.stringify(body), ...options
      });
    }

    function forgetFrame() {
      clearTimeout(expiry);
      frame = press = null;
      frameUsable = armed = false;
      image.classList.remove('browser-armed');
    }

    function clearSession() {
      client = command = remaining = seconds = null;
      phase = 'agent';
      code = '';
      uncertain = false;
      forgetFrame();
      clearTimeout(poll);
    }

    function leave(returnControl = true) {
      ++generation;
      pending?.abort();
      pending = null;
      if (returnControl && client && command) {
        post(id, client, { action: 'handBack', command }, { keepalive: true }).catch(() => {});
      }
      clearSession();
      id = null;
      feedback = '';
      refreshing = false;
      panel.hidden = true;
      mode.textContent = localize('Chromium · Read-only');
    }

    function display(taskID, responseHeaders, deadline, receivedAt = Date.now()) {
      const next = responseHeaders.get('X-Dockyard-Browser-Phase');
      const receipt = responseHeaders.get('X-Dockyard-Browser-Frame');
      if (!validID(taskID) || !phases.includes(next)) {
        leave();
        return;
      }
      if (client && next === 'agent') {
        clearSession();
        feedback = reasons.revoked;
      } else {
        feedback = '';
      }
      id = taskID;
      phase = next;
      uncertain = false;
      forgetFrame();
      const duration = Number(responseHeaders.get('X-Dockyard-Browser-Valid-Ms'));
      if (validID(receipt) && (client ? next === 'user' : next === 'agent') &&
          Number.isInteger(duration) && duration > 0 && duration <= 15000) {
        const until = Math.min(deadline, receivedAt + duration - 250);
        frame = { id: receipt, deadline: until };
        expiry = setTimeout(() => {
          forgetFrame();
          feedback = reasons.staleFrame;
          renderPreview();
        }, Math.max(0, until - Date.now()));
      }
      scheduleStatus();
    }

    function fresh() {
      return frameUsable && frame && Date.now() < frame.deadline && !document.hidden;
    }

    function guidance(mine) {
      if (pending) return localize('Checking with the Mac…');
      if (armed) return localize('Tap a button or disclosure in the screenshot. Links and forms are blocked.');
      if (feedback) return feedback;
      if (phase === 'pending') {
        return client ? localize('Match code {code} on your Mac to allow control.', { code })
          : localize('Another phone is waiting for the Mac.');
      }
      if (mine) {
        return fresh() ? localize('One action per screenshot. External tools can still act.')
          : localize('Refresh to interact with the current page.');
      }
      if (phase === 'user') return localize('Wait for the other phone to return control.');
      return fresh() ? localize('Your Mac must approve scrolling and limited taps.') : '';
    }

    function render(usable) {
      frameUsable = usable;
      if (!id) return;
      const mine = !!client && phase === 'user';
      panel.hidden = false;
      mode.textContent = mine ? localize('Chromium · Limited control') : localize('Chromium · Read-only');
      owner.textContent = uncertain ? localize('Control could not be verified') : mine ? localize('You have control')
        : phase === 'user' ? localize('Another phone has control') : localize('Agent in control');
      limit.textContent = mine && remaining != null && seconds != null
        ? (remaining === 1 ? localize('1 action left · {seconds}s', { seconds })
          : localize('{count} actions left · {seconds}s', { count: remaining, seconds })) : '';
      request.hidden = phase !== 'agent' || !!client;
      request.disabled = !!pending || !fresh();
      release.hidden = !client;
      release.disabled = !!pending || !command;
      release.textContent = phase === 'pending' ? localize('Cancel request') : localize('Return to agent');
      el('actions').hidden = !mine;
      up.disabled = down.disabled = tap.disabled = !mine || !!pending || !fresh();
      if (tap.disabled) armed = false;
      tap.setAttribute('aria-pressed', String(armed));
      image.classList.toggle('browser-armed', armed);
      message.textContent = guidance(mine);
    }

    function scheduleStatus() {
      clearTimeout(poll);
      if (id && phase !== 'agent' && !document.hidden && !pending) {
        poll = setTimeout(() => send('status'), 2000);
      }
    }

    function accept(result, action) {
      if (!phases.includes(result?.phase) || result.owner !== (result.phase === 'user' ? 'user' : 'agent')) {
        throw new Error();
      }
      if (action === 'request') {
        if (result.phase !== 'pending' || !validID(result.clientID)) throw new Error();
        client = result.clientID;
      }
      const previous = phase;
      uncertain = false;
      phase = result.phase;
      if (phase === 'agent') {
        clearSession();
        feedback = Object.hasOwn(reasons, result.reason) ? reasons[result.reason] : '';
      } else if (client) {
        if (!validCommand(result.command) || !/^[0-9A-F]{6}$/i.test(result.code)) throw new Error();
        command = result.command;
        code = result.code;
        remaining = Number.isSafeInteger(result.remaining) ? result.remaining : null;
        seconds = Number.isSafeInteger(result.seconds) ? result.seconds : null;
        if (previous !== phase) {
          forgetFrame();
          feedback = phase === 'user' ? localize('Approved on the Mac. Refresh to start.') : '';
        } else if (action !== 'status') {
          feedback = localize('Action sent. Refresh to see the result.');
        }
      }
    }

    async function send(action, coords) {
      if (!id || document.hidden || pending) return;
      const status = action === 'status';
      if (status && refreshing) return;
      const body = { action };
      if (action === 'handBack') {
        if (!client || !command) return;
        body.command = command;
      } else if (!status) {
        if (!fresh() || (action === 'request' ? phase !== 'agent' || client : phase !== 'user' || !client)) return;
        body.frameID = frame.id;
        if (action === 'tap') Object.assign(body, coords);
        forgetFrame();
      }

      clearTimeout(poll);
      const controller = new AbortController();
      const version = ++generation;
      if (status) refreshing = true;
      else {
        pending = controller;
        refreshing = false;
        feedback = '';
        spendFrame();
      }
      const timeout = setTimeout(() => controller.abort(), 6500);
      try {
        const response = await post(id, client, body, { signal: controller.signal });
        const result = await response.json();
        if (generation !== version) return;
        if (response.ok) {
          accept(result, action);
        } else {
          const reason = Object.hasOwn(reasons, result?.reason) ? result.reason : 'failed';
          if (['revoked', 'changed', 'failed'].includes(reason)) {
            clearSession();
            uncertain = true;
          }
          if (reason === 'busy' && !client) uncertain = true;
          feedback = reasons[reason];
        }
      } catch {
        if (generation !== version) return;
        // A missing acknowledgement must never replay a gesture. Stop all input.
        clearSession();
        uncertain = true;
        feedback = reasons.failed;
      } finally {
        clearTimeout(timeout);
        if (generation === version) {
          pending = null;
          refreshing = false;
          renderPreview();
          scheduleStatus();
        }
      }
    }

    request.addEventListener('click', () => send('request'));
    release.addEventListener('click', () => send('handBack'));
    up.addEventListener('click', () => send('scrollUp'));
    down.addEventListener('click', () => send('scrollDown'));
    tap.addEventListener('click', () => {
      if (!fresh() || tap.disabled) return;
      armed = !armed;
      press = null;
      renderPreview();
    });
    image.addEventListener('pointerdown', event => {
      press = null;
      if (!armed || !event.isTrusted || !event.isPrimary || event.button !== 0 || !fresh()) return;
      press = { frame, pointer: event.pointerId, bounds: image.getBoundingClientRect(),
        x: event.clientX, y: event.clientY, time: event.timeStamp };
    });
    image.addEventListener('pointercancel', () => { press = null; });
    image.addEventListener('pointerup', event => {
      const start = press;
      press = null;
      if (!start || !event.isTrusted || !armed || !fresh() || start.frame !== frame ||
          start.pointer !== event.pointerId || event.timeStamp - start.time > 1200 ||
          Math.hypot(event.clientX - start.x, event.clientY - start.y) > 10) return;
      const bounds = image.getBoundingClientRect();
      if (['left', 'top', 'width', 'height'].some(key => bounds[key] !== start.bounds[key])) return;
      const coords = point(event, bounds);
      if (coords) send('tap', coords);
    });
    return { headers, display, render, leave, forgetFrame, busy: () => !!pending || (!!client && phase === 'pending') };
  }

  if (typeof module !== 'undefined' && module.exports) module.exports = { create, validCommand, point };
  else scope.DockyardBrowserControl = { create };
})(globalThis);
