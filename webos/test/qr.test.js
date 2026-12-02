'use strict';
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('node:crypto');
const qr = require('../app/js/qr.js');

const LINK = 'https://bobbyrigzz-hue.github.io/RiggyIptv/add/#t=rgy0123456789abcdef0123456789abcdef&k=' + 'B'.repeat(87) + '&d=RIG-ABCD-2345';

test('the phone link encodes to a known-good QR code', () => {
  // This matrix was checked with an independent decoder (OpenCV); a change here needs checking again.
  const m = qr.encode(LINK);
  assert.strictEqual(m.length, 57);
  assert.strictEqual(crypto.createHash('sha256').update(m.map((r) => r.join('')).join('\n')).digest('hex'), '7ef317f01f2faa6056f7294f3ed920022a5c258ae74eb1af2b41b5d8b1075de2');
});

test('sizes grow with the text and overlong text is refused', () => {
  assert.strictEqual(qr.encode('a').length, 21);
  assert.strictEqual(qr.encode('a'.repeat(412)).length, 77);
  assert.throws(() => qr.encode('a'.repeat(500)), /too long/);
});
