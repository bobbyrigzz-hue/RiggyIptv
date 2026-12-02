/* Network requests. XMLHttpRequest is used for its timeout support on old TV engines. */
(function (root) {
  'use strict';
  const R = root.Riggy;

  function named(name) {
    const e = new Error(name);
    e.name = name;
    return e;
  }

  function request(url, timeoutMs) {
    return new Promise(function (resolve, reject) {
      const x = new XMLHttpRequest();
      try {
        x.open('GET', String(url).trim(), true);
      } catch (e) {
        reject(new R.core.UserError("That address isn't a valid URL. It should start with http:// or https://."));
        return;
      }
      x.timeout = timeoutMs || 30000;
      x.onload = function () {
        if (x.status >= 200 && x.status < 300) resolve(x.responseText);
        else reject(x.status ? new R.core.HttpError(x.status) : named('NetworkError'));
      };
      x.onerror = function () { reject(named('NetworkError')); };
      x.ontimeout = function () { reject(named('TimeoutError')); };
      try { x.send(); } catch (e) { reject(named('NetworkError')); }
    });
  }

  R.net = {
    text: request,
    json: function (url, timeoutMs) { return request(url, timeoutMs).then(function (t) { return JSON.parse(t); }); }
  };
})(window);
