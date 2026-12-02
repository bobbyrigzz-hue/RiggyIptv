/*
 * DOM helpers and remote-control focus. Everything selectable has class "f", works with the arrows
 * and OK, and with the Magic Remote pointer. Provider text is only ever inserted as text nodes.
 */
(function (root) {
  'use strict';
  const R = root.Riggy;
  const doc = root.document;

  function append(el, child) {
    if (child == null || child === false) return;
    if (Array.isArray(child)) { child.forEach(function (c) { append(el, c); }); return; }
    el.appendChild(typeof child === 'object' ? child : doc.createTextNode(String(child)));
  }

  /** h('div.card.big', {data...}, child, child) */
  function h(spec, props) {
    const parts = spec.split('.');
    const el = doc.createElement(parts[0] || 'div');
    if (parts.length > 1) el.className = parts.slice(1).join(' ');
    if (props) {
      Object.keys(props).forEach(function (k) {
        if (props[k] == null) return;
        if (k === 'text') el.textContent = props[k];
        else if (k.indexOf('on') === 0) el.addEventListener(k.slice(2), props[k]);
        else el.setAttribute(k, props[k]);
      });
    }
    for (let i = 2; i < arguments.length; i++) append(el, arguments[i]);
    return el;
  }

  /** Makes [el] selectable. OK and a pointer click both end up calling [activate]. */
  function focusable(el, activate) {
    el.classList.add('f');
    el.setAttribute('tabindex', '-1');
    if (activate) {
      el.addEventListener('click', function (e) {
        e.stopPropagation();
        activate(e);
      });
    }
    return el;
  }

  function button(label, activate, extra) {
    return focusable(h('div.btn' + (extra ? '.' + extra : ''), { text: label, role: 'button' }), activate);
  }

  const initials = function (title) {
    return String(title || '').split(/[\s\-:|]+/).filter(function (w) { return /^[0-9A-Za-z\u00C0-\u024F\u0370-\u04FF]/.test(w); })
      .slice(0, 2).map(function (w) { return w.charAt(0).toUpperCase(); }).join('') || 'TV';
  };

  /** A remote image over a placeholder with the title's initials. It removes itself if it can't be loaded. */
  function picture(url, cls, title) {
    const box = h('div.pic.' + (cls || 'logo'), null, h('span.initials', { text: initials(title) }));
    if (url && /^(https?:\/\/|data:image\/)/i.test(url)) {
      const img = h('img', { alt: '' });
      img.onload = function () { box.classList.add('loaded'); };
      img.onerror = function () { if (img.parentNode) img.parentNode.removeChild(img); };
      img.src = url;
      box.appendChild(img);
    }
    return box;
  }

  // Line icons on a 24 x 24 grid. Paths listed in SOLID are filled instead of stroked.
  const ICONS = {
    home: ['M3 11.5L12 4l9 7.5', 'M5.5 10v10H10v-6h4v6h4.5V10'],
    live: ['M5.5 8h13A1.5 1.5 0 0 1 20 9.5v9a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 18.500v-9A1.5 1.5 0 0 1 5.5 8z', 'M8.5 3.5L12 7.500l3.5-4'],
    movies: ['M4 10h16v9a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1z', 'M4 10l-.8-3.6 15.5-3.4.8 3.6z', 'M8 5.4l2.4 2.9M13 4.3l2.4 2.9'],
    series: ['M7.500 3.5h9', 'M5.5 6.5h13', 'M4 9.5h16v11H4z', 'M10.5 12.5v5l4.200-2.5z'],
    favourites: ['M12 20s-8-4.800-8-10.600A4.400 4.400 0 0 1 12 6.900a4.400 4.400 0 0 1 8 2.500C20 15.200 12 20 12 20z'],
    recent: ['M4 12a8 8 0 1 0 2.4-5.700', 'M4.2 3.800v4.400h4.4', 'M12 8v4.500l3 2'],
    search: ['M10.500 4a6.500 6.500 0 1 1 0 13 6.500 6.500 0 0 1 0-13z', 'M15.500 15.500L20 20'],
    playlists: ['M9 6.500h11M9 12h11M9 17.500h11', 'M4.500 6.500h.01M4.500 12h.01M4.500 17.500h.01'],
    settings: ['M12 9a3 3 0 1 1 0 6 3 3 0 0 1 0-6z', 'M12 5.500a6.500 6.500 0 1 1 0 13 6.500 6.500 0 0 1 0-13z',
      'M12 2.500v3M12 18.500v3M2.500 12h3M18.500 12h3M5.300 5.300l2.100 2.100M16.600 16.600l2.100 2.100M18.700 5.300l-2.100 2.100M7.400 16.600l-2.100 2.100'],
    add: ['M12 5v14M5 12h14'],
    check: ['M12 3a9 9 0 1 1 0 18 9 9 0 0 1 0-18z', 'M7.800 12.300l2.900 2.900 5.500-5.700'],
    play: ['M8 5v14l11-7z']
  };
  const SOLID = { play: true };

  function icon(name, extra) {
    const NS = 'http://www.w3.org/2000/svg';
    const svg = doc.createElementNS(NS, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('class', 'ic' + (SOLID[name] ? ' solid' : '') + (extra ? ' ' + extra : ''));
    svg.setAttribute('aria-hidden', 'true');
    (ICONS[name] || []).forEach(function (d) {
      const path = doc.createElementNS(NS, 'path');
      path.setAttribute('d', d);
      svg.appendChild(path);
    });
    return svg;
  }

  /** Puts an icon in front of a button's label. */
  function withIcon(el, name) {
    el.insertBefore(icon(name), el.firstChild);
    return el;
  }

  // ---------- focus ----------

  let current = null;

  function layer() {
    return doc.querySelector('#dialog .dialog') || doc.querySelector('#player.open') || doc.getElementById('app');
  }

  function isShown(el) {
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && root.getComputedStyle(el).visibility !== 'hidden';
  }

  function closest(el, test) {
    while (el && el !== doc.body) {
      if (el.nodeType === 1 && test(el)) return el;
      el = el.parentNode;
    }
    return null;
  }

  const zoneOf = function (el) { return closest(el.parentNode, function (n) { return n.hasAttribute('data-zone'); }); };
  const isScroller = function (n) { return n.classList.contains('scroll') || n.classList.contains('scroll-x'); };

  function reveal(el) {
    let p = el.parentNode;
    while (p && p !== doc.body) {
      if (p.nodeType === 1 && isScroller(p)) {
        const r = el.getBoundingClientRect(), b = p.getBoundingClientRect(), pad = 24;
        if (p.classList.contains('scroll')) {
          if (r.top < b.top + pad) p.scrollTop -= b.top + pad - r.top;
          else if (r.bottom > b.bottom - pad) p.scrollTop += r.bottom - (b.bottom - pad);
        } else {
          if (r.left < b.left + pad) p.scrollLeft -= b.left + pad - r.left;
          else if (r.right > b.right - pad) p.scrollLeft += r.right - (b.right - pad);
        }
      }
      p = p.parentNode;
    }
  }

  function setFocus(el, keepScroll) {
    if (!el) return;
    if (current && current !== el) current.classList.remove('focused');
    const changed = current !== el || !el.classList.contains('focused');
    current = el;
    el.classList.add('focused');
    if (doc.activeElement && doc.activeElement.tagName === 'INPUT' && !el.contains(doc.activeElement)) doc.activeElement.blur();
    if (!keepScroll) reveal(el);
    const zone = zoneOf(el);
    if (zone) zone.lastFocus = el;
    if (changed) el.dispatchEvent(new CustomEvent('rfocus', { bubbles: true }));
  }

  const isFocusValid = function () { return !!current && doc.body.contains(current) && layer().contains(current) && isShown(current); };

  function ensureFocus() {
    if (isFocusValid()) return current;
    const scope = layer();
    const preferred = scope.querySelectorAll('[data-autofocus]');
    for (let i = preferred.length - 1; i >= 0; i--) {
      if (isShown(preferred[i])) { setFocus(preferred[i]); return current; }
    }
    const all = Array.prototype.slice.call(scope.querySelectorAll('.f')).filter(isShown);
    const inContent = all.filter(function (el) { return closest(el, function (n) { return n.id === 'content'; }); });
    const target = inContent[0] || all[0];
    if (target) setFocus(target);
    return target;
  }

  /** True if [el] is scrolled out of sight inside a scroll container that [from] isn't part of. */
  function clippedAway(el, from) {
    let p = el.parentNode;
    const r = el.getBoundingClientRect();
    while (p && p !== doc.body) {
      if (p.nodeType === 1 && isScroller(p) && !p.contains(from)) {
        const b = p.getBoundingClientRect();
        if (r.bottom <= b.top + 2 || r.top >= b.bottom - 2 || r.right <= b.left + 2 || r.left >= b.right - 2) return true;
      }
      p = p.parentNode;
    }
    return false;
  }

  function best(from, list, dir, needOverlap) {
    const a = from.getBoundingClientRect();
    const vertical = dir === 'up' || dir === 'down';
    const sign = dir === 'down' || dir === 'right' ? 1 : -1;
    let winner = null, winnerScore = Infinity;
    list.forEach(function (el) {
      if (el === from || !isShown(el) || clippedAway(el, from)) return;
      const b = el.getBoundingClientRect();
      const ac = vertical ? (a.top + a.bottom) / 2 : (a.left + a.right) / 2;
      const bc = vertical ? (b.top + b.bottom) / 2 : (b.left + b.right) / 2;
      if ((bc - ac) * sign <= 1) return;
      const primary = Math.max(0, vertical ? (sign > 0 ? b.top - a.bottom : a.top - b.bottom) : (sign > 0 ? b.left - a.right : a.left - b.right));
      const gap = Math.max(0, vertical ? Math.max(b.left - a.right, a.left - b.right) : Math.max(b.top - a.bottom, a.top - b.bottom));
      if (needOverlap && !vertical && gap > 0) return;
      const offset = Math.abs(vertical ? (b.left + b.right - a.left - a.right) / 2 : (b.top + b.bottom - a.top - a.bottom) / 2);
      const score = primary + gap * 4 + offset * 0.1 + Math.abs(bc - ac) * 0.01;
      if (score < winnerScore) { winner = el; winnerScore = score; }
    });
    return winner;
  }

  function move(dir) {
    if (!isFocusValid()) { ensureFocus(); return; }
    const scope = layer();
    const all = Array.prototype.slice.call(scope.querySelectorAll('.f'));
    const zone = zoneOf(current);
    if (zone) {
      const inside = best(current, all.filter(function (el) { return zone.contains(el); }), dir, true);
      if (inside) { setFocus(inside); return; }
    }
    const vertical = dir === 'up' || dir === 'down';
    const areaOf = function (el) {
      const n = closest(el, function (x) { return x.id === 'side' || x.id === 'top'; });
      return n ? n.id : 'screen';
    };
    const from = areaOf(current);
    // Up and down never leave the screen's content or jump into it from the side menu; left and right do that.
    // The top bar is reached with up from the side menu, and down leads back out of it.
    const reachable = function (el) {
      const to = areaOf(el);
      return !vertical || to === from || (from === 'side' && to === 'top') || (from === 'top' && dir === 'down');
    };
    let next = best(current, all.filter(function (el) { return (!zone || !zone.contains(el)) && reachable(el); }), dir, false);
    if (!next) return;
    // Entering a list returns to where the user was, or to its selected entry.
    const target = zoneOf(next);
    if (target && target !== zone && (dir === 'left' || dir === 'right')) {
      const back = target.lastFocus && target.contains(target.lastFocus) && isShown(target.lastFocus) ? target.lastFocus : null;
      next = target.querySelector('.f.selected') || back || next;
    }
    setFocus(next);
  }

  function activate() {
    if (isFocusValid()) current.click();
    else ensureFocus();
  }

  function initPointer() {
    let x = -1, y = -1;
    doc.addEventListener('mousemove', function (e) {
      // Only real movement counts: a list scrolling under a resting pointer mustn't steal the selection.
      if (e.clientX === x && e.clientY === y) return;
      x = e.clientX; y = e.clientY;
      // While the keyboard is open, a drifting pointer mustn't close it.
      if (doc.activeElement && doc.activeElement.tagName === 'INPUT') return;
      const el = closest(e.target, function (n) { return n.classList.contains('f'); });
      if (el && layer().contains(el) && el !== current) setFocus(el, true);
    });
    // The Magic Remote's wheel scrolls whichever list the pointer is over. Where there is nothing to
    // scroll (a short list, the side menu, or the pointer hidden), it moves the focus up or down instead.
    // Older TVs may send the legacy "mousewheel" event as well as "wheel", so each input is handled once.
    let lastWheel = -1;
    const canScroll = function (n, down) {
      if (!isScroller(n)) return false;
      if (n.classList.contains('scroll')) return down ? n.scrollTop + n.clientHeight < n.scrollHeight - 1 : n.scrollTop > 0;
      return down ? n.scrollLeft + n.clientWidth < n.scrollWidth - 1 : n.scrollLeft > 0;
    };
    const onWheel = function (e) {
      if (e.timeStamp === lastWheel) return;
      const delta = e.deltaY || e.deltaX || -(e.wheelDelta || 0) || e.detail || 0;
      if (!delta) return;
      lastWheel = e.timeStamp;
      e.preventDefault();
      if (doc.getElementById('player').classList.contains('open') && !closeDialog) return;
      const down = delta > 0;
      const box = closest(e.target, function (n) { return canScroll(n, down); });
      if (box && layer().contains(box)) {
        if (box.classList.contains('scroll')) box.scrollTop += down ? 160 : -160; else box.scrollLeft += down ? 160 : -160;
        box.dispatchEvent(new CustomEvent('rscroll'));
      } else {
        move(down ? 'down' : 'up');
      }
    };
    doc.addEventListener('wheel', onWheel);
    doc.addEventListener('mousewheel', onWheel);
  }

  // ---------- long lists ----------

  /** Renders [items] into [box] a chunk at a time, so very large catalogues stay responsive. */
  function lazyList(box, items, render, options) {
    const chunk = (options && options.chunk) || 60;
    let shown = 0;
    function more(upTo) {
      const end = Math.min(items.length, Math.max(upTo || 0, shown + chunk));
      for (; shown < end; shown++) {
        const el = render(items[shown], shown);
        el.setAttribute('data-index', shown);
        box.appendChild(el);
      }
    }
    box.addEventListener('rfocus', function (e) {
      const el = closest(e.target, function (n) { return n.hasAttribute('data-index'); });
      if (el && shown < items.length && Number(el.getAttribute('data-index')) > shown - 18) more();
    });
    const onScroll = function () { if (shown < items.length && box.scrollTop + box.clientHeight > box.scrollHeight - 600) more(); };
    box.addEventListener('rscroll', onScroll);
    more(options && options.upTo);
    return box;
  }

  // ---------- inputs ----------

  /** A text field: OK or a click opens the TV keyboard; Enter, Back, up or down leaves it. */
  function field(label, value, options) {
    const input = h('input', {
      type: (options && options.type) || 'text', placeholder: (options && options.placeholder) || '',
      autocapitalize: 'off', autocomplete: 'off', spellcheck: 'false'
    });
    input.value = value || '';
    const box = focusable(h('div.field', null, h('label', { text: label }), input), function () { input.focus(); });
    input.addEventListener('focus', function () { setFocus(box); });
    box.input = input;
    return box;
  }

  // ---------- dialogs and toasts ----------

  let closeDialog = null;

  function dialog(title, message, choices) {
    return new Promise(function (resolve) {
      const host = doc.getElementById('dialog');
      const before = current;
      const done = function (value) {
        host.textContent = '';
        closeDialog = null;
        if (before && doc.body.contains(before)) setFocus(before); else ensureFocus();
        resolve(value);
      };
      closeDialog = function () { done(null); };
      const buttons = choices.map(function (c, i) {
        const b = button(c.label, function () { done(c.value); }, c.style);
        if (i === 0) b.setAttribute('data-autofocus', '');
        return b;
      });
      host.textContent = '';
      host.appendChild(h('div.dialog', null, h('div.dialog-box', null, h('h2', { text: title }), h('p', { text: message }), h('div.row', null, buttons))));
      ensureFocus();
    });
  }

  let toastTimer = null;

  function toast(message) {
    const t = doc.getElementById('toast');
    t.textContent = message;
    t.classList.add('on');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { t.classList.remove('on'); }, 5000);
  }

  R.ui = {
    h: h, focusable: focusable, button: button, picture: picture, icon: icon, withIcon: withIcon, field: field, lazyList: lazyList, setFocus: setFocus,
    ensureFocus: ensureFocus, move: move, activate: activate, initPointer: initPointer, dialog: dialog, toast: toast,
    get current() { return isFocusValid() ? current : null; },
    dismissDialog: function () { if (closeDialog) { closeDialog(); return true; } return false; }
  };
})(window);
