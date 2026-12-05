/* Saved data. webOS keeps localStorage privately per app; web apps get no hardware-backed key store. */
(function (root) {
  'use strict';
  const R = root.Riggy || (root.Riggy = {});
  const PREFIX = 'riggy.';
  R.store = {
    get: function (key, fallback) {
      try {
        const raw = root.localStorage.getItem(PREFIX + key);
        return raw == null ? fallback : JSON.parse(raw);
      } catch (e) {
        return fallback;
      }
    },
    set: function (key, value) {
      try {
        root.localStorage.setItem(PREFIX + key, JSON.stringify(value));
        return true;
      } catch (e) {
        return false;
      }
    },
    clear: function () {
      try {
        Object.keys(root.localStorage).forEach(function (k) {
          if (k.indexOf(PREFIX) === 0) root.localStorage.removeItem(k);
        });
      } catch (e) { /* nothing to clear */ }
    }
  };
})(window);
