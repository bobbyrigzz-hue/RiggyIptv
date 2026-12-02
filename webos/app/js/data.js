/* The repository: saved playlists, favourites and history, and catalogues loaded from providers. */
(function (root) {
  'use strict';
  const R = root.Riggy;
  const core = R.core, store = R.store, net = R.net, pairing = R.pairing;
  const KIND = core.KIND;

  const PAIRING_PAGE = 'https://bobbyrigzz-hue.github.io/RiggyIptv/add/';
  const EPG_TTL = 5 * 60 * 1000;

  let state;
  let caches;

  function load() {
    const settings = store.get('settings', {});
    state = {
      playlists: store.get('playlists', []),
      favourites: store.get('favourites', []),
      history: store.get('history', []),
      settings: {
        activePlaylistId: settings.activePlaylistId || '',
        liveFormat: settings.liveFormat || 'auto',
        use24h: settings.use24h !== false
      }
    };
    caches = { auth: new Map(), m3u: new Map(), lib: new Map(), seasons: new Map(), epg: new Map() };
  }
  load();

  function persist(key) {
    if (!store.set(key, state[key])) throw new core.UserError("The TV's storage for this app is full, so the change couldn't be saved.");
  }

  const playlist = function (id) { return state.playlists.filter(function (p) { return p.id === id; })[0] || null; };
  const active = function () { return playlist(state.settings.activePlaylistId) || state.playlists[0] || null; };
  const secrets = function (p) { return p ? [p.password, p.username] : []; };
  const account = function (p) { return core.xtream(p.source, p.username, p.password); };

  function setActive(id) {
    state.settings.activePlaylistId = id;
    persist('settings');
  }

  function invalidate(id) {
    caches.auth.delete(id);
    caches.m3u.delete(id);
    ['live', 'movies', 'series'].forEach(function (k) { caches.lib.delete(id + '|' + k); });
    caches.seasons.clear();
    caches.epg.clear();
  }

  // ---------- adding playlists ----------

  /** Logs in. Without http/https in the address, HTTPS is tried first and plain HTTP only if it fails. */
  function verifyXtream(server, username, password) {
    const trimmed = server.trim();
    if (!trimmed) return Promise.reject(new core.UserError('Enter the server address from your provider.'));
    if (!username || !password) return Promise.reject(new core.UserError('Enter the username and password from your provider.'));
    const candidates = core.hasScheme(trimmed) ? [trimmed] : ['https://' + trimmed, 'http://' + trimmed];
    const attempt = function (i) {
      const a = core.xtream(candidates[i], username, password);
      return net.json(a.apiUrl(), 20000).then(function (v) {
        return { base: a.base, auth: core.parseAuth(v) };
      }).catch(function (e) {
        // A UserError means the server answered, so trying the other scheme won't help.
        if (e.name === 'UserError' || i + 1 >= candidates.length) throw e;
        return attempt(i + 1);
      });
    };
    return attempt(0);
  }

  function fetchM3u(id, url) {
    return net.text(url, 90000).then(function (body) {
      const result = core.parseM3u(body);
      if (!result.entries.length) throw new core.UserError("No channels or videos were found at that address. Check that it's an M3U playlist link.");
      const lib = core.toLibrary(id, result);
      caches.m3u.set(id, lib);
      return lib;
    });
  }

  /** draft: {id?, name, type: 'xtream'|'m3u', server, username, password, url}. Verifies before saving. */
  function savePlaylist(draft) {
    const existing = draft.id ? playlist(draft.id) : null;
    const id = existing ? existing.id : core.stableId(String(Date.now()) + Math.random());
    let type = draft.type, server = draft.server || '', username = (draft.username || '').trim(), password = draft.password || '';
    const url = (draft.url || '').trim();
    if (type === 'm3u') {
      const link = core.parseGetPhpLink(url);
      if (link) { type = 'xtream'; server = link.server; username = link.username; password = link.password; }
    }
    let verified;
    if (type === 'xtream') {
      verified = verifyXtream(server, username, password).then(function (r) {
        return { source: r.base, username: username, password: password, expiresAt: r.auth.expiresAt, auth: r.auth };
      });
    } else {
      if (!core.hasScheme(url)) return Promise.reject(new core.UserError('Enter the full link, starting with http:// or https://.'));
      verified = fetchM3u(id, url).then(function (lib) { return { source: url, username: '', password: '', expiresAt: 0, lib: lib }; });
    }
    return verified.then(function (v) {
      const p = {
        id: id, type: type, source: v.source, username: v.username, password: v.password, expiresAt: v.expiresAt,
        name: (draft.name || '').trim() || (type === 'xtream' ? 'My provider' : 'My playlist'),
        addedAt: existing ? existing.addedAt : Date.now()
      };
      invalidate(id);
      if (v.auth) caches.auth.set(id, v.auth);
      if (v.lib) caches.m3u.set(id, v.lib);
      state.playlists = existing
        ? state.playlists.map(function (x) { return x.id === id ? p : x; })
        : state.playlists.concat([p]);
      persist('playlists');
      setActive(id);
      return p;
    });
  }

  function removePlaylist(id) {
    invalidate(id);
    state.playlists = state.playlists.filter(function (p) { return p.id !== id; });
    state.favourites = state.favourites.filter(function (f) { return f.ref.playlistId !== id; });
    state.history = state.history.filter(function (f) { return f.ref.playlistId !== id; });
    persist('playlists'); persist('favourites'); persist('history');
    if (state.settings.activePlaylistId === id) setActive(state.playlists.length ? state.playlists[0].id : '');
  }

  // ---------- catalogues ----------

  function auth(p) {
    if (caches.auth.has(p.id)) return Promise.resolve(caches.auth.get(p.id));
    return net.json(account(p).apiUrl(), 20000).then(function (v) {
      const a = core.parseAuth(v);
      caches.auth.set(p.id, a);
      return a;
    });
  }

  function m3u(p) {
    return caches.m3u.has(p.id) ? Promise.resolve(caches.m3u.get(p.id)) : fetchM3u(p.id, p.source);
  }

  const XTREAM_LISTS = {
    live: ['get_live_categories', 'get_live_streams', 'parseLive'],
    movies: ['get_vod_categories', 'get_vod_streams', 'parseMovies'],
    series: ['get_series_categories', 'get_series', 'parseSeries']
  };

  /** kind: 'live' | 'movies' | 'series'. Resolves to {items, groups}; cached until the playlist is refreshed. */
  function library(p, kind) {
    const key = p.id + '|' + kind;
    if (caches.lib.has(key)) return caches.lib.get(key);
    let result;
    if (p.type === 'xtream') {
      const spec = XTREAM_LISTS[kind];
      result = auth(p).then(function () {
        return net.json(account(p).apiUrl(spec[0]), 30000).catch(function () { return []; });
      }).then(function (cats) {
        const map = core.parseCategories(cats);
        return net.json(account(p).apiUrl(spec[1]), 120000).then(function (v) { return core[spec[2]](v, p.id, map); });
      });
    } else {
      result = m3u(p).then(function (lib) { return lib[kind]; });
    }
    caches.lib.set(key, result);
    result.catch(function () { caches.lib.delete(key); });
    return result;
  }

  function seasons(p, series) {
    if (p.type !== 'xtream') return m3u(p).then(function (lib) { return lib.seasons[series.ref.id] || []; });
    const key = p.id + '|' + series.ref.id;
    if (caches.seasons.has(key)) return Promise.resolve(caches.seasons.get(key));
    return net.json(account(p).apiUrl('get_series_info', '&series_id=' + encodeURIComponent(series.ref.id)), 30000).then(function (v) {
      const s = core.parseSeriesInfo(v, p.id);
      caches.seasons.set(key, s);
      return s;
    });
  }

  /** Plot and poster for an Xtream movie; resolves to the input if the provider has nothing more. */
  function movieDetails(p, movie) {
    if (p.type !== 'xtream') return Promise.resolve(movie);
    return net.json(account(p).apiUrl('get_vod_info', '&vod_id=' + encodeURIComponent(movie.ref.id)), 20000).then(function (v) {
      const info = (v && v.info) || {};
      const out = Object.assign({}, movie);
      out.plot = info.plot || info.description || movie.plot;
      out.year = movie.year || String(info.releasedate || '').slice(0, 4);
      out.poster = movie.poster || info.movie_image || '';
      return out;
    }).catch(function () { return movie; });
  }

  /** Now and next for an Xtream channel; empty for playlists without a short guide. */
  function shortEpg(p, channel) {
    if (!p || p.type !== 'xtream') return Promise.resolve([]);
    const key = p.id + '|' + channel.ref.id;
    const hit = caches.epg.get(key);
    if (hit && Date.now() - hit.at < EPG_TTL) return Promise.resolve(hit.list);
    return net.json(account(p).apiUrl('get_short_epg', '&stream_id=' + encodeURIComponent(channel.ref.id) + '&limit=3'), 15000).then(function (v) {
      const list = core.parseShortEpg(v);
      caches.epg.set(key, { at: Date.now(), list: list });
      return list;
    }).catch(function () { return []; });
  }

  /** Every address worth trying for an item, best first. Xtream URLs are rebuilt from the saved login. */
  function streamUrls(ref) {
    const p = playlist(ref.playlistId);
    if (!p) throw new core.UserError('The playlist for this item has been removed.');
    const format = state.settings.liveFormat;
    if (ref.directUrl) {
      const urls = [ref.directUrl];
      const m = /^(.*\/live\/[^/]+\/[^/]+\/[^/.?]+)(\.ts|\.m3u8)?(\?.*)?$/.exec(ref.directUrl);
      if (ref.kind === KIND.LIVE && m) {
        const other = m[1] + (m[2] === '.m3u8' ? '.ts' : '.m3u8') + (m[3] || '');
        if (format === 'm3u8' && m[2] !== '.m3u8') urls.unshift(other); else urls.push(other);
      }
      return urls;
    }
    if (p.type !== 'xtream') throw new core.UserError('This item is no longer in the playlist. Refresh the playlist and try again.');
    const a = account(p);
    if (ref.kind === KIND.LIVE) {
      const known = caches.auth.get(p.id);
      return core.liveExtensions(format, known ? known.allowedFormats : []).map(function (ext) { return a.liveUrl(ref.id, ext); });
    }
    if (ref.kind === KIND.MOVIE) return [a.movieUrl(ref.id, ref.ext)];
    if (ref.kind === KIND.EPISODE) return [a.episodeUrl(ref.id, ref.ext)];
    throw new core.UserError('Choose an episode to play.');
  }

  // ---------- history and favourites ----------

  const historyEntry = function (ref) {
    const k = core.refKey(ref);
    return state.history.filter(function (x) { return core.refKey(x.ref) === k; })[0] || null;
  };

  function record(item, positionMs, durationMs) {
    const old = historyEntry(item.ref);
    state.history = core.upsertHistory(state.history, {
      ref: item.ref, title: item.title, subtitle: item.subtitle || '', image: item.image || '', parentId: item.parentId || '',
      positionMs: positionMs != null ? positionMs : (old ? old.positionMs : 0),
      durationMs: durationMs != null ? durationMs : (old ? old.durationMs : 0),
      updatedAt: Date.now()
    });
    store.set('history', state.history);
  }

  const isFavourite = function (ref) {
    const k = core.refKey(ref);
    return state.favourites.some(function (x) { return core.refKey(x.ref) === k; });
  };

  /** Returns true if the item is now a favourite. */
  function toggleFavourite(item) {
    state.favourites = core.toggleFavourite(state.favourites, {
      ref: item.ref, title: item.name || item.title, image: item.logo || item.poster || item.image || '',
      group: item.group || '', addedAt: Date.now()
    });
    persist('favourites');
    return isFavourite(item.ref);
  }

  function clearHistory() { state.history = []; persist('history'); }

  function saveSettings() { persist('settings'); }

  function eraseEverything() {
    store.clear();
    identityPromise = null; // the next QR code is a new one; old links stop working
    load();
  }

  // ---------- add from phone ----------

  let identityPromise = null;
  let checking = null;

  function identity() {
    if (identityPromise) return identityPromise;
    const saved = store.get('pairing', null);
    identityPromise = saved ? Promise.resolve(saved) : pairing.generate().then(function (id) { store.set('pairing', id); return id; });
    identityPromise.catch(function () { identityPromise = null; });
    return identityPromise;
  }

  function newPairingLink() {
    identityPromise = null;
    store.set('pairing', null);
    return identity();
  }

  /** Reads the relay and adds anything a phone sent. Resolves to {added: [playlist], errors: [text]}. */
  function checkPhone() {
    if (checking) return checking;
    const out = { added: [], errors: [] };
    const asked = identity();
    checking = asked.then(function (id) {
      return net.text(pairing.pollUrl(id), 20000).then(function (body) {
        return pairing.parseRelay(body).reduce(function (chain, message) {
          return chain.then(function () {
            return pairing.decrypt(id, message.text).then(function (json) {
              const r = pairing.parsePlaylist(json);
              return savePlaylist({ name: r.name, type: r.type, server: r.server, username: r.username, password: r.password, url: r.url })
                .then(function (p) { out.added.push(p); })
                .catch(function (e) { out.errors.push(core.friendlyError(e, [r.password, r.username])); });
            }).catch(function () {
              out.errors.push("A message from a phone couldn't be read. Scan the QR code again and resend.");
            }).then(function () {
              id.since = message.id;
              // Not if the link was replaced or the data removed while this was in progress.
              if (identityPromise === asked) store.set('pairing', id);
            });
          });
        }, Promise.resolve());
      });
    }).then(function () { checking = null; return out; }, function (e) { checking = null; throw e; });
    return checking;
  }

  R.data = {
    get state() { return state; },
    playlist: playlist, active: active, setActive: setActive, secrets: secrets, savePlaylist: savePlaylist, removePlaylist: removePlaylist,
    invalidate: invalidate, library: library, seasons: seasons, movieDetails: movieDetails, shortEpg: shortEpg, streamUrls: streamUrls,
    historyEntry: historyEntry, record: record, isFavourite: isFavourite, toggleFavourite: toggleFavourite, clearHistory: clearHistory,
    saveSettings: saveSettings, eraseEverything: eraseEverything, identity: identity, newPairingLink: newPairingLink, checkPhone: checkPhone,
    pairingPage: PAIRING_PAGE
  };
})(window);
