/*
 * Samsung TVs: plays streams with Samsung's own player (AVPlay), which handles MPEG-TS, HLS, MKV,
 * MP4 and HEVC/UHD far better than the browser's <video>. It is wrapped to look like a <video>
 * element, so player.js works the same on Samsung as on LG. In a desktop browser (tests) there is
 * no AVPlay and player.js uses a normal <video>.
 */
(function (root) {
  'use strict';
  const R = root.Riggy;
  const doc = root.document;

  function available() {
    try { return !!(root.webapis && root.webapis.avplay); } catch (e) { return false; }
  }

  R.avplayVideo = function () {
    if (!available()) return null;
    const av = root.webapis.avplay;
    const el = doc.createElement('object');
    el.setAttribute('type', 'application/avplayer');
    el.className = 'avplay';
    const nativeAdd = el.addEventListener.bind(el);
    const handlers = {};
    let src = '', paused = true, wantPlay = false, time = 0, duration = NaN, ready = 0, err = null, gen = 0, seekTo = null;

    function emit(type) {
      (handlers[type] || []).forEach(function (f) { try { f({ type: type }); } catch (e) { /* keep going */ } });
    }
    function state() { try { return av.getState(); } catch (e) { return 'NONE'; } }

    function closePlayer() {
      gen++;
      const st = state();
      try { if (st === 'PLAYING' || st === 'PAUSED' || st === 'READY') av.stop(); } catch (e) { /* already stopped */ }
      try { if (st !== 'NONE') av.close(); } catch (e) { /* already closed */ }
      ready = 0; paused = true; time = 0; duration = NaN;
    }

    function startPlaying() {
      try { av.play(); paused = false; emit('play'); emit('playing'); } catch (e) { /* reported by onerror */ }
    }

    function openPlayer() {
      closePlayer();
      err = null;
      if (!src) return;
      const mine = gen;
      try {
        av.open(src);
        av.setDisplayRect(0, 0, 1920, 1080);
        av.setDisplayMethod('PLAYER_DISPLAY_MODE_LETTER_BOX');
        av.setListener({
          onbufferingstart: function () { if (mine === gen) emit('waiting'); },
          onbufferingcomplete: function () { if (mine === gen && !paused) emit('playing'); },
          oncurrentplaytime: function (ms) { if (mine === gen) { time = ms / 1000; emit('timeupdate'); } },
          onstreamcompleted: function () { if (mine === gen) { paused = true; emit('ended'); } },
          onerror: function (type) {
            if (mine !== gen) return;
            err = { code: /CONNECTION|NETWORK|TIMEOUT/.test(String(type)) ? 2 : 4, type: String(type) };
            emit('error');
          },
          onevent: function () {},
          onsubtitlechange: function () {},
          ondrmevent: function () {}
        });
        av.prepareAsync(function () {
          if (mine !== gen) return;
          ready = 4;
          let d = 0;
          try { d = av.getDuration(); } catch (e) { d = 0; }
          duration = d > 0 ? d / 1000 : Infinity;
          emit('loadedmetadata');
          if (seekTo !== null) { const t = seekTo; seekTo = null; seek(t); }
          if (wantPlay) startPlaying();
        }, function (e) {
          if (mine !== gen) return;
          err = { code: 4, type: String(e && e.name || e) };
          emit('error');
        });
      } catch (e) {
        err = { code: 4, type: String(e && e.name || e) };
        setTimeout(function () { if (mine === gen) emit('error'); }, 0);
      }
    }

    function seek(seconds) {
      if (!ready) { seekTo = seconds; return; }
      try {
        av.seekTo(Math.max(0, Math.floor(seconds * 1000)), function () { time = seconds; emit('timeupdate'); }, function () {});
      } catch (e) { /* not seekable (live) */ }
    }

    Object.defineProperty(el, 'src', { get: function () { return src; }, set: function (v) { src = String(v || ''); } });
    Object.defineProperty(el, 'paused', { get: function () { return paused; } });
    Object.defineProperty(el, 'currentTime', { get: function () { return time; }, set: function (v) { seek(v); } });
    Object.defineProperty(el, 'duration', { get: function () { return duration; } });
    Object.defineProperty(el, 'readyState', { get: function () { return ready; } });
    Object.defineProperty(el, 'error', { get: function () { return err; } });
    el.getAttribute = function (name) { return name === 'src' ? (src || null) : Element.prototype.getAttribute.call(el, name); };
    el.removeAttribute = function (name) { if (name === 'src') src = ''; else Element.prototype.removeAttribute.call(el, name); };
    el.addEventListener = function (type, f) {
      if (type === 'click' || type === 'mousemove') { nativeAdd(type, f); return; }
      (handlers[type] = handlers[type] || []).push(f);
    };
    el.load = function () { openPlayer(); };
    el.play = function () {
      wantPlay = true;
      if (ready && state() !== 'PLAYING') startPlaying();
      return { then: function () {}, catch: function () {} };
    };
    el.pause = function () {
      wantPlay = false;
      if (ready && state() === 'PLAYING') {
        try { av.pause(); } catch (e) { /* already paused */ }
        paused = true;
        emit('pause');
      }
    };
    el.isAVPlay = true;

    // When the app is hidden, player.js releases the stream (load() with no address closes the player).
    return el;
  };
})(window);
