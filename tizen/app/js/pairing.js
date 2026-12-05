/*
 * "Add from phone", TV side. Same scheme as docs/add/pair.js and the Android app:
 * ECDH P-256 + HKDF-SHA256 (32 zero-byte salt, info "riggyiptv-pairing-v1") + AES-256-GCM.
 * HKDF is done with HMAC because the oldest supported TV engine may not offer it natively.
 */
(function (root) {
  'use strict';
  const R = root.Riggy || (root.Riggy = {});
  const core = R.core || require('./core.js');

  const INFO = 'riggyiptv-pairing-v1';
  const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'; // no 0/O/1/I
  const RELAY = 'https://ntfy.sh';
  const CURVE = { name: 'ECDH', namedCurve: 'P-256' };

  const cryptoApi = function () { return root.crypto; };
  const subtle = function () { return root.crypto.subtle; };

  function b64urlEncode(bytes) {
    const a = new Uint8Array(bytes);
    let s = '';
    for (let i = 0; i < a.length; i++) s += String.fromCharCode(a[i]);
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  function b64urlDecode(text) {
    const s = String(text).replace(/-/g, '+').replace(/_/g, '/');
    const bin = atob(s + '==='.slice((s.length + 3) % 4));
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  }

  function concat(a, b) {
    const out = new Uint8Array(a.length + b.length);
    out.set(a, 0);
    out.set(b, a.length);
    return out;
  }

  function deviceCodeFor(topic) {
    return subtle().digest('SHA-256', core.utf8Bytes(topic)).then(function (h) {
      const b = new Uint8Array(h);
      let chars = '';
      for (let i = 0; i < 8; i++) chars += ALPHABET.charAt(b[i] % ALPHABET.length);
      return 'RIG-' + chars.slice(0, 4) + '-' + chars.slice(4);
    });
  }

  function hmac(keyBytes, data) {
    return subtle().importKey('raw', keyBytes, { name: 'HMAC', hash: { name: 'SHA-256' } }, false, ['sign'])
      .then(function (k) { return subtle().sign({ name: 'HMAC' }, k, data); })
      .then(function (sig) { return new Uint8Array(sig); });
  }

  /** 32 bytes of HKDF-SHA256 output, which is exactly one expand block. */
  function hkdf32(ikm, info) {
    return hmac(new Uint8Array(32), ikm).then(function (prk) {
      return hmac(prk, concat(core.utf8Bytes(info), new Uint8Array([1])));
    });
  }

  /** Creates this TV's identity: a secret relay topic and a key pair. Stored as plain JSON. */
  function generate() {
    const random = cryptoApi().getRandomValues(new Uint8Array(16));
    const topic = 'rgy' + Array.prototype.map.call(random, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
    return subtle().generateKey(CURVE, true, ['deriveBits']).then(function (pair) {
      return subtle().exportKey('jwk', pair.privateKey);
    }).then(function (jwk) {
      const pub = concat(new Uint8Array([4]), concat(b64urlDecode(jwk.x), b64urlDecode(jwk.y)));
      return deviceCodeFor(topic).then(function (code) {
        return { topic: topic, code: code, priv: { kty: 'EC', crv: 'P-256', x: jwk.x, y: jwk.y, d: jwk.d }, pub: b64urlEncode(pub), since: '' };
      });
    });
  }

  /** Link for the QR code. Everything after '#' stays on the phone. */
  function link(pageUrl, id) {
    return pageUrl + '#t=' + id.topic + '&k=' + id.pub + '&d=' + id.code;
  }

  /** Decrypts a relay message {"v":1,"epk":..,"iv":..,"ct":..} into the playlist JSON text. */
  function decrypt(id, message) {
    return Promise.resolve().then(function () {
      const m = JSON.parse(message);
      if (!m || m.v !== 1) throw new core.UserError('Unsupported message version.');
      const epk = b64urlDecode(m.epk);
      if (epk.length !== 65 || epk[0] !== 4) throw new core.UserError('The phone sent an invalid key.');
      const peer = { kty: 'EC', crv: 'P-256', x: b64urlEncode(epk.subarray(1, 33)), y: b64urlEncode(epk.subarray(33, 65)) };
      return Promise.all([
        subtle().importKey('jwk', id.priv, CURVE, false, ['deriveBits']),
        subtle().importKey('jwk', peer, CURVE, false, [])
      ]).then(function (keys) {
        return subtle().deriveBits({ name: 'ECDH', namedCurve: 'P-256', public: keys[1] }, keys[0], 256);
      }).then(function (shared) {
        return hkdf32(new Uint8Array(shared), INFO);
      }).then(function (raw) {
        return subtle().importKey('raw', raw, { name: 'AES-GCM' }, false, ['decrypt']);
      }).then(function (aes) {
        return subtle().decrypt({ name: 'AES-GCM', iv: b64urlDecode(m.iv), tagLength: 128 }, aes, b64urlDecode(m.ct));
      }).then(function (plain) {
        return new TextDecoder('utf-8').decode(new Uint8Array(plain));
      });
    });
  }

  function parsePlaylist(json) {
    const o = JSON.parse(json) || {};
    const s = function (v) { return typeof v === 'string' ? v : ''; };
    const type = s(o.type).toLowerCase();
    if (type !== 'xtream' && type !== 'm3u') throw new core.UserError('The phone sent an unknown playlist type.');
    const r = {
      type: type, name: s(o.name).trim().slice(0, 60), server: s(o.server).trim(), username: s(o.username).trim(),
      password: s(o.password), url: s(o.url).trim(), epgUrl: s(o.epg).trim()
    };
    if (type === 'xtream' && (!r.server || !r.username || !r.password)) throw new core.UserError('The phone sent an Xtream playlist without a server, username or password.');
    if (type === 'm3u' && !core.hasScheme(r.url)) throw new core.UserError('The phone sent an invalid playlist link.');
    return r;
  }

  /** Turns the relay's newline-delimited JSON into [{id, text}]. */
  function parseRelay(body) {
    const out = [];
    String(body).split('\n').forEach(function (line) {
      if (!line.trim()) return;
      try {
        const o = JSON.parse(line);
        if (o.event === 'message' && o.message) out.push({ id: String(o.id), text: String(o.message) });
      } catch (e) { /* skip a damaged line */ }
    });
    return out;
  }

  const pollUrl = function (id) { return RELAY + '/' + id.topic + '/json?poll=1&since=' + encodeURIComponent(id.since || '12h'); };

  R.pairing = {
    generate: generate, link: link, decrypt: decrypt, parsePlaylist: parsePlaylist, parseRelay: parseRelay, pollUrl: pollUrl,
    deviceCodeFor: deviceCodeFor, b64urlEncode: b64urlEncode, b64urlDecode: b64urlDecode, hkdf32: hkdf32
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = R.pairing;
})(typeof window !== 'undefined' ? window : globalThis);
