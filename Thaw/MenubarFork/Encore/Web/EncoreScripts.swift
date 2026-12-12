//
//  EncoreScripts.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// The page scripts, inlined as Swift constants rather than bundled as loose
/// `.js` resources: the app target has no copy-resources step for them, and
/// inlining keeps the fork to source files the synchronized group compiles.
enum EncoreScripts {
    /// Injected at document start into the hidden music.youtube.com page: sends
    /// Swift the page's request context and the player's state, and exposes the
    /// transport controls.
    static let playerBridge = #"""
    // Menubar's bridge into the hidden music.youtube.com page.
    //
    // Sends Swift: the page's own request context (so native API calls look like
    // this browser), the player's state from <video> events, and the queue.
    // Exposes: play(endpoint) through the page's router, transport controls, and
    // queue changes made the way the website's own menu and drag would make them.
    //
    // Media events don't bubble, so one capturing listener on the document hears
    // every <video> the page creates, even after YouTube swaps the element.
    (() => {
      if (window.__encore) return;

      const docId = Math.random().toString(36).slice(2) + Date.now().toString(36);
      const post = (type, body) => {
        try {
          window.webkit.messageHandlers.encore.postMessage(Object.assign({ type, docId }, body || {}));
        } catch (e) { /* handler gone while the page unloads */ }
      };

      const player = () => document.getElementById('movie_player');
      const video = () => document.querySelector('video');
      const playerBarButton = (name) =>
        document.querySelector(`ytmusic-player-bar .${name}, [slot="player-bar"] .${name}`);

      // --- Request context -----------------------------------------------------

      let lastContext = '';
      function sendContext() {
        const cfg = window.ytcfg;
        if (!cfg || typeof cfg.get !== 'function') return false;
        const ctx = cfg.get('INNERTUBE_CONTEXT');
        if (!ctx || !ctx.client) return false;
        const payload = {
          context: JSON.stringify(ctx),
          apiKey: cfg.get('INNERTUBE_API_KEY') || null,
          visitorData: ctx.client.visitorData || cfg.get('VISITOR_DATA') || null,
          sessionIndex: cfg.get('SESSION_INDEX') == null ? null : String(cfg.get('SESSION_INDEX')),
          delegatedSessionId: cfg.get('DELEGATED_SESSION_ID') || null,
          loggedIn: !!cfg.get('LOGGED_IN'),
          clientVersion: ctx.client.clientVersion || null,
        };
        const key = JSON.stringify(payload);
        if (key === lastContext) return true;
        lastContext = key;
        post('context', payload);
        return true;
      }

      // ytcfg is filled by inline scripts while the page parses; try until it's there.
      let attempts = 0;
      const contextTimer = setInterval(() => {
        attempts += 1;
        if (sendContext() || attempts > 120) clearInterval(contextTimer);
      }, 250);

      // --- Player state ----------------------------------------------------------

      function videoData(p) {
        try { return p && typeof p.getVideoData === 'function' ? p.getVideoData() : null; } catch (e) { return null; }
      }

      function isAd(p) {
        if (!p) return false;
        if (p.classList.contains('ad-showing') || p.classList.contains('ad-interrupting')) return true;
        try { return typeof p.getPresentingPlayerType === 'function' && p.getPresentingPlayerType(true) === 2; } catch (e) { return false; }
      }

      function readState() {
        const p = player();
        const v = video();
        const data = videoData(p);
        const meta = navigator.mediaSession && navigator.mediaSession.metadata;
        const ad = isAd(p);
        let artwork = null;
        if (meta && meta.artwork && meta.artwork.length) {
          artwork = meta.artwork[meta.artwork.length - 1].src || null;
        }
        let playlistId = (data && data.list) || null;
        if (!playlistId) {
          try { playlistId = new URL(location.href).searchParams.get('list'); } catch (e) {}
        }
        const duration = v && isFinite(v.duration) && v.duration > 0
          ? v.duration
          : (p && typeof p.getDuration === 'function' ? p.getDuration() : 0);
        // During an ad the media session describes the ad, while getVideoData()
        // still describes the song that follows, so take the song's details from there.
        return {
          videoId: (data && data.video_id) || null,
          title: ad ? ((data && data.title) || null) : ((meta && meta.title) || (data && data.title) || null),
          artist: ad ? ((data && data.author) || null) : ((meta && meta.artist) || (data && data.author) || null),
          album: ad ? null : ((meta && meta.album) || null),
          artwork: ad ? null : artwork,
          playlistId,
          duration: duration || 0,
          position: v ? v.currentTime : 0,
          // Not while a held load waits for its first play to stop: Encore
          // seeks once a song plays, and a seek would start this one.
          playing: v ? (!v.paused && !v.ended && Date.now() > holdUntil) : false,
          ad,
          volume: v ? v.volume : 1,
        };
      }

      // --- Queue ----------------------------------------------------------------
      // The page's own queue is what will actually play next (radios are shuffled
      // per request, so a separate API call would list different songs).

      const queueEntry = (entry) => entry && (entry.playlistPanelVideoRenderer
        || (entry.playlistPanelVideoWrapperRenderer
          && entry.playlistPanelVideoWrapperRenderer.primaryRenderer
          && entry.playlistPanelVideoWrapperRenderer.primaryRenderer.playlistPanelVideoRenderer));

      const queueElement = () => document.querySelector('ytmusic-player-queue');
      const queueData = () => {
        const element = queueElement();
        return element && Array.isArray(element.data) ? element.data : null;
      };

      // Each entry keeps its menu (for Encore's right-click), whether it can
      // be dragged, and its place in the page's list (for moving it).
      function readQueue(data) {
        const items = [];
        data.forEach((entry, index) => {
          const r = queueEntry(entry);
          if (!r || !r.videoId) return;
          const thumbs = (r.thumbnail && r.thumbnail.thumbnails) || [];
          items.push({ playlistPanelVideoRenderer: {
            videoId: r.videoId,
            title: r.title,
            longBylineText: r.longBylineText,
            shortBylineText: r.shortBylineText,
            lengthText: r.lengthText,
            selected: !!r.selected,
            navigationEndpoint: r.navigationEndpoint,
            thumbnail: { thumbnails: thumbs.length ? [thumbs[thumbs.length - 1]] : [] },
            menu: r.menu,
            canReorder: !!r.canReorder,
            encoreIndex: index,
          } });
        });
        return items;
      }

      // Logging fields make up much of each menu and mean nothing to Encore.
      const withoutTracking = (key, value) =>
        (key === 'clickTrackingParams' || key === 'trackingParams' || key === 'loggingContext') ? undefined : value;

      let lastQueueKey = '';
      function sendQueueIfChanged() {
        const data = queueData();
        if (!data) return;
        const ids = [];
        let selected = -1;
        for (const entry of data) {
          const r = queueEntry(entry);
          if (!r || !r.videoId) continue;
          if (r.selected) selected = ids.length;
          ids.push(r.videoId);
        }
        const key = ids.length + ':' + selected + ':' + ids.join(',');
        if (key === lastQueueKey) return;
        lastQueueKey = key;
        post('queue', { items: JSON.stringify(readQueue(data), withoutTracking) });
      }

      // The queue's store says when anything in it changes, such as an entry
      // added after a server round trip; a short wait gathers a burst of changes.
      let watchedStore = null;
      let queueTimer = null;
      function queueChanged() {
        if (queueTimer) return;
        queueTimer = setTimeout(() => { queueTimer = null; sendQueueIfChanged(); }, 150);
      }
      function watchQueue() {
        const element = queueElement();
        const store = element && element.queue && element.queue.store;
        if (!store || store === watchedStore || typeof store.subscribe !== 'function') return;
        watchedStore = store;
        try { store.subscribe(queueChanged); } catch (e) { /* checked again after each change */ }
      }
      // After a change Encore asked for, in case the store can't be watched.
      function sendQueueSoon() {
        [300, 1000, 2500].forEach((ms) => setTimeout(sendQueueIfChanged, ms));
      }

      // --- Sending ---------------------------------------------------------------

      // Encore works out the position between reports, so while a song plays
      // on, a report every few seconds is enough. A new song, an ad and every
      // play, pause or seek are sent at once.
      const steadyReportMs = 5000;
      let lastSent = 0;
      let lastKey = null;
      function sendState(force) {
        const now = Date.now();
        const p = player();
        const data = videoData(p);
        const key = ((data && data.video_id) || '') + (isAd(p) ? ':ad' : '');
        if (key !== lastKey) force = true;
        if (!force && now - lastSent < steadyReportMs) return;
        lastKey = key;
        lastSent = now;
        post('state', readState());
        watchQueue();
        sendQueueIfChanged();
      }

      // A page woken only so its queue can be shown and changed loads its song
      // paused: the first play is stopped as it starts, before the state is
      // read, so nothing is heard. The hold lapses if no play comes.
      let holdUntil = 0;
      document.addEventListener('play', (event) => {
        if (Date.now() > holdUntil) return;
        holdUntil = 0;
        pause();
        // The player pauses a moment later; the element at once, so the state sent next says paused.
        if (event.target && typeof event.target.pause === 'function') event.target.pause();
      }, true);

      ['play', 'playing', 'pause', 'ended', 'seeked', 'loadedmetadata', 'durationchange', 'volumechange', 'emptied']
        .forEach((name) => document.addEventListener(name, () => sendState(true), true));
      document.addEventListener('timeupdate', () => sendState(false), true);

      // --- Commands --------------------------------------------------------------

      function play(endpointJSON, hold) {
        let command;
        try { command = JSON.parse(endpointJSON); } catch (e) { return 'bad-endpoint'; }
        if (hold) holdUntil = Date.now() + 15000;
        const app = document.querySelector('ytmusic-app');
        if (app && typeof app.resolveCommand === 'function') {
          app.resolveCommand(command);
          return 'router';
        }
        const controller = app && (app.polymerController || app.inst);
        if (controller && typeof controller.handleNavigationEndpoint === 'function') {
          controller.handleNavigationEndpoint(command);
          return 'controller';
        }
        return 'fallback';
      }

      function resume() {
        const p = player();
        if (p && typeof p.playVideo === 'function') { p.playVideo(); return true; }
        const v = video();
        if (v) { v.play(); return true; }
        return false;
      }

      function pause() {
        const p = player();
        if (p && typeof p.pauseVideo === 'function') { p.pauseVideo(); return true; }
        const v = video();
        if (v) { v.pause(); return true; }
        return false;
      }

      function step(forward) {
        const button = playerBarButton(forward ? 'next-button' : 'previous-button');
        if (button) { button.click(); return true; }
        const p = player();
        const fn = forward ? 'nextVideo' : 'previousVideo';
        if (p && typeof p[fn] === 'function') { p[fn](); return true; }
        return false;
      }

      function seek(seconds) {
        const p = player();
        if (p && typeof p.seekTo === 'function') { p.seekTo(seconds, true); return true; }
        const v = video();
        if (v) { v.currentTime = seconds; return true; }
        return false;
      }

      function setVolume(fraction) {
        const level = Math.max(0, Math.min(1, fraction));
        const p = player();
        if (p && typeof p.setVolume === 'function') p.setVolume(Math.round(level * 100));
        const v = video();
        if (v) v.volume = level;
        return true;
      }

      // Runs a queue command (Play next, Add to queue, Remove from queue)
      // through a menu entry of the page's own, which is what a click in the
      // website's menu does. The entry is kept hidden inside the app so the
      // events it sends reach it.
      let runner = null;
      function run(commandJSON) {
        let command;
        try { command = JSON.parse(commandJSON); } catch (e) { return 'bad-command'; }
        const app = document.querySelector('ytmusic-app');
        if (!app) return 'missing';
        if (!runner || !runner.isConnected) {
          runner = document.createElement('ytmusic-menu-service-item-renderer');
          runner.hidden = true;
          app.appendChild(runner);
        }
        const inst = runner.inst || runner.polymerController;
        const behavior = inst && inst.ytmusicServiceMenuItemBehavior;
        if (!behavior || typeof behavior.handleCommand !== 'function') {
          runner.remove();
          runner = null;
          return 'missing';
        }
        try { behavior.handleCommand(command); } catch (e) { return 'failed'; }
        sendQueueSoon();
        return 'ran';
      }

      // Moves a queue entry to index `to`, as dropping it there in the
      // website's queue does: its drop handler reads the dragged row's data
      // and where the row landed among its siblings. The entry is found by
      // its video if the list changed since Encore last saw it.
      function move(from, to, videoId) {
        const element = queueElement();
        const data = queueData();
        if (!data || typeof element.onDrop !== 'function') return false;
        const idAt = (index) => { const r = queueEntry(data[index]); return r && r.videoId; };
        if (idAt(from) !== videoId) from = data.findIndex((entry, index) => idAt(index) === videoId);
        if (from < 0 || to < 0 || to >= data.length) return false;
        if (from === to) return true;
        const entry = data[from];
        const dragged = { data: entry.playlistPanelVideoWrapperRenderer || entry.playlistPanelVideoRenderer };
        const siblings = new Array(to + 1).fill(null);
        siblings[to] = dragged;
        dragged.parentElement = { children: siblings };
        try { element.onDrop({ detail: { dragEl: dragged } }); } catch (e) { return false; }
        sendQueueSoon();
        return true;
      }

      window.__encore = {
        docId,
        play,
        run,
        move,
        resume,
        pause,
        next: () => step(true),
        previous: () => step(false),
        seek,
        setVolume,
        state: readState,
        refreshContext: () => { lastContext = ''; return sendContext(); },
      };
    })();
    """#

    /// Injected at document start into the sign-in window, in every frame.
    static let loginGuard = #"""
    // Runs at document start in every frame of the sign-in window.
    //
    // The app can't use passkeys (that needs Apple's browser entitlement), and
    // when Google is offered one it fails at once and leaves a "check Bluetooth"
    // dead end. Hiding WebAuthn makes Google fall back to password sign-in.
    (() => {
      try { delete window.PublicKeyCredential; } catch (e) {}
      try {
        Object.defineProperty(window, 'PublicKeyCredential', {
          value: undefined, writable: false, configurable: false,
        });
      } catch (e) {}

      const credentials = navigator.credentials;
      if (!credentials) return;
      const refusePasskeys = (original) => function (options) {
        if (options && options.publicKey) {
          return Promise.reject(new DOMException('Passkeys are not available here.', 'NotAllowedError'));
        }
        return original.apply(credentials, arguments);
      };
      try {
        credentials.get = refusePasskeys(credentials.get);
        credentials.create = refusePasskeys(credentials.create);
      } catch (e) {}
    })();
    """#
}
