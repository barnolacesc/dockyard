// Dockyard Companion — restore only a destination, never cached Mac content.
(function (root) {
  'use strict';

  const KEY = 'dockyard_continuity_v1';
  const CONFIRMED_KEY = 'dockyard_confirmed_v1';
  const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

  function workstreamId(value) {
    return typeof value === 'string' && uuid.test(value) ? value.toLowerCase() : null;
  }

  function taskFromHash(hash) {
    // Older notifications used #task-<uuid>.
    const match = /^#task[/-](.+)$/.exec(hash);
    return match && workstreamId(match[1]);
  }

  function validSnapshot(data) {
    return Array.isArray(data?.projects) && data.projects.every(project =>
      Array.isArray(project?.workstreams) && project.workstreams.every(ws => workstreamId(ws?.id)));
  }

  function validInbox(item) {
    return typeof item?.turn === 'string' && item.turn.length > 0 &&
      typeof item.unread === 'boolean' && typeof item.muted === 'boolean';
  }

  // A reload cannot establish whether the Mac received a pending send. Keep
  // the message ID for an explicit retry, never replay a decision on startup.
  function recoverOutbox(entries) {
    return entries.slice(-8).filter(entry => typeof entry?.clientMessageId === 'string' &&
      /^[a-zA-Z0-9_-]{1,128}$/.test(entry.clientMessageId)).map(entry => {
      if (entry.status !== 'pending') return entry;
      const input = entry.retryPayload?.type === 'input' ? entry.retryPayload : null;
      return { ...entry, status: 'failed', unconfirmed: true, retryPayload: input };
    });
  }

  // Navigation is consumed once, on a complete authenticated snapshot. A
  // later tap (including Back to inbox) supersedes any queued destination.
  function create(storage, hash, entry) {
    let saved, confirmedAt;
    try {
      saved = JSON.parse(storage.getItem(KEY));
      confirmedAt = Number(storage.getItem(CONFIRMED_KEY));
    } catch { /* Corrupt or unavailable storage must not block a link. */ }
    const filter = ['needs_you', 'working'].includes(saved?.filter) ? saved.filter : 'all';
    const savedId = workstreamId(saved?.id);
    let intent = saved?.view === 'home' ? { view: 'home' }
      : saved?.view === 'task' && savedId ? { view: 'task', id: savedId, tab: saved.tab }
      : { view: 'mac' };

    function link(hash, entry) {
      const id = taskFromHash(hash);
      // Only a history entry we saved is a restoration. An incoming URL is
      // explicit even if the previous phone task happened to have the same ID.
      const restore = id && entry?.dockyardTask === id;
      intent = id ? { view: 'task', id, tab: restore ? entry.tab : null, explicit: !restore }
        : { view: 'home' };
    }

    if (hash) link(hash, entry);

    return {
      filter,
      lastConfirmedAt: confirmedAt > 0 && confirmedAt <= Date.now() ? confirmedAt : 0,
      link,
      missingTarget(snapshot) {
        return intent?.view === 'task' &&
          !snapshot.projects.some(p => p.workstreams.some(ws => ws.id === intent.id));
      },
      resolve(macId) {
        const next = intent;
        intent = null;
        if (next?.view !== 'mac') return next;
        const id = workstreamId(macId);
        return id ? { view: 'task', id } : null;
      },
      remember(view, id, tab, filter) {
        intent = null;
        // Whitelist the navigation fields. Drafts and the delivery ledger
        // retain their separate, workstream-scoped lifetimes.
        const destination = view === 'task' ? { view, id, tab, filter } : { view: 'home', filter };
        try { storage.setItem(KEY, JSON.stringify(destination)); } catch {}
      },
      rememberConfirmation(now, force = false) {
        if (!force && Math.abs(now - confirmedAt) < 5000) return;
        confirmedAt = now;
        try { storage.setItem(CONFIRMED_KEY, String(now)); } catch {}
      }
    };
  }

  const api = { create, workstreamId, taskFromHash, validSnapshot, validInbox, recoverOutbox };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.DockyardContinuity = api;
})(globalThis);
