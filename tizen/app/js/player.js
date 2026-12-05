/*
 * Full-screen playback on the TV's native <video>: retries, fallback between stream formats,
 * channel up/down, resume positions, next episode, and release of the stream in the background.
 */
(function (root) {
  'use strict';
  const R = root.Riggy;
  const doc = root.document;
  const core = R.core, ui = R.ui, data = R.data;
  const h = ui.h;
  const KIND = core.KIND;
  const STALL_SECONDS = 25;

  let s = null; // state of the open player, or null
  let els = null;

  function build() {
    // Samsung's own player when available (see avplay.js), otherwise the browser's.
    const video = (R.avplayVideo && R.avplayVideo()) || h('video', { autoplay: '' });
    const title = h('div.p-title'), sub = h('div.p-sub'), time = h('div.p-time'), notice = h('div.p-notice');
    const fill = h('div.p-fill'), bar = h('div.p-bar', null, fill);
    const btn = {
      prev: ui.button('Previous', function () { step(-1); }),
      back: ui.button('-10 s', function () { seekBy(-10000); }),
      play: ui.button('Pause', togglePlay),
      fwd: ui.button('+30 s', function () { seekBy(30000); }),
      next: ui.button('Next', function () { step(1); }),
      fav: ui.withIcon(ui.button('Favourite', favourite), 'favourites'),
      close: ui.button('Close', close)
    };
    btn.play.setAttribute('data-autofocus', '');
    const controls = h('div.p-controls', null,
      h('div.p-top', null, title, sub),
      h('div.p-bottom', null, bar, time, h('div.row', null, btn.prev, btn.back, btn.play, btn.fwd, btn.next, btn.fav, btn.close)));
    const spinner = h('div.spinner');
    const errorText = h('p');
    const errorBox = h('div.p-error', null, h('h2', { text: "Can't play this" }), errorText,
      h('div.row', null, ui.button('Try again', retry), ui.button('Back', close)));
    const host = doc.getElementById('player');
    host.textContent = '';
    [video, spinner, notice, controls, errorBox].forEach(function (e) { host.appendChild(e); });

    video.addEventListener('playing', function () {
      if (!s) return;
      s.attempts = 0;
      set({ buffering: false, error: '', notice: '' });
    });
    video.addEventListener('waiting', function () { if (s) set({ buffering: true }); });
    video.addEventListener('pause', function () { if (s) render(); });
    video.addEventListener('play', function () { if (s) render(); });
    video.addEventListener('timeupdate', function () { if (s) renderProgress(); });
    video.addEventListener('loadedmetadata', function () {
      if (s && s.startAt > 0 && !isLive()) {
        try { video.currentTime = s.startAt / 1000; } catch (e) { /* not seekable yet */ }
      }
    });
    video.addEventListener('ended', onEnded);
    video.addEventListener('error', function () {
      if (s && video.getAttribute('src')) fail(video.error ? video.error.code : 0);
    });
    host.addEventListener('mousemove', function () { if (s) showControls(); });
    video.addEventListener('click', function () { if (s) showControls(); });

    return { host: host, video: video, title: title, sub: sub, time: time, notice: notice, fill: fill, bar: bar, btn: btn, spinner: spinner, errorText: errorText };
  }

  const item = function () { return s.queue[s.index]; };
  const isLive = function () { return item().ref.kind === KIND.LIVE; };

  function open(queue, index, startAt, onClose) {
    if (!queue.length) return;
    if (!els) els = build();
    s = { queue: queue, index: index || 0, onClose: onClose, returnFocus: ui.current, buffering: true, error: '', notice: '' };
    els.host.classList.add('open');
    if (els.video.isAVPlay) doc.documentElement.classList.add('avplay-open');
    s.watch = setInterval(watchdog, 1000);
    start(startAt || 0);
    showControls();
    ui.ensureFocus();
  }

  /** Begins the current item from its first stream address. */
  function start(startAt) {
    const it = item();
    clearTimeout(s.pending);
    s.ci = 0; s.attempts = 0; s.startAt = startAt; s.lastTime = -1; s.stalled = 0; s.savedAt = Date.now(); s.nowText = '';
    data.record(it, null, null);
    try {
      s.urls = data.streamUrls(it.ref);
    } catch (e) {
      release();
      set({ buffering: false, error: core.friendlyError(e) });
      return;
    }
    set({ buffering: true, error: '', notice: '' });
    load();
    if (isLive() && it.channel) {
      const opened = s;
      data.shortEpg(data.playlist(it.ref.playlistId), it.channel).then(function (list) {
        if (s !== opened || item() !== it) return;
        const now = list.filter(function (p) { return p.stop > Date.now(); });
        if (now.length) {
          const use24h = data.state.settings.use24h;
          s.nowText = 'Now: ' + now[0].title + (now[1] ? '   ·   ' + core.formatClock(now[1].start, use24h) + ' ' + now[1].title : '');
          render();
        }
      });
    }
  }

  function load() {
    const v = els.video;
    s.stalled = 0; s.lastTime = -1;
    v.src = s.urls[s.ci];
    v.load();
    play();
  }

  function play() {
    const result = els.video.play();
    if (result && result.catch) result.catch(function () { /* the error event reports real failures */ });
  }

  /** Closes the network connection; providers often allow only one at a time. */
  function release() {
    if (!els) return;
    els.video.pause();
    els.video.removeAttribute('src');
    els.video.load();
  }

  function describe(code) {
    if (code === 3) return "This TV can't decode this stream's video or audio format.";
    if (code === 4) return "This stream isn't available, or the TV doesn't support its format." + (isLive() ? ' You can try another Live stream format in Settings.' : '');
    return "The stream couldn't be reached. Check your internet connection, then try again.";
  }

  function fail(code) {
    if (!s || s.error) return;
    const position = isLive() ? 0 : Math.max(els.video.currentTime * 1000 || 0, s.startAt);
    release();
    s.startAt = position;
    s.attempts++;
    clearTimeout(s.pending);
    // Network trouble is retried once on the same address; then the next format is tried.
    const retrySame = (code === 2 || code === 0) && s.attempts < 2;
    if (!retrySame && s.ci >= s.urls.length - 1) {
      set({ buffering: false, notice: '', error: describe(code) });
      return;
    }
    if (!retrySame) { s.ci++; s.attempts = 0; }
    set({ buffering: true, notice: retrySame ? 'Connection problem. Retrying…' : 'Trying another stream format…' });
    const opened = s;
    s.pending = setTimeout(function () { if (s === opened) load(); }, 1500);
  }

  function watchdog() {
    if (!s) return;
    const v = els.video;
    if (s.hideAt && Date.now() > s.hideAt && !v.paused && !s.error) hideControls();
    if (!isLive() && Date.now() - s.savedAt > 15000) save();
    if (s.error || !v.getAttribute('src') || (v.paused && v.readyState > 2)) { s.stalled = 0; return; }
    if (v.currentTime === s.lastTime) s.stalled++; else s.stalled = 0;
    s.lastTime = v.currentTime;
    if (s.stalled >= STALL_SECONDS) { s.stalled = 0; fail(2); }
  }

  function save() {
    if (!s || isLive()) return;
    const v = els.video;
    s.savedAt = Date.now();
    if (!(v.duration > 0) || !isFinite(v.duration)) return;
    data.record(item(), Math.floor(v.currentTime * 1000), Math.floor(v.duration * 1000));
  }

  function onEnded() {
    if (!s) return;
    if (isLive()) { fail(2); return; }
    save();
    if (item().ref.kind === KIND.EPISODE && s.index < s.queue.length - 1) step(1);
    else close();
  }

  function retry() {
    if (!s) return;
    const position = isLive() ? 0 : s.startAt;
    start(position);
    showControls();
  }

  function togglePlay() {
    if (!s) return;
    if (s.error) { retry(); return; }
    if (els.video.paused) resume(); else els.video.pause();
    showControls();
  }

  function resume() {
    // A paused live stream is reopened so it rejoins the live edge.
    if (isLive()) load(); else play();
  }

  function seekBy(ms) {
    if (!s || isLive()) return;
    const v = els.video;
    if (!(v.duration > 0) || !isFinite(v.duration)) return;
    v.currentTime = Math.min(v.duration - 1, Math.max(0, v.currentTime + ms / 1000));
    showControls();
  }

  /** Next or previous item. Live channels wrap around; episodes stop at the ends. */
  function step(delta) {
    if (!s || s.queue.length < 2) return;
    const n = s.queue.length;
    const target = isLive() ? (s.index + delta + n) % n : s.index + delta;
    if (target < 0 || target >= n || target === s.index) return;
    save();
    release();
    s.index = target;
    clearTimeout(s.pending);
    s.urls = [];
    set({ buffering: true, error: '', notice: '' });
    const opened = s;
    // Debounced, so holding CH+ doesn't open a connection for every channel passed.
    s.pending = setTimeout(function () {
      if (s !== opened) return;
      const it = item();
      start(isLive() ? 0 : core.resumePosition(data.historyEntry(it.ref)));
    }, 600);
    showControls();
  }

  function favourite() {
    if (!s) return;
    const it = item();
    const target = it.favourite || it;
    ui.toast(data.toggleFavourite(target) ? 'Added to Favourites' : 'Removed from Favourites');
    render();
  }

  function close() {
    if (!s) return;
    save();
    const closing = s;
    clearInterval(s.watch);
    clearTimeout(s.pending);
    s = null;
    release();
    els.host.classList.remove('open');
    doc.documentElement.classList.remove('avplay-open');
    // onClose may redraw the screen or name the element that should now have focus.
    const target = closing.onClose ? closing.onClose(closing.queue[closing.index]) : null;
    if (target) ui.setFocus(target);
    else if (closing.returnFocus && doc.body.contains(closing.returnFocus)) ui.setFocus(closing.returnFocus);
    else ui.ensureFocus();
  }

  function set(changes) {
    Object.assign(s, changes);
    render();
    if (changes.error) { showControls(); ui.ensureFocus(); }
  }

  function render() {
    if (!s) return;
    const it = item(), live = isLive(), host = els.host;
    els.title.textContent = it.title;
    els.sub.textContent = live ? (s.nowText || it.subtitle || 'Live') : (it.subtitle || '');
    els.btn.play.textContent = els.video.paused ? 'Play' : 'Pause';
    els.btn.back.style.display = els.btn.fwd.style.display = live ? 'none' : '';
    els.bar.style.display = live ? 'none' : '';
    els.btn.prev.style.display = els.btn.next.style.display = s.queue.length > 1 ? '' : 'none';
    els.btn.fav.style.display = it.favourite === false ? 'none' : '';
    if (it.favourite !== false) els.btn.fav.classList.toggle('fav-on', data.isFavourite((it.favourite || it).ref));
    els.notice.textContent = s.notice;
    els.errorText.textContent = s.error;
    host.classList.toggle('buffering', !!s.buffering && !s.error);
    host.classList.toggle('failed', !!s.error);
    renderProgress();
  }

  function renderProgress() {
    if (!s) return;
    const v = els.video;
    if (isLive()) { els.time.textContent = 'LIVE'; return; }
    const d = isFinite(v.duration) ? v.duration : 0;
    els.fill.style.width = d ? (100 * v.currentTime / d) + '%' : '0%';
    els.time.textContent = core.formatDuration(v.currentTime * 1000) + (d ? ' / ' + core.formatDuration(d * 1000) : '');
  }

  const controlsVisible = function () { return els.host.classList.contains('controls'); };

  function showControls() {
    els.host.classList.add('controls');
    s.hideAt = Date.now() + 6000;
  }

  function hideControls() {
    els.host.classList.remove('controls');
    s.hideAt = 0;
  }

  /** Handles a remote key while the player is open. */
  function key(code) {
    const dirs = { 37: 'left', 38: 'up', 39: 'right', 40: 'down' };
    if (code === R.keys.BACK) {
      if (!s.error && controlsVisible() && !els.video.paused) hideControls(); else close();
    } else if (code === 10252) { togglePlay(); }
    else if (code === 415) { resume(); showControls(); }
    else if (code === 19) { els.video.pause(); showControls(); }
    else if (code === 413) close();
    else if (code === 412) seekBy(-30000);
    else if (code === 417) seekBy(30000);
    else if (code === 33 || code === 427) step(1);
    else if (code === 34 || code === 428) step(-1);
    else if (code === 405) favourite();
    else if (s.error) {
      if (dirs[code]) ui.move(dirs[code]); else if (code === 13) ui.activate();
    } else if (!controlsVisible()) {
      if (code === 13) { showControls(); ui.setFocus(els.btn.play); }
      else if (code === 37) { if (isLive()) showControls(); else seekBy(-10000); }
      else if (code === 39) { if (isLive()) showControls(); else seekBy(30000); }
      else if (code === 38) { if (isLive()) step(1); else showControls(); }
      else if (code === 40) { if (isLive()) step(-1); else showControls(); }
    } else if (dirs[code]) { showControls(); ui.move(dirs[code]); }
    else if (code === 13) { showControls(); ui.activate(); }
  }

  let resumeAfterHide = false;

  /** Called when the app goes to the background (hidden = true) and when it returns. */
  function visibility(hidden) {
    if (!s) return;
    if (hidden) {
      resumeAfterHide = !els.video.paused || !!s.buffering;
      if (!isLive() && els.video.currentTime > 0) s.startAt = els.video.currentTime * 1000;
      save();
      clearTimeout(s.pending);
      release();
    } else if (!s.error && s.urls.length) {
      load();
      if (!resumeAfterHide) els.video.pause();
      showControls();
    }
  }

  R.player = { open: open, close: close, key: key, visibility: visibility, get isOpen() { return !!s; } };
})(window);
