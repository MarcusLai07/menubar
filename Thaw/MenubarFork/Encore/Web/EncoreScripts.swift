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
    // this browser), and the player's state from <video> events.
    // Exposes: play(endpoint) through the page's router, and transport controls.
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
          context: EncoreJSON.stringify(ctx),
          apiKey: cfg.get('INNERTUBE_API_KEY') || null,
          visitorData: ctx.client.visitorData || cfg.get('VISITOR_DATA') || null,
          sessionIndex: cfg.get('SESSION_INDEX') == null ? null : String(cfg.get('SESSION_INDEX')),
          delegatedSessionId: cfg.get('DELEGATED_SESSION_ID') || null,
          loggedIn: !!cfg.get('LOGGED_IN'),
          clientVersion: ctx.client.clientVersion || null,
        };
        const key = EncoreJSON.stringify(payload);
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

      function readState() {
        const p = player();
        const v = video();
        let data = null;
        try { data = p && typeof p.getVideoData === 'function' ? p.getVideoData() : null; } catch (e) {}
        const meta = navigator.mediaSession && navigator.mediaSession.metadata;
        let ad = false;
        if (p) {
          ad = p.classList.contains('ad-showing') || p.classList.contains('ad-interrupting');
          try { ad = ad || (typeof p.getPresentingPlayerType === 'function' && p.getPresentingPlayerType(true) === 2); } catch (e) {}
        }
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
          playing: v ? (!v.paused && !v.ended) : false,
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

      function readQueue() {
        const element = document.querySelector('ytmusic-player-queue');
        const data = element && element.data;
        if (!Array.isArray(data)) return null;
        const items = [];
        for (const entry of data) {
          const r = queueEntry(entry);
          if (!r || !r.videoId) continue;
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
          } });
        }
        return items;
      }

      let lastQueueKey = '';
      function sendQueueIfChanged() {
        const items = readQueue();
        if (!items) return;
        const selected = items.findIndex((x) => x.playlistPanelVideoRenderer.selected);
        const key = items.length + ':' + selected + ':' + items.map((x) => x.playlistPanelVideoRenderer.videoId).join(',');
        if (key === lastQueueKey) return;
        lastQueueKey = key;
        post('queue', { items: EncoreJSON.stringify(items) });
      }

      // --- Sending ---------------------------------------------------------------

      let lastSent = 0;
      let lastVideoId = null;
      function sendState(force) {
        const now = Date.now();
        const state = readState();
        if (state.videoId !== lastVideoId) { force = true; lastVideoId = state.videoId; }
        if (!force && now - lastSent < 1000) return;
        lastSent = now;
        post('state', state);
        sendQueueIfChanged();
      }

      ['play', 'playing', 'pause', 'ended', 'seeked', 'loadedmetadata', 'durationchange', 'volumechange', 'emptied']
        .forEach((name) => document.addEventListener(name, () => sendState(true), true));
      document.addEventListener('timeupdate', () => sendState(false), true);

      // --- Commands --------------------------------------------------------------

      function play(endpointJSON) {
        let command;
        try { command = EncoreJSON.parse(endpointJSON); } catch (e) { return 'bad-endpoint'; }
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

      window.__encore = {
        docId,
        play,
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
