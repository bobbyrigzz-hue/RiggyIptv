/*
 * Small QR Code encoder (byte mode, error correction level M, versions 1-15), enough for the
 * "Add from phone" link. Written for this app so the LG package has no third-party dependencies.
 */
(function (root) {
  'use strict';
  const R = root.Riggy || (root.Riggy = {});

  // Per version at level M: [error-correction bytes per block, blocks, data bytes, longer blocks, data bytes]
  const BLOCKS = [null,
    [10, 1, 16], [16, 1, 28], [26, 1, 44], [18, 2, 32], [24, 2, 43], [16, 4, 27], [18, 4, 31], [22, 2, 38, 2, 39],
    [22, 3, 36, 2, 37], [26, 4, 43, 1, 44], [30, 1, 50, 4, 51], [22, 6, 36, 2, 37], [22, 8, 37, 1, 38], [24, 4, 40, 5, 41],
    [24, 5, 41, 5, 42]];
  const ALIGN = [null, [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50],
    [6, 30, 54], [6, 32, 58], [6, 34, 62], [6, 26, 46, 66], [6, 26, 48, 70]];

  const EXP = new Uint8Array(512), LOG = new Uint8Array(256);
  (function () {
    let x = 1;
    for (let i = 0; i < 255; i++) {
      EXP[i] = x; LOG[x] = i;
      x <<= 1;
      if (x & 0x100) x ^= 0x11d;
    }
    for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255];
  })();
  const mul = function (a, b) { return a && b ? EXP[LOG[a] + LOG[b]] : 0; };

  function generator(n) {
    let g = [1];
    for (let i = 0; i < n; i++) {
      const next = new Array(g.length + 1).fill(0);
      for (let j = 0; j < g.length; j++) {
        next[j] ^= g[j];
        next[j + 1] ^= mul(g[j], EXP[i]);
      }
      g = next;
    }
    return g;
  }

  function errorBytes(data, n) {
    const g = generator(n);
    const rem = new Array(n).fill(0);
    data.forEach(function (byte) {
      const f = byte ^ rem.shift();
      rem.push(0);
      for (let i = 0; i < n; i++) rem[i] ^= mul(g[i + 1], f);
    });
    return rem;
  }

  const dataCapacity = function (v) { const b = BLOCKS[v]; return b[1] * b[2] + (b[3] || 0) * (b[4] || 0); };

  function codewords(bytes) {
    let version = 0;
    for (let v = 1; v < BLOCKS.length; v++) {
      const header = 4 + (v < 10 ? 8 : 16);
      if (header + bytes.length * 8 <= dataCapacity(v) * 8) { version = v; break; }
    }
    if (!version) throw new Error('Text too long for a QR code');
    const bits = [];
    const put = function (value, n) { for (let i = n - 1; i >= 0; i--) bits.push((value >>> i) & 1); };
    put(4, 4);
    put(bytes.length, version < 10 ? 8 : 16);
    for (let i = 0; i < bytes.length; i++) put(bytes[i], 8);
    const capacity = dataCapacity(version) * 8;
    put(0, Math.min(4, capacity - bits.length));
    while (bits.length % 8) bits.push(0);
    for (let pad = 0xec; bits.length < capacity; pad ^= 0xec ^ 0x11) put(pad, 8);
    const data = [];
    for (let i = 0; i < bits.length; i += 8) data.push(parseInt(bits.slice(i, i + 8).join(''), 2));

    const b = BLOCKS[version];
    const blocks = [];
    let at = 0;
    [[b[1], b[2]], [b[3] || 0, b[4] || 0]].forEach(function (group) {
      for (let i = 0; i < group[0]; i++) {
        const d = data.slice(at, at + group[1]);
        at += group[1];
        blocks.push({ d: d, e: errorBytes(d, b[0]) });
      }
    });
    const out = [];
    const longest = Math.max(b[2], b[4] || 0);
    for (let i = 0; i < longest; i++) blocks.forEach(function (x) { if (i < x.d.length) out.push(x.d[i]); });
    for (let i = 0; i < b[0]; i++) blocks.forEach(function (x) { out.push(x.e[i]); });
    return { version: version, bytes: out };
  }

  const MASKS = [
    function (r, c) { return (r + c) % 2 === 0; },
    function (r) { return r % 2 === 0; },
    function (r, c) { return c % 3 === 0; },
    function (r, c) { return (r + c) % 3 === 0; },
    function (r, c) { return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0; },
    function (r, c) { return (r * c) % 2 + (r * c) % 3 === 0; },
    function (r, c) { return ((r * c) % 2 + (r * c) % 3) % 2 === 0; },
    function (r, c) { return ((r + c) % 2 + (r * c) % 3) % 2 === 0; }
  ];

  function bch(value, poly, bits) {
    let v = value << bits;
    const top = function (x) { return 31 - Math.clz32(x); };
    while (v && top(v) >= top(poly)) v ^= poly << (top(v) - top(poly));
    return (value << bits) | v;
  }

  function build(version, bytes, mask) {
    const size = version * 4 + 17;
    const m = [], fixed = [];
    for (let r = 0; r < size; r++) { m.push(new Array(size).fill(0)); fixed.push(new Array(size).fill(false)); }
    const set = function (r, c, v) { m[r][c] = v ? 1 : 0; fixed[r][c] = true; };

    [[0, 0], [0, size - 7], [size - 7, 0]].forEach(function (p) {
      for (let r = -1; r <= 7; r++) {
        for (let c = -1; c <= 7; c++) {
          const y = p[0] + r, x = p[1] + c;
          if (y < 0 || x < 0 || y >= size || x >= size) continue;
          const ring = Math.max(Math.abs(r - 3), Math.abs(c - 3));
          set(y, x, ring !== 2 && ring !== 4);
        }
      }
    });
    const pos = ALIGN[version];
    pos.forEach(function (r) {
      pos.forEach(function (c) {
        if (fixed[r][c]) return;
        for (let y = -2; y <= 2; y++) for (let x = -2; x <= 2; x++) set(r + y, c + x, Math.max(Math.abs(x), Math.abs(y)) !== 1);
      });
    });
    for (let i = 8; i < size - 8; i++) {
      if (!fixed[6][i]) set(6, i, i % 2 === 0);
      if (!fixed[i][6]) set(i, 6, i % 2 === 0);
    }
    const format = bch(mask, 0x537, 10) ^ 0x5412; // level M has the two high format bits 00
    const bit = function (i) { return (format >>> i) & 1; };
    for (let i = 0; i < 15; i++) {
      // copy beside the top-left finder
      if (i < 6) set(i, 8, bit(i));
      else if (i < 8) set(i + 1, 8, bit(i));
      else if (i === 8) set(8, 7, bit(i));
      else set(8, 14 - i, bit(i));
      // split copy beside the other two finders
      if (i < 8) set(8, size - 1 - i, bit(i));
      else set(size - 15 + i, 8, bit(i));
    }
    set(size - 8, 8, true);
    if (version >= 7) {
      const info = bch(version, 0x1f25, 12);
      for (let i = 0; i < 18; i++) {
        const v = (info >>> i) & 1, a = Math.floor(i / 3), b = size - 11 + (i % 3);
        set(a, b, v);
        set(b, a, v);
      }
    }
    let index = 0, up = true;
    for (let right = size - 1; right > 0; right -= 2) {
      if (right === 6) right--;
      for (let k = 0; k < size; k++) {
        const r = up ? size - 1 - k : k;
        for (let j = 0; j < 2; j++) {
          const c = right - j;
          if (fixed[r][c]) continue;
          let v = index < bytes.length * 8 ? (bytes[index >> 3] >>> (7 - (index & 7))) & 1 : 0;
          index++;
          if (MASKS[mask](r, c)) v ^= 1;
          m[r][c] = v;
        }
      }
      up = !up;
    }
    return m;
  }

  function penalty(m) {
    const n = m.length;
    let score = 0, dark = 0;
    for (let pass = 0; pass < 2; pass++) {
      for (let a = 0; a < n; a++) {
        let run = 0, last = -1, line = '';
        for (let b = 0; b < n; b++) {
          const v = pass ? m[b][a] : m[a][b];
          line += v;
          if (v === last) { run++; if (run === 5) score += 3; else if (run > 5) score++; }
          else { last = v; run = 1; }
        }
        for (let i = 0; i + 11 <= n; i++) {
          const s = line.substr(i, 11);
          if (s === '10111010000' || s === '00001011101') score += 40;
        }
      }
    }
    for (let r = 0; r < n; r++) {
      for (let c = 0; c < n; c++) {
        dark += m[r][c];
        if (r && c) { const s = m[r][c] + m[r - 1][c] + m[r][c - 1] + m[r - 1][c - 1]; if (s === 0 || s === 4) score += 3; }
      }
    }
    return score + Math.floor(Math.abs(dark * 20 / (n * n) - 10)) * 10;
  }

  /** Returns a square matrix of 0/1 modules, without the quiet zone. */
  function encode(text) {
    const cw = codewords(new TextEncoder().encode(text));
    let best = null, bestScore = Infinity;
    for (let mask = 0; mask < 8; mask++) {
      const m = build(cw.version, cw.bytes, mask);
      const s = penalty(m);
      if (s < bestScore) { best = m; bestScore = s; }
    }
    return best;
  }

  /** Draws [text] onto a canvas with the standard 4-module quiet zone. */
  function draw(canvas, text) {
    const m = encode(text), n = m.length + 8;
    const scale = Math.max(1, Math.floor(canvas.width / n));
    const offset = Math.floor((canvas.width - scale * m.length) / 2);
    const g = canvas.getContext('2d');
    g.fillStyle = '#fff';
    g.fillRect(0, 0, canvas.width, canvas.height);
    g.fillStyle = '#000';
    m.forEach(function (row, r) {
      row.forEach(function (v, c) { if (v) g.fillRect(offset + c * scale, offset + r * scale, scale, scale); });
    });
  }

  R.qr = { encode: encode, draw: draw };
  if (typeof module !== 'undefined' && module.exports) module.exports = R.qr;
})(typeof window !== 'undefined' ? window : globalThis);
