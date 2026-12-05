/* Start-up, navigation between screens, and the remote control. */
(function (root) {
  'use strict';
  const R = root.Riggy;
  const doc = root.document;
  const core = R.core, ui = R.ui, data = R.data, player = R.player;
  const h = ui.h;

  R.version = '1.0.0';
  // Samsung's Return key is 10009; 461 (LG) is still accepted so the desktop browser tests work.
  R.keys = { BACK: 10009 };

  const RAIL = [['home', 'Home'], ['live', 'Live TV'], ['movies', 'Movies'], ['series', 'Series'], ['favourites', 'Favourites'],
    ['recent', 'Recently Watched'], ['search', 'Search'], ['playlists', 'Playlists'], ['settings', 'Settings']];

  let stack = [entry('home')];
  let leavers = [];
  let token = 0;
  let userMoved = false;
  let content, rail;

  function entry(name, params) { return { name: name, params: params || {}, state: {}, focusKey: '' }; }
  const top = function () { return stack[stack.length - 1]; };

  /** Remembers what was selected, so coming back returns to it. */
  function remember() {
    const el = ui.current;
    if (el && content.contains(el)) top().focusKey = el.getAttribute('data-key') || '';
  }

  function restore() {
    const e = top();
    let target = null;
    if (e.focusKey) {
      Array.prototype.some.call(content.querySelectorAll('[data-key]'), function (el) {
        if (el.getAttribute('data-key') === e.focusKey) { target = el; return true; }
        return false;
      });
    }
    if (!target) {
      const preferred = content.querySelectorAll('[data-autofocus]');
      target = preferred[preferred.length - 1] || content.querySelector('.f');
    }
    if (target) ui.setFocus(target); else ui.ensureFocus();
  }

  const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  function tick() {
    const now = new Date();
    const clock = doc.getElementById('clock');
    clock.firstChild.textContent = core.formatClock(now.getTime(), data.state.settings.use24h);
    clock.lastChild.textContent = DAYS[now.getDay()] + ', ' + now.getDate() + ' ' + MONTHS[now.getMonth()];
  }

  function render() {
    tick();
    leavers.forEach(function (f) { f(); });
    leavers = [];
    const mine = ++token;
    const e = top();
    userMoved = false;
    const ctx = {
      params: e.params,
      state: e.state,
      get focusKey() { return e.focusKey; },
      alive: function () { return mine === token; },
      onLeave: function (f) { if (mine === token) leavers.push(f); else f(); },
      go: go, root: toSection, back: back, tick: tick,
      refresh: function () { if (mine === token) { remember(); render(); } },
      play: play,
      /** Called when content that loaded later is on screen. */
      ready: function () { if (!userMoved && !player.isOpen) restore(); else ui.ensureFocus(); },
      load: function (box, factory, draw) {
        const attempt = function () {
          box.textContent = '';
          box.appendChild(h('div.loading', null, h('div.spin'), h('span', { text: 'Loading…' })));
          factory().then(function (value) {
            if (mine !== token) return;
            box.textContent = '';
            draw(value);
            ctx.ready();
          }).catch(function (err) {
            if (mine !== token) return;
            const p = data.active();
            box.textContent = '';
            const again = ui.button('Try again', attempt, 'primary');
            again.setAttribute('data-autofocus', '');
            box.appendChild(h('div.failure', null, h('p', { text: core.friendlyError(err, data.secrets(p)) }), h('div.row', null, again)));
            ctx.ready();
          });
        };
        // Deferred so the screen is in the document before content is drawn into it.
        Promise.resolve().then(attempt);
      }
    };
    const section = stack.length > 1 ? stack[1].name : 'home';
    Array.prototype.forEach.call(rail.querySelectorAll('.nav'), function (n) { n.classList.toggle('selected', n.getAttribute('data-section') === section); });
    content.textContent = '';
    content.appendChild(R.screens[e.name](ctx));
    restore();
  }

  function go(name, params) {
    remember();
    stack.push(entry(name, params));
    render();
  }

  function toSection(name) {
    remember();
    stack = name === 'home' ? [entry('home')] : [stack[0], entry(name)];
    render();
  }

  function exitApp() {
    ui.dialog('Exit RiggyIPTV?', 'Do you want to close the app?', [{ label: 'Cancel', value: false }, { label: 'Exit', value: true }])
      .then(function (yes) {
        if (!yes) return;
        try { root.tizen.application.getCurrentApplication().exit(); } catch (e) { root.close(); }
      });
  }

  function back() {
    if (ui.dismissDialog()) return;
    if (stack.length > 1) { stack.pop(); render(); return; }
    exitApp();
  }

  function play(queue, index, startAt, onClose) {
    remember();
    player.open(queue, index, startAt, onClose);
  }

  const DIRECTIONS = { 37: 'left', 38: 'up', 39: 'right', 40: 'down' };

  function onKey(e) {
    let code = e.keyCode;
    const typing = doc.activeElement && doc.activeElement.tagName === 'INPUT' ? doc.activeElement : null;
    userMoved = true;
    if (typing) {
      // While typing, everything belongs to the keyboard except the keys that leave the field.
      if (code === 13 || code === R.keys.BACK || code === 27 || code === 38 || code === 40) {
        e.preventDefault();
        typing.blur();
        if (code === 38 || code === 40) ui.move(DIRECTIONS[code]);
      }
      return;
    }
    if (code === 27 || code === 8 || code === 461) code = R.keys.BACK; // desktop keyboards and tests
    if (DIRECTIONS[code] || code === 13 || code === R.keys.BACK) e.preventDefault();
    const dialogOpen = !!doc.querySelector('#dialog .dialog');
    if (player.isOpen && !dialogOpen) { player.key(code); return; }
    if (DIRECTIONS[code]) ui.move(DIRECTIONS[code]);
    else if (code === 13) ui.activate();
    else if (code === R.keys.BACK) back();
    else if (code === 405) { const el = ui.current; if (el && el.onYellow) el.onYellow(); }
  }

  function checkPhoneQuietly() {
    if (top().name === 'add') return;
    data.checkPhone().then(function (r) {
      if (r.added.length) {
        ui.toast('Added ' + r.added.map(function (p) { return p.name; }).join(', ') + ' from your phone');
        if (!player.isOpen && top().name === 'home') render();
      } else if (r.errors.length) ui.toast(r.errors[0]);
    }).catch(function () { /* offline: tried again next time the app is opened */ });
  }

  /** Samsung remotes only send media, channel and colour keys to apps that ask for them. */
  function registerKeys() {
    try {
      const input = root.tizen && root.tizen.tvinputdevice;
      if (!input) return;
      ['MediaPlayPause', 'MediaPlay', 'MediaPause', 'MediaStop', 'MediaRewind', 'MediaFastForward',
        'ChannelUp', 'ChannelDown', 'ColorF2Yellow'].forEach(function (k) {
        try { input.registerKey(k); } catch (e) { /* not on this remote */ }
      });
    } catch (e) { /* not a Samsung TV */ }
  }

  function start() {
    registerKeys();
    content = doc.getElementById('content');
    rail = doc.getElementById('rail');
    RAIL.forEach(function (item) {
      const el = ui.focusable(h('div.nav', { 'data-section': item[0] }, ui.icon(item[0]), h('span', { text: item[1] })), function () { toSection(item[0]); });
      rail.appendChild(el);
    });
    [['search', 'Search'], ['settings', 'Settings']].forEach(function (item) {
      doc.getElementById('tools').appendChild(ui.focusable(h('div.round', { role: 'button', 'aria-label': item[1], 'data-key': 'top:' + item[0] }, ui.icon(item[0])),
        function () { toSection(item[0]); }));
    });
    setInterval(tick, 10000);
    ui.initPointer();
    doc.addEventListener('keydown', onKey);
    doc.addEventListener('mousedown', function () { userMoved = true; });
    doc.addEventListener('visibilitychange', function () {
      player.visibility(doc.hidden);
      if (!doc.hidden) checkPhoneQuietly();
    });
    render();
    checkPhoneQuietly();
  }

  start();
})(window);
