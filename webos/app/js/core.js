/*
 * RiggyIPTV for LG webOS: pure logic (no DOM, no network). A port of the Android app's core/ package.
 * Plain ES2016 only: webOS TV 4.x runs Chromium 53 (no async/await, Object.entries or padStart).
 */
(function (root) {
  'use strict';
  const R = root.Riggy || (root.Riggy = {});

  const KIND = { LIVE: 'LIVE', MOVIE: 'MOVIE', SERIES: 'SERIES', EPISODE: 'EPISODE' };
  const HISTORY_LIMIT = 60;

  function UserError(message) {
    this.name = 'UserError';
    this.message = message;
  }
  UserError.prototype = Object.create(Error.prototype);

  function HttpError(status) {
    this.name = 'HttpError';
    this.status = status;
    this.message = 'HTTP ' + status;
  }
  HttpError.prototype = Object.create(Error.prototype);

  // ---------- redaction and error messages ----------

  function redact(input, secrets) {
    let s = String(input == null ? '' : input);
    s = s.replace(/\b(username|password|user|pass|pwd|token|auth)=([^&\s"']+)/gi, '$1=***');
    s = s.replace(/\/(live|movie|series|timeshift)\/([^/\s]+)\/([^/\s]+)\//gi, '/$1/***/***/');
    s = s.replace(/:\/\/[^/@\s]+@/g, '://***@');
    (secrets || []).forEach(function (x) {
      if (x && x.length >= 3) s = s.split(x).join('***');
    });
    return s;
  }

  function friendlyError(e, secrets) {
    let msg;
    if (e && e.name === 'UserError') msg = e.message;
    else if (e && e.name === 'HttpError') {
      const c = e.status;
      if (c === 401 || c === 403) msg = 'The provider refused access (HTTP ' + c + '). The account may have expired, the details may be wrong, or too many devices are connected.';
      else if (c === 404) msg = "The address wasn't found on the server (HTTP 404). Check the URL.";
      else if (c === 429) msg = 'The provider is limiting requests (HTTP 429). Wait a minute and try again.';
      else if (c >= 500) msg = "The provider's server had a problem (HTTP " + c + '). Try again later.';
      else msg = 'The server answered with HTTP ' + c + '.';
    } else if (e && e.name === 'TimeoutError') msg = 'The server took too long to respond. Your connection or the provider may be slow; try again.';
    else if (e && e.name === 'NetworkError') msg = "Couldn't connect to the server. Check the address and your internet connection.";
    else if (e && e.name === 'SyntaxError') msg = 'The server sent an unexpected response. Check that this is an Xtream Codes server address.';
    else msg = 'Something went wrong inside RiggyIPTV' + (e && e.message ? ': ' + e.message : '.');
    return redact(msg, secrets);
  }

  // ---------- ids ----------

  const utf8Bytes = function (text) { return new TextEncoder().encode(String(text)); };

  /** SHA-1, synchronous, used only to make short stable ids for M3U items. */
  function sha1Hex(text) {
    const data = utf8Bytes(text);
    const len = data.length;
    const words = new Int32Array((((len + 8) >> 6) + 1) * 16);
    for (let i = 0; i < len; i++) words[i >> 2] |= data[i] << (24 - (i % 4) * 8);
    words[len >> 2] |= 0x80 << (24 - (len % 4) * 8);
    words[words.length - 1] = len * 8;
    const w = new Int32Array(80);
    let h0 = 0x67452301, h1 = 0xefcdab89 | 0, h2 = 0x98badcfe | 0, h3 = 0x10325476, h4 = 0xc3d2e1f0 | 0;
    const rol = function (x, n) { return (x << n) | (x >>> (32 - n)); };
    for (let off = 0; off < words.length; off += 16) {
      let a = h0, b = h1, c = h2, d = h3, e = h4;
      for (let t = 0; t < 80; t++) {
        w[t] = t < 16 ? words[off + t] : rol(w[t - 3] ^ w[t - 8] ^ w[t - 14] ^ w[t - 16], 1);
        let f, k;
        if (t < 20) { f = (b & c) | (~b & d); k = 0x5a827999; }
        else if (t < 40) { f = b ^ c ^ d; k = 0x6ed9eba1; }
        else if (t < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8f1bbcdc | 0; }
        else { f = b ^ c ^ d; k = 0xca62c1d6 | 0; }
        const tmp = (rol(a, 5) + f + e + k + w[t]) | 0;
        e = d; d = c; c = rol(b, 30); b = a; a = tmp;
      }
      h0 = (h0 + a) | 0; h1 = (h1 + b) | 0; h2 = (h2 + c) | 0; h3 = (h3 + d) | 0; h4 = (h4 + e) | 0;
    }
    return [h0, h1, h2, h3, h4].map(function (h) { return ('00000000' + (h >>> 0).toString(16)).slice(-8); }).join('');
  }

  const stableId = function (text) { return sha1Hex(text).slice(0, 20); };

  const refKey = function (ref) { return ref.playlistId + '|' + ref.kind + '|' + ref.id; };

  function makeRef(playlistId, kind, id, ext, directUrl) {
    return { playlistId: playlistId, kind: kind, id: String(id), ext: ext || '', directUrl: directUrl || '' };
  }

  /** Groups in first-seen order, which matches the provider's own ordering. */
  function orderedGroups(items) {
    const seen = new Set();
    const out = [];
    for (const it of items) {
      if (!seen.has(it.group)) { seen.add(it.group); out.push(it.group); }
    }
    return out;
  }

  function uniqueByKey(items) {
    const seen = new Set();
    return items.filter(function (it) {
      const k = refKey(it.ref);
      if (seen.has(k)) return false;
      seen.add(k);
      return true;
    });
  }

  // ---------- M3U ----------

  function separatorIndex(line) {
    let quoted = false;
    for (let i = 0; i < line.length; i++) {
      const c = line.charAt(i);
      if (c === '"') quoted = !quoted;
      else if (c === ',' && !quoted) return i;
    }
    return -1;
  }

  function attributes(text) {
    const out = {};
    const re = /([A-Za-z0-9_-]+)="([^"]*)"/g;
    let m;
    while ((m = re.exec(text))) out[m[1].toLowerCase()] = m[2].trim();
    return out;
  }

  function nameFromUrl(url) {
    const path = url.split('?')[0].replace(/\/+$/, '');
    return path.slice(path.lastIndexOf('/') + 1) || 'Stream';
  }

  function extensionOf(url) {
    const path = url.split('?')[0];
    const last = path.slice(path.lastIndexOf('/') + 1);
    const dot = last.lastIndexOf('.');
    return dot >= 0 ? last.slice(dot + 1) : '';
  }

  function parseM3u(text) {
    const lines = String(text).replace(/^﻿/, '').split('\n');
    const entries = [];
    let epgUrl = '', pending = null, extGroup = '';
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      if (!line) continue;
      const upper = line.slice(0, 11).toUpperCase();
      if (upper.indexOf('#EXTM3U') === 0) {
        const a = attributes(line);
        const tvg = a['url-tvg'] || a['x-tvg-url'] || a['tvg-url'] || '';
        if (!epgUrl && tvg) epgUrl = tvg.split(',')[0].trim();
      } else if (upper.indexOf('#EXTINF') === 0) {
        const sep = separatorIndex(line);
        const a = attributes(sep >= 0 ? line.slice(0, sep) : line);
        const title = sep >= 0 ? line.slice(sep + 1).trim() : '';
        pending = {
          name: title || a['tvg-name'] || 'Channel',
          group: a['group-title'] || '',
          logo: a['tvg-logo'] || a.logo || '',
          tvgId: a['tvg-id'] || ''
        };
        extGroup = '';
      } else if (upper.indexOf('#EXTGRP:') === 0) {
        extGroup = line.slice(line.indexOf(':') + 1).trim();
      } else if (line.charAt(0) !== '#') {
        // "url|User-Agent=x" headers can't be applied by a TV web player, so only the URL is kept.
        const url = line.split('|')[0];
        const base = pending || { name: nameFromUrl(url), group: '', logo: '', tvgId: '' };
        entries.push({ name: base.name, url: url, group: base.group || extGroup, logo: base.logo, tvgId: base.tvgId });
        pending = null; extGroup = '';
      }
    }
    return { entries: entries, epgUrl: epgUrl };
  }

  const VOD_EXTENSIONS = ['mp4', 'mkv', 'avi', 'mov', 'webm', 'm4v', 'wmv', 'flv'];

  function kindOf(url) {
    const lower = url.toLowerCase().split('?')[0];
    if (lower.indexOf('/movie/') >= 0) return KIND.MOVIE;
    if (lower.indexOf('/series/') >= 0) return KIND.EPISODE;
    if (lower.indexOf('/live/') >= 0) return KIND.LIVE;
    return VOD_EXTENSIONS.indexOf(extensionOf(lower)) >= 0 ? KIND.MOVIE : KIND.LIVE;
  }

  function yearOf(name) {
    const m = /\(((19|20)\d{2})\)/.exec(name);
    return m ? m[1] : '';
  }

  /** Splits parsed entries into live / movies / series (episodes grouped by "Name S01E02" titles). */
  function toLibrary(playlistId, result) {
    const episodeRe = /^(.*?)[\s._\-|:]*[Ss](\d{1,2})[\s._\-]*[Ee](\d{1,3})\b(.*)$/;
    const channels = [], movies = [];
    const seriesMap = new Map();
    const seen = new Map();
    let number = 0;
    for (const e of result.entries) {
      const base = stableId(e.url);
      const n = seen.get(base) || 0;
      seen.set(base, n + 1);
      const id = n === 0 ? base : base + '-' + n;
      const kind = kindOf(e.url);
      const ref = makeRef(playlistId, kind, id, extensionOf(e.url), e.url);
      if (kind === KIND.LIVE) {
        number++;
        channels.push({ ref: ref, name: e.name, group: e.group || 'Uncategorised', logo: e.logo, epgId: e.tvgId, number: number });
      } else if (kind === KIND.MOVIE) {
        movies.push({ ref: ref, name: e.name, group: e.group || 'Movies', poster: e.logo, rating: '', year: yearOf(e.name), plot: '' });
      } else {
        const m = episodeRe.exec(e.name);
        const matched = m ? m[1].trim().replace(/[-|:.]+$/, '').trim() : '';
        const seriesName = matched || e.group || 'Series';
        const season = m ? parseInt(m[2], 10) : 1;
        let s = seriesMap.get(seriesName);
        if (!s) { s = { group: e.group || 'Series', poster: e.logo, seasons: new Map() }; seriesMap.set(seriesName, s); }
        let list = s.seasons.get(season);
        if (!list) { list = []; s.seasons.set(season, list); }
        const num = m ? parseInt(m[3], 10) : list.length + 1;
        const rest = m ? m[4].trim().replace(/^[-:|.]+/, '').trim() : '';
        list.push({ ref: ref, title: rest || 'Episode ' + num, season: season, number: num, image: e.logo, plot: '' });
      }
    }
    const series = [], seasons = {};
    seriesMap.forEach(function (s, name) {
      const sid = stableId('series:' + name);
      series.push({ ref: makeRef(playlistId, KIND.SERIES, sid), name: name, group: s.group, poster: s.poster, rating: '', year: '', plot: '' });
      seasons[sid] = Array.from(s.seasons.keys()).sort(function (a, b) { return a - b; }).map(function (k) {
        return { number: k, name: 'Season ' + k, episodes: s.seasons.get(k).sort(function (a, b) { return a.number - b.number; }) };
      });
    });
    return {
      live: { items: channels, groups: orderedGroups(channels) },
      movies: { items: movies, groups: orderedGroups(movies) },
      series: { items: series, groups: orderedGroups(series) },
      seasons: seasons,
      epgUrl: result.epgUrl
    };
  }

  // ---------- Xtream Codes ----------

  const str = function (v) { return v == null || typeof v === 'object' ? '' : String(v); };
  const num = function (v, d) { const n = parseFloat(v); return isFinite(n) ? n : (d || 0); };
  const int = function (v, d) { return Math.trunc(num(v, d)); };
  const list = function (v) { return Array.isArray(v) ? v : []; };

  function normalizeServer(input) {
    let s = String(input).trim();
    ['/player_api.php', '/get.php', '/xmltv.php', '/panel_api.php'].forEach(function (suffix) {
      const i = s.toLowerCase().indexOf(suffix);
      if (i >= 0) s = s.slice(0, i);
    });
    return s.split('?')[0].replace(/\/+$/, '');
  }

  const hasScheme = function (s) { return /^\s*https?:\/\//i.test(s); };

  function decodeParam(s) {
    try { return decodeURIComponent(s.replace(/\+/g, ' ')); } catch (e) { return ''; }
  }

  /** Recognises an Xtream "get.php?username=..&password=.." M3U link so it can be added as Xtream instead. */
  function parseGetPhpLink(url) {
    const t = String(url).trim();
    const i = t.toLowerCase().indexOf('/get.php');
    if (i < 0 || !hasScheme(t)) return null;
    const q = t.indexOf('?');
    const params = {};
    (q >= 0 ? t.slice(q + 1) : '').split('&').forEach(function (p) {
      const eq = p.indexOf('=');
      if (eq > 0) params[p.slice(0, eq).toLowerCase()] = decodeParam(p.slice(eq + 1));
    });
    if (!params.username || !params.password) return null;
    return { server: t.slice(0, i), username: params.username, password: params.password };
  }

  /** Encodes like Java's URLEncoder, so the same logins work on both apps. */
  function enc(s) {
    return encodeURIComponent(s).replace(/[!'()~]/g, function (c) { return '%' + c.charCodeAt(0).toString(16).toUpperCase(); }).replace(/%20/g, '+');
  }

  function xtream(server, username, password) {
    const base = normalizeServer(server);
    const path = enc(username) + '/' + enc(password);
    return {
      base: base,
      apiUrl: function (action, extra) {
        return base + '/player_api.php?username=' + enc(username) + '&password=' + enc(password) + (action ? '&action=' + action : '') + (extra || '');
      },
      liveUrl: function (id, ext) { return base + '/live/' + path + '/' + id + '.' + (ext || 'ts'); },
      movieUrl: function (id, ext) { return base + '/movie/' + path + '/' + id + '.' + (ext || 'mp4'); },
      episodeUrl: function (id, ext) { return base + '/series/' + path + '/' + id + '.' + (ext || 'mp4'); }
    };
  }

  /**
   * Live containers to try, best first. webOS plays HLS natively, so "auto" prefers it whenever the
   * account allows it, and falls back to MPEG-TS.
   */
  function liveExtensions(setting, allowed) {
    const a = (allowed || []).map(function (x) { return x.toLowerCase(); });
    if (setting === 'ts') return ['ts', 'm3u8'];
    if (setting === 'm3u8') return ['m3u8', 'ts'];
    if (!a.length || a.indexOf('m3u8') >= 0) return ['m3u8', 'ts'];
    return ['ts', 'm3u8'];
  }

  const NOT_XTREAM = "The server didn't answer like an Xtream Codes server. Check the server address, including the port (for example http://example.com:8080).";

  function formatDate(ms) {
    const d = new Date(ms);
    return d.getDate() + ' ' + ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.getMonth()] + ' ' + d.getFullYear();
  }

  function parseAuth(v, now) {
    const info = v && v.user_info;
    if (!info || typeof info !== 'object') throw new UserError(NOT_XTREAM);
    if (int(info.auth) !== 1) throw new UserError('Login refused. Check the username and password from your provider.');
    const status = str(info.status);
    const exp = num(info.exp_date);
    const expiresAt = exp > 0 ? exp * 1000 : 0;
    if (/^expired$/i.test(status) || (expiresAt > 0 && expiresAt < (now || Date.now()))) {
      throw new UserError('This provider account has expired' + (expiresAt > 0 ? ' (' + formatDate(expiresAt) + ')' : '') + '. Contact your provider to renew it.');
    }
    if (/^(banned|disabled)$/i.test(status)) throw new UserError('Your provider has disabled this account (' + status + ').');
    return { status: status || 'Active', expiresAt: expiresAt, allowedFormats: list(info.allowed_output_formats).map(str).filter(Boolean) };
  }

  function parseCategories(v) {
    const out = new Map();
    list(v).forEach(function (c) {
      const id = str(c && c.category_id);
      if (id) out.set(id, str(c.category_name) || 'Other');
    });
    return out;
  }

  function categoryOf(item, cats, fallback) {
    const id = str(item.category_id) || str(list(item.category_ids)[0]);
    return cats.get(id) || fallback;
  }

  function ratingOf(v) {
    const d = num(v);
    return d > 0 ? (d % 1 === 0 ? String(d) : d.toFixed(1)) : '';
  }

  /** Non-array replies (an error object, or empty) yield nothing, as on Android. */
  function mapItems(v, fn) {
    const out = [];
    list(v).forEach(function (x) {
      if (x && typeof x === 'object') { const r = fn(x); if (r) out.push(r); }
    });
    const unique = uniqueByKey(out);
    return { items: unique, groups: orderedGroups(unique) };
  }

  function parseLive(v, pid, cats) {
    return mapItems(v, function (x) {
      const id = str(x.stream_id);
      if (!id) return null;
      return {
        ref: makeRef(pid, KIND.LIVE, id), name: (str(x.name) || 'Channel ' + id).trim(), group: categoryOf(x, cats, 'Live TV'),
        logo: str(x.stream_icon), epgId: str(x.epg_channel_id), number: int(x.num)
      };
    });
  }

  function parseMovies(v, pid, cats) {
    return mapItems(v, function (x) {
      const id = str(x.stream_id);
      if (!id) return null;
      const name = (str(x.name) || 'Movie ' + id).trim();
      return {
        ref: makeRef(pid, KIND.MOVIE, id, str(x.container_extension) || 'mp4'), name: name, group: categoryOf(x, cats, 'Movies'),
        poster: str(x.stream_icon), rating: ratingOf(x.rating), year: str(x.year) || yearOf(name), plot: str(x.plot)
      };
    });
  }

  function parseSeries(v, pid, cats) {
    return mapItems(v, function (x) {
      const id = str(x.series_id);
      if (!id) return null;
      const release = str(x.releaseDate) || str(x.release_date);
      return {
        ref: makeRef(pid, KIND.SERIES, id), name: (str(x.name) || 'Series ' + id).trim(), group: categoryOf(x, cats, 'Series'),
        poster: str(x.cover), rating: ratingOf(x.rating), year: /^\d{4}/.test(release) ? release.slice(0, 4) : '', plot: str(x.plot)
      };
    });
  }

  /** Panels return episodes as {"1":[...]}, as [[...],[...]] or as a flat list; all three are handled. */
  function parseSeriesInfo(v, pid) {
    const names = new Map();
    list(v && v.seasons).forEach(function (s) {
      const n = int(s && s.season_number, -1);
      if (n >= 0 && str(s.name)) names.set(n, str(s.name));
    });
    const bySeason = new Map();
    const seen = new Set();
    function add(e, hint) {
      if (!e || typeof e !== 'object') return;
      const id = str(e.id);
      if (!id || seen.has(id)) return;
      seen.add(id);
      const info = e.info && typeof e.info === 'object' ? e.info : {};
      let season = int(e.season, hint);
      if (season <= 0 && hint > 0) season = hint;
      const n = int(e.episode_num);
      if (!bySeason.has(season)) bySeason.set(season, []);
      bySeason.get(season).push({
        ref: makeRef(pid, KIND.EPISODE, id, str(e.container_extension) || 'mp4'), title: str(e.title).trim() || 'Episode ' + n,
        season: season, number: n, plot: str(info.plot), image: str(info.movie_image) || str(info.cover_big)
      });
    }
    const eps = v && v.episodes;
    if (Array.isArray(eps)) {
      eps.forEach(function (x, i) {
        if (Array.isArray(x)) x.forEach(function (e) { add(e, i + 1); });
        else add(x, 0);
      });
    } else if (eps && typeof eps === 'object') {
      Object.keys(eps).forEach(function (k) { list(eps[k]).forEach(function (e) { add(e, int(k)); }); });
    }
    return Array.from(bySeason.keys()).sort(function (a, b) { return a - b; }).map(function (n) {
      return {
        number: n, name: names.get(n) || (n === 0 ? 'Specials' : 'Season ' + n),
        episodes: bySeason.get(n).sort(function (a, b) { return a.number - b.number; })
      };
    });
  }

  /** Guide titles from Xtream are usually base64; anything that isn't readable base64 text is returned unchanged. */
  function decodeIfEncoded(s) {
    if (!s || !s.trim() || s.trim().indexOf(' ') >= 0) return s || '';
    const clean = s.trim().replace(/[\r\n]/g, '').replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
    if (!/^[A-Za-z0-9+/]+$/.test(clean) || clean.length % 4 === 1) return s;
    try {
      const bin = atob(clean + '==='.slice((clean.length + 3) % 4));
      const text = decodeURIComponent(bin.split('').map(function (c) { return '%' + ('0' + c.charCodeAt(0).toString(16)).slice(-2); }).join(''));
      return !text || /[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(text) ? s : text;
    } catch (e) {
      return s;
    }
  }

  function parseShortEpg(v) {
    return list(v && v.epg_listings).map(function (e) {
      return {
        start: num(e.start_timestamp) * 1000, stop: num(e.stop_timestamp) * 1000,
        title: decodeIfEncoded(str(e.title)).trim() || 'Programme', description: decodeIfEncoded(str(e.description)).trim()
      };
    }).filter(function (p) { return p.start > 0 && p.stop > p.start; }).sort(function (a, b) { return a.start - b.start; });
  }

  // ---------- history, favourites, search ----------

  function upsertHistory(items, entry) {
    const key = refKey(entry.ref);
    return [entry].concat(items.filter(function (x) { return refKey(x.ref) !== key; })).slice(0, HISTORY_LIMIT);
  }

  function toggleFavourite(items, fav) {
    const key = refKey(fav.ref);
    const without = items.filter(function (x) { return refKey(x.ref) !== key; });
    return without.length !== items.length ? without : items.concat([fav]);
  }

  /** Resume only if the item is neither barely started nor nearly finished. */
  function resumePosition(entry) {
    if (!entry || !(entry.durationMs > 0)) return 0;
    if (entry.positionMs < 30000 || entry.positionMs > entry.durationMs * 0.95) return 0;
    return entry.positionMs;
  }

  function fold(s) {
    const t = String(s).toLowerCase();
    return t.normalize ? t.normalize('NFD').replace(/[̀-ͯ]/g, '') : t;
  }

  /** Returns a case- and accent-insensitive "every word of the query" matcher. */
  function matcher(query) {
    const words = fold(query).split(' ').filter(Boolean);
    return function (text) {
      const t = fold(text);
      return words.every(function (w) { return t.indexOf(w) >= 0; });
    };
  }

  function formatDuration(ms) {
    const total = Math.max(0, Math.floor(ms / 1000));
    const h = Math.floor(total / 3600), m = Math.floor(total / 60) % 60, s = total % 60;
    const two = function (n) { return ('0' + n).slice(-2); };
    return (h > 0 ? h + ':' + two(m) : String(m)) + ':' + two(s);
  }

  function formatClock(ms, use24h) {
    const d = new Date(ms);
    const h = d.getHours(), m = ('0' + d.getMinutes()).slice(-2);
    if (use24h) return ('0' + h).slice(-2) + ':' + m;
    return ((h % 12) || 12) + ':' + m + (h < 12 ? ' am' : ' pm');
  }

  R.core = {
    KIND: KIND, UserError: UserError, HttpError: HttpError, redact: redact, friendlyError: friendlyError,
    utf8Bytes: utf8Bytes, sha1Hex: sha1Hex, stableId: stableId, refKey: refKey, makeRef: makeRef, orderedGroups: orderedGroups,
    parseM3u: parseM3u, kindOf: kindOf, toLibrary: toLibrary, extensionOf: extensionOf,
    normalizeServer: normalizeServer, hasScheme: hasScheme, parseGetPhpLink: parseGetPhpLink, xtream: xtream, liveExtensions: liveExtensions,
    parseAuth: parseAuth, parseCategories: parseCategories, parseLive: parseLive, parseMovies: parseMovies, parseSeries: parseSeries,
    parseSeriesInfo: parseSeriesInfo, decodeIfEncoded: decodeIfEncoded, parseShortEpg: parseShortEpg,
    upsertHistory: upsertHistory, toggleFavourite: toggleFavourite, resumePosition: resumePosition, matcher: matcher,
    formatDuration: formatDuration, formatClock: formatClock, formatDate: formatDate
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = R.core;
})(typeof window !== 'undefined' ? window : globalThis);
