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

  /** A remote image that removes itself if it can't be loaded, leaving the placeholder behind it. */
  function picture(url, cls) {
    const box = h('div.pic.' + (cls || 'logo'));
    if (url && /^(https?:\/\/|data:image\/)/i.test(url)) {
      const img = h('img', { alt: '' });
      img.onerror = function () { if (img.parentNode) img.parentNode.removeChild(img); };
      img.src = url;
      box.appendChild(img);
    }
    return box;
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
    const inSide = function (el) { return !!closest(el, function (n) { return n.id === 'side'; }); };
    const fromSide = inSide(current);
    // Up and down never jump between the side menu and the screen; left and right do that.
    let next = best(current, all.filter(function (el) { return (!zone || !zone.contains(el)) && !(vertical && inSide(el) !== fromSide); }), dir, false);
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
    // The Magic Remote's wheel scrolls whichever list the pointer is over.
    doc.addEventListener('wheel', function (e) {
      const box = closest(e.target, isScroller);
      if (!box) return;
      e.preventDefault();
      const delta = e.deltaY > 0 ? 160 : -160;
      if (box.classList.contains('scroll')) box.scrollTop += delta; else box.scrollLeft += delta;
      box.dispatchEvent(new CustomEvent('rscroll'));
    });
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
    h: h, focusable: focusable, button: button, picture: picture, field: field, lazyList: lazyList, setFocus: setFocus,
    ensureFocus: ensureFocus, move: move, activate: activate, initPointer: initPointer, dialog: dialog, toast: toast,
    get current() { return isFocusValid() ? current : null; },
    dismissDialog: function () { if (closeDialog) { closeDialog(); return true; } return false; }
  };
})(window);
