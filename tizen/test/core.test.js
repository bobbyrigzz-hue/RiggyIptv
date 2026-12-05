'use strict';
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const core = require('../app/js/core.js');
const pairing = require('../app/js/pairing.js');

test('SHA-1 ids match the platform implementation', () => {
  ['', 'a', 'abc', 'http://example.com/live/1.ts', 'Ünïcode ✓ 日本', 'x'.repeat(55), 'x'.repeat(56), 'x'.repeat(64), 'y'.repeat(5000)].forEach((s) => {
    assert.strictEqual(core.sha1Hex(s), crypto.createHash('sha1').update(s, 'utf8').digest('hex'), 'length ' + s.length);
  });
  assert.strictEqual(core.stableId('abc').length, 20);
});

test('M3U: attributes, quoted commas, groups, headers and guide address', () => {
  const r = core.parseM3u('﻿#EXTM3U url-tvg="http://g.example/a.xml,http://g.example/b.xml"\r\n' +
    '#EXTINF:-1 tvg-id="one" tvg-logo="http://i.example/1.png" group-title="News, World",Channel, One\r\n' +
    'http://s.example/live/u/p/1.ts|User-Agent=Foo\r\n' +
    '#EXTINF:-1,\r\n#EXTGRP:Extra\r\nhttp://s.example/two.m3u8\r\n\r\nhttp://s.example/bare\r\n');
  assert.strictEqual(r.epgUrl, 'http://g.example/a.xml');
  assert.strictEqual(r.entries.length, 3);
  assert.deepStrictEqual(r.entries[0], { name: 'Channel, One', url: 'http://s.example/live/u/p/1.ts', group: 'News, World', logo: 'http://i.example/1.png', tvgId: 'one' });
  assert.strictEqual(r.entries[1].name, 'Channel');
  assert.strictEqual(r.entries[1].group, 'Extra');
  assert.strictEqual(r.entries[2].name, 'bare');
});

test('M3U entries split into live, movies and grouped series', () => {
  const entries = [
    ['News', 'http://s.example/live/a.ts'], ['A Film (2019)', 'http://s.example/films/a.mp4'],
    ['Show S01E02 Second', 'http://s.example/series/b.mp4'], ['Show S01E01 - First', 'http://s.example/series/a.mp4'],
    ['Show S02E01', 'http://s.example/series/c.mp4'], ['News again', 'http://s.example/live/a.ts']
  ].map(([name, url]) => ({ name, url, group: '', logo: '', tvgId: '' }));
  const lib = core.toLibrary('p', { entries, epgUrl: '' });
  assert.strictEqual(lib.live.items.length, 2);
  assert.notStrictEqual(lib.live.items[0].ref.id, lib.live.items[1].ref.id, 'the same address twice still gets two ids');
  assert.strictEqual(lib.movies.items[0].year, '2019');
  assert.strictEqual(lib.series.items.length, 1);
  assert.strictEqual(lib.series.items[0].name, 'Show');
  const seasons = lib.seasons[lib.series.items[0].ref.id];
  assert.deepStrictEqual(seasons.map((s) => s.number), [1, 2]);
  assert.deepStrictEqual(seasons[0].episodes.map((e) => e.title), ['First', 'Second']);
});

test('Xtream addresses are normalised and logins encoded', () => {
  assert.strictEqual(core.normalizeServer(' http://h.example:8080/player_api.php?username=a '), 'http://h.example:8080');
  assert.strictEqual(core.normalizeServer('h.example/'), 'h.example');
  assert.deepStrictEqual(core.parseGetPhpLink('http://h.example/get.php?username=a%40b&password=c+d&type=m3u_plus'), { server: 'http://h.example', username: 'a@b', password: 'c d' });
  assert.strictEqual(core.parseGetPhpLink('http://h.example/list.m3u'), null);
  const x = core.xtream('http://h.example', 'a b', "p/&'");
  assert.strictEqual(x.liveUrl('5', 'm3u8'), 'http://h.example/live/a+b/p%2F%26%27/5.m3u8');
  assert.ok(x.apiUrl('get_live_streams').endsWith('&action=get_live_streams'));
});

test('live formats: automatic prefers HLS when the account allows it', () => {
  assert.deepStrictEqual(core.liveExtensions('auto', []), ['m3u8', 'ts']);
  assert.deepStrictEqual(core.liveExtensions('auto', ['ts']), ['ts', 'm3u8']);
  assert.deepStrictEqual(core.liveExtensions('ts', ['m3u8']), ['ts', 'm3u8']);
});

test('login replies', () => {
  const ok = core.parseAuth({ user_info: { auth: 1, status: 'Active', exp_date: '4102444800', allowed_output_formats: ['ts'] } });
  assert.strictEqual(ok.expiresAt, 4102444800000);
  assert.throws(() => core.parseAuth({ user_info: { auth: 0 } }), /Login refused/);
  assert.throws(() => core.parseAuth({ user_info: { auth: 1, exp_date: '1000' } }), /expired/);
  assert.throws(() => core.parseAuth({ user_info: { auth: 1, status: 'Banned' } }), /disabled/);
  assert.throws(() => core.parseAuth('<html>'), /Xtream/);
});

test('catalogue replies tolerate untidy panels', () => {
  const cats = core.parseCategories([{ category_id: 1, category_name: 'News' }]);
  const live = core.parseLive([{ stream_id: 7, name: ' A ', category_id: '1' }, { stream_id: 7, name: 'dup' }, null, { name: 'no id' }], 'p', cats);
  assert.strictEqual(live.items.length, 1);
  assert.strictEqual(live.items[0].name, 'A');
  assert.deepStrictEqual(live.groups, ['News']);
  assert.deepStrictEqual(core.parseMovies({ error: true }, 'p', cats).items, []);
  const series = core.parseSeries([{ series_id: 1, name: 'S', releaseDate: '2020-02-02', rating: 8 }], 'p', cats);
  assert.strictEqual(series.items[0].year, '2020');
});

test('episodes in all three shapes', () => {
  const e = (id, season, n) => ({ id, season, episode_num: n, title: 'T' + id });
  [{ 1: [e(2, 1, 2), e(1, 1, 1)], 2: [e(3, 2, 1)] }, [[e(2, 1, 2), e(1, 1, 1)], [e(3, 2, 1)]], [e(2, 1, 2), e(1, 1, 1), e(3, 2, 1)]].forEach((episodes) => {
    const s = core.parseSeriesInfo({ episodes }, 'p');
    assert.deepStrictEqual(s.map((x) => x.number), [1, 2]);
    assert.deepStrictEqual(s[0].episodes.map((x) => x.ref.id), ['1', '2']);
  });
});

test('guide text', () => {
  const b64 = (s) => Buffer.from(s, 'utf8').toString('base64');
  assert.strictEqual(core.decodeIfEncoded(b64('Évening news')), 'Évening news');
  assert.strictEqual(core.decodeIfEncoded('Plain words'), 'Plain words');
  const list = core.parseShortEpg({ epg_listings: [{ start_timestamp: '20', stop_timestamp: '30', title: b64('Later') }, { start_timestamp: '10', stop_timestamp: '20', title: b64('First') }] });
  assert.deepStrictEqual(list.map((p) => p.title), ['First', 'Later']);
});

test('error messages never contain logins', () => {
  const url = 'http://u:pw@h.example/live/alice/hunter22/1.ts?username=alice&password=hunter22';
  const out = core.redact(url, ['alice', 'hunter22']);
  assert.ok(!/alice|hunter22|pw@/.test(out), out);
  const e = new Error('failed for ' + url);
  assert.ok(!/alice|hunter22/.test(core.friendlyError(e, ['alice', 'hunter22'])));
  assert.match(core.friendlyError(new core.HttpError(403)), /refused/);
});

test('history, favourites, resume and search', () => {
  const ref = (id) => core.makeRef('p', core.KIND.MOVIE, id);
  let history = [];
  for (let i = 0; i < 70; i++) history = core.upsertHistory(history, { ref: ref(i) });
  history = core.upsertHistory(history, { ref: ref(65) });
  assert.strictEqual(history.length, 60);
  assert.strictEqual(history[0].ref.id, '65');
  const fav = core.toggleFavourite([], { ref: ref(1) });
  assert.strictEqual(core.toggleFavourite(fav, { ref: ref(1) }).length, 0);
  assert.strictEqual(core.resumePosition({ positionMs: 10000, durationMs: 600000 }), 0);
  assert.strictEqual(core.resumePosition({ positionMs: 90000, durationMs: 600000 }), 90000);
  assert.strictEqual(core.resumePosition({ positionMs: 590000, durationMs: 600000 }), 0);
  assert.ok(core.matcher('amelie PARIS')('Amélie in Paris'));
  assert.strictEqual(core.formatDuration(3661000), '1:01:01');
});

test('add from phone: what the phone page encrypts, the TV decrypts', async () => {
  const source = fs.readFileSync(path.join(__dirname, '../../docs/add/pair.js'));
  const phone = await import('data:text/javascript;base64,' + source.toString('base64'));
  const tv = await pairing.generate();
  assert.match(tv.topic, /^rgy[0-9a-f]{32}$/);
  assert.match(tv.code, /^RIG-[2-9A-Z]{4}-[2-9A-Z]{4}$/);
  const fragment = phone.parseFragment(new URL(pairing.link('https://example.com/add/', tv)).hash);
  assert.deepStrictEqual(fragment, { topic: tv.topic, key: tv.pub, code: tv.code });
  const sent = { type: 'xtream', name: 'Home', server: 'http://h.example', username: 'ü', password: 'p w&' };
  const message = await phone.encryptPlaylist(tv.pub, sent);
  const got = pairing.parsePlaylist(await pairing.decrypt(tv, message));
  assert.strictEqual(got.password, 'p w&');
  assert.strictEqual(got.username, 'ü');
  const other = await pairing.generate();
  await assert.rejects(pairing.decrypt(other, message), 'another TV cannot read it');
  assert.throws(() => pairing.parsePlaylist('{"type":"m3u","url":"file:///etc/passwd"}'), /invalid playlist link/);
});
