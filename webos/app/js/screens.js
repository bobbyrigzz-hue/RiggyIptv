/* Every screen. A screen is a function (ctx) that returns an element; ctx comes from main.js. */
(function (root) {
  'use strict';
  const R = root.Riggy;
  const core = R.core, ui = R.ui, data = R.data;
  const h = ui.h, button = ui.button, picture = ui.picture;
  const KIND = core.KIND;
  const FAVOURITES = '\u0000favourites';

  const row = function () { return h.apply(null, ['div.row', null].concat(Array.prototype.slice.call(arguments))); };
  const empty = function (text) { return h('div.empty', { text: text }); };
  /** Screen title with a badge in the section's colour, like the home tiles. */
  const heading = function (section, text, note) {
    return h('div.heading', null, h('div.badge.' + section, null, ui.icon(section)), h('h1', { text: text }), note ? h('span', { text: note }) : null);
  };
  const auto = function (el) { el.setAttribute('data-autofocus', ''); return el; };
  const keyed = function (el, key) { el.setAttribute('data-key', key); return el; };

  function needPlaylist(ctx) {
    return h('div.screen', null, heading('playlists', 'No playlist yet'),
      h('p.lead', { text: 'Add your own playlist to start watching. RiggyIPTV doesn’t include any channels or videos.' }),
      row(auto(ui.withIcon(button('Add playlist', function () { ctx.go('add'); }, 'primary'), 'add'))));
  }

  // ---------- play items ----------

  const channelItem = function (c) { return { ref: c.ref, title: c.name, subtitle: c.group || '', image: c.logo || '', channel: c, favourite: c }; };
  const movieItem = function (m) { return { ref: m.ref, title: m.name, subtitle: m.year || '', image: m.poster || '', favourite: m }; };
  const episodeItem = function (series, e) {
    return {
      ref: e.ref, title: series.name, subtitle: 'S' + e.season + ' E' + e.number + '  ·  ' + e.title,
      image: e.image || series.poster || '', parentId: core.refKey(series.ref), favourite: series
    };
  };

  const resumeFor = function (ref) { return core.resumePosition(data.historyEntry(ref)); };

  function progressBar(ref) {
    const e = data.historyEntry(ref);
    if (!e || !(e.durationMs > 0)) return null;
    const fill = h('div');
    fill.style.width = Math.min(100, 100 * e.positionMs / e.durationMs) + '%';
    return h('div.progress', null, fill);
  }

  // ---------- home ----------

  function tile(label, image, activate) {
    const el = ui.focusable(h('div.tile', { role: 'button', 'aria-label': label }), activate);
    el.appendChild(h('img', { src: 'img/' + image, alt: label }));
    return keyed(el, 'tile:' + label);
  }

  /** A landscape card with the title over the artwork. Channel logos are shown whole; other pictures fill the card. */
  function card(title, subtitle, image, activate, key, ref) {
    const live = String(key).indexOf('|' + KIND.LIVE + '|') >= 0;
    const el = ui.focusable(h('div.card' + (live ? '.channel-card' : ''), null, picture(image, 'cover', title),
      h('div.card-meta', null, h('div.card-title', { text: title }), h('div.card-sub', { text: subtitle || '' }), ref ? progressBar(ref) : null)), activate);
    return keyed(el, key);
  }

  function playRecent(ctx, entry) {
    const item = { ref: entry.ref, title: entry.title, subtitle: entry.subtitle, image: entry.image, parentId: entry.parentId };
    if (entry.parentId) item.favourite = false;
    ctx.play([item], 0, entry.ref.kind === KIND.LIVE ? 0 : core.resumePosition(entry), function () { ctx.refresh(); });
  }

  function home(ctx) {
    const playlists = data.state.playlists;
    const open = function (name) { return function () { ctx.root(playlists.length ? name : 'playlists'); }; };
    const tiles = h('div.tiles', null, tile('Live TV', 'tile_live.jpg', open('live')), tile('Movies', 'tile_movies.jpg', open('movies')),
      tile('Series', 'tile_series.jpg', open('series')));
    const current = data.active();
    const hero = h('div.hero', null, h('img', { src: 'img/hero_banner.jpg', alt: 'RiggyIPTV. Your TV. Your playlists. Your choice.' }),
      current ? h('div.hero-status', { text: current.name }) : null);
    const screen = h('div.screen.scroll.home', null, hero);
    if (!playlists.length) {
      screen.appendChild(h('div.welcome', null, h('p', { text: 'Add your own playlist to start watching. RiggyIPTV doesn’t include any channels or videos.' }),
        row(auto(ui.withIcon(button('Add your first playlist', function () { ctx.go('add'); }, 'primary'), 'add')))));
    } else {
      auto(tiles.firstChild);
    }
    screen.appendChild(tiles);
    const recent = data.state.history.slice(0, 12);
    if (recent.length) {
      screen.appendChild(h('h2', { text: 'Recently Watched' }));
      screen.appendChild(h('div.strip.scroll-x', { 'data-zone': '' }, recent.map(function (e) {
        return card(e.title, e.subtitle, e.image, function () { playRecent(ctx, e); }, 'recent:' + core.refKey(e.ref), e.ref);
      })));
    }
    if (playlists.length) {
      screen.appendChild(h('h2', { text: 'Your Playlists' }));
      screen.appendChild(h('div.strip.scroll-x', { 'data-zone': '' }, playlists.map(function (p) {
        const on = current && current.id === p.id;
        return keyed(ui.focusable(h('div.chip' + (on ? '.on' : ''), null, ui.icon('playlists'),
          h('div.grow', null, h('b', { text: p.name }), h('span', { text: p.type === 'xtream' ? 'Xtream Codes' : 'M3U playlist' })),
          on ? ui.icon('check', 'active') : null), function () { data.setActive(p.id); ctx.root('live'); }), 'playlist:' + p.id);
      }), keyed(ui.focusable(h('div.chip.new', null, ui.icon('add'), h('b', { text: 'Add Playlist' })),
        function () { ctx.go('add'); }), 'playlist:add')));
    }
    return screen;
  }

  // ---------- playlists ----------

  function playlists(ctx) {
    const list = h('div.list.scroll', { 'data-zone': '' });
    data.state.playlists.forEach(function (p) {
      const active = data.active() && data.active().id === p.id;
      const facts = [p.type === 'xtream' ? 'Xtream Codes' : 'M3U playlist'];
      if (p.expiresAt) facts.push('Expires ' + core.formatDate(p.expiresAt));
      if (/^http:\/\//i.test(p.source)) facts.push('Not encrypted (HTTP)');
      list.appendChild(h('div.playlist', null, ui.icon('playlists'),
        h('div.grow', null, h('b', { text: p.name + (active ? '  ✓ Active' : '') }), h('span', { text: facts.join('  ·  ') })),
        keyed(button('Use', function () { data.setActive(p.id); ctx.root('live'); }), 'use:' + p.id),
        keyed(button('Refresh', function () {
          data.invalidate(p.id);
          ui.toast('Refreshing ' + p.name + '…');
          data.library(p, 'live').then(function (l) { ui.toast(p.name + ' refreshed: ' + l.items.length + ' live channels'); })
            .catch(function (e) { ui.toast(core.friendlyError(e, data.secrets(p))); });
        }), 'refresh:' + p.id),
        keyed(button('Edit', function () { ctx.go('add', { id: p.id }); }), 'edit:' + p.id),
        keyed(button('Delete', function () {
          ui.dialog('Delete playlist?', '“' + p.name + '”, its favourites and its history will be removed from this TV.',
            [{ label: 'Cancel', value: false }, { label: 'Delete', value: true, style: 'danger' }]).then(function (yes) {
              if (yes) { data.removePlaylist(p.id); ctx.refresh(); }
            });
        }), 'delete:' + p.id)));
    });
    if (!data.state.playlists.length) list.appendChild(empty('No playlists yet.'));
    return h('div.screen', null, heading('playlists', 'Playlists'),
      row(auto(keyed(ui.withIcon(button('Add playlist', function () { ctx.go('add'); }, 'primary'), 'add'), 'add'))), list);
  }

  // ---------- add / edit ----------

  function add(ctx) {
    const existing = ctx.params.id ? data.playlist(ctx.params.id) : null;
    const draft = ctx.state.draft || (ctx.state.draft = existing
      ? { type: existing.type, name: existing.name, server: existing.type === 'xtream' ? existing.source : '', username: existing.username, password: existing.password, url: existing.type === 'm3u' ? existing.source : '' }
      : { type: 'xtream', name: '', server: '', username: '', password: '', url: '' });
    const fields = h('div');
    const status = h('div.status');
    const inputs = {};
    function bind(name, label, options) {
      const f = ui.field(label, draft[name], options);
      f.input.addEventListener('input', function () { draft[name] = f.input.value; });
      inputs[name] = f;
      return keyed(f, 'field:' + name);
    }
    const types = {
      xtream: keyed(button('Xtream Codes', function () { setType('xtream'); }, 'seg'), 'type:xtream'),
      m3u: keyed(button('M3U link', function () { setType('m3u'); }, 'seg'), 'type:m3u')
    };
    function setType(type) {
      draft.type = type;
      types.xtream.classList.toggle('selected', type === 'xtream');
      types.m3u.classList.toggle('selected', type === 'm3u');
      fields.textContent = '';
      const list = type === 'xtream'
        ? [bind('server', 'Server address', { placeholder: 'http://example.com:8080' }), bind('username', 'Username'), bind('password', 'Password', { type: 'password' })]
        : [bind('url', 'M3U / M3U8 playlist link', { placeholder: 'https://…/playlist.m3u' })];
      list.forEach(function (f) { fields.appendChild(f); });
    }
    const name = bind('name', 'Playlist name (optional)', { placeholder: 'For example: Living room' });
    let busy = false;
    auto(name);
    const save = keyed(button(existing ? 'Save changes' : 'Add playlist', function () {
      if (busy) return;
      busy = true;
      status.className = 'status';
      status.textContent = 'Checking the playlist…';
      data.savePlaylist(Object.assign({ id: existing ? existing.id : '' }, draft)).then(function (p) {
        busy = false;
        ui.toast('Saved ' + p.name);
        if (ctx.alive()) ctx.root('home');
      }).catch(function (e) {
        busy = false;
        status.className = 'status error';
        status.textContent = core.friendlyError(e, [draft.password, draft.username]);
      });
    }, 'primary'), 'save');
    setType(draft.type);

    const canvas = h('canvas.qr', { width: '360', height: '360' });
    const code = h('div.code', { text: 'RIG-····-····' });
    const phoneStatus = h('div.status', { text: 'Waiting for your phone…' });
    function check(manual) {
      if (manual) phoneStatus.textContent = 'Checking…';
      data.checkPhone().then(function (r) {
        if (!ctx.alive()) { if (r.added.length) ui.toast('Added ' + r.added[0].name + ' from your phone'); return; }
        if (r.added.length) { ui.toast('Added ' + r.added.map(function (p) { return p.name; }).join(', ') + ' from your phone'); ctx.root('home'); return; }
        phoneStatus.className = 'status' + (r.errors.length ? ' error' : '');
        phoneStatus.textContent = r.errors[0] || 'Waiting for your phone…';
      }).catch(function () {
        if (ctx.alive()) { phoneStatus.className = 'status error'; phoneStatus.textContent = "Couldn't reach the relay. Check the TV's internet connection."; }
      });
    }
    data.identity().then(function (id) {
      if (!ctx.alive()) return;
      code.textContent = id.code;
      R.qr.draw(canvas, R.pairing.link(data.pairingPage, id));
      check(false);
      const timer = setInterval(function () { check(false); }, 10000);
      ctx.onLeave(function () { clearInterval(timer); });
    }).catch(function () { phoneStatus.textContent = "Adding from a phone isn't available on this TV."; });

    return h('div.screen.scroll', null, heading('playlists', existing ? 'Edit playlist' : 'Add playlist'),
      h('div.add', null,
        h('div.form', null, row(types.xtream, types.m3u), name, fields, row(save), status),
        existing ? null : h('div.phone', null, h('h2', { text: 'Or add from your phone' }), canvas, code,
          h('p', { text: 'Scan the code with your phone’s camera, type the details there and press “Send to TV”.' }),
          row(keyed(button('Check now', function () { check(true); }), 'check')), phoneStatus)),
      h('p.note', { text: 'Only add playlists you’re authorised to use.' }));
  }

  // ---------- live TV ----------

  function categoryColumn(ctx, names, onPick) {
    const col = h('div.categories.scroll', { 'data-zone': '' });
    const entries = names.map(function (n) { return { value: n[0], label: n[1] }; });
    ui.lazyList(col, entries, function (c) {
      const el = keyed(ui.focusable(h('div.category', { text: c.label }), function () {
        ctx.state.group = c.value;
        Array.prototype.forEach.call(col.children, function (x) { x.classList.toggle('selected', x === el); });
        onPick(c.value);
      }), 'group:' + c.value);
      if (ctx.state.group === c.value) el.classList.add('selected');
      return el;
    }, { chunk: 80 });
    return col;
  }

  const groupList = function (all, groups) { return [['', all], [FAVOURITES, '♥ Favourites']].concat(groups.map(function (g) { return [g, g]; })); };

  function filterGroup(items, group) {
    if (!group) return items;
    if (group === FAVOURITES) return items.filter(function (x) { return data.isFavourite(x.ref); });
    return items.filter(function (x) { return x.group === group; });
  }

  function live(ctx) {
    const p = data.active();
    if (!p) return needPlaylist(ctx);
    const body = h('div.body');
    ctx.load(body, function () { return data.library(p, 'live'); }, function (lib) {
      if (ctx.state.group === undefined) ctx.state.group = '';
      const middle = h('div.middle');
      const info = h('div.info');
      let infoTimer = null;
      ctx.onLeave(function () { clearTimeout(infoTimer); });
      function showInfo(c) {
        info.textContent = '';
        const guide = h('div.guide');
        [picture(c.logo, 'biglogo', c.name), h('h2', { text: c.name }), h('div.card-sub', { text: c.group }), guide,
          h('p.note', { text: 'OK to watch. Use the heart or the yellow button for Favourites.' })].forEach(function (e) { info.appendChild(e); });
        data.shortEpg(p, c).then(function (list) {
          const use24h = data.state.settings.use24h;
          list.filter(function (x) { return x.stop > Date.now(); }).slice(0, 2).forEach(function (x, i) {
            guide.appendChild(h('div.programme', null, h('span', { text: (i ? 'Next ' : 'Now ') + core.formatClock(x.start, use24h) }), h('b', { text: x.title }),
              i ? null : h('p', { text: x.description })));
          });
        });
      }
      function showChannels(group) {
        middle.textContent = '';
        const items = filterGroup(lib.items, group);
        if (!items.length) { middle.appendChild(empty(group === FAVOURITES ? 'No favourite channels yet.' : 'No channels here.')); return; }
        const box = h('div.channels.scroll', { 'data-zone': '' });
        const queue = function () { return items.map(channelItem); };
        let upTo = 0;
        items.forEach(function (c, i) { if (core.refKey(c.ref) === ctx.state.channel) upTo = i + 20; });
        ui.lazyList(box, items, function (c, i) {
          const key = core.refKey(c.ref);
          const star = ui.focusable(h('div.star', { role: 'button', 'aria-label': 'Favourite' }, ui.icon('favourites')), function () { toggle(); });
          const paint = function () { star.classList.toggle('on', data.isFavourite(c.ref)); };
          function toggle() {
            ui.toast(data.toggleFavourite(c) ? 'Added to Favourites' : 'Removed from Favourites');
            paint();
          }
          paint();
          const main = keyed(ui.focusable(h('div.channel', null, h('span.number', { text: c.number || i + 1 }), picture(c.logo, 'logo', c.name),
            h('div.grow', null, h('div.name', { text: c.name }), h('div.card-sub', { text: c.group || '' }))), function () {
            ctx.state.channel = key;
            ctx.play(queue(), i, 0, function (last) {
              ctx.state.channel = core.refKey(last.ref);
              Array.prototype.forEach.call(box.querySelectorAll('.star'), function (s) { if (s.repaint) s.repaint(); });
              return box.querySelector('[data-key="' + core.refKey(last.ref) + '"]');
            });
          }), key);
          star.repaint = paint;
          main.onYellow = toggle;
          main.addEventListener('rfocus', function () {
            ctx.state.channel = key;
            clearTimeout(infoTimer);
            infoTimer = setTimeout(function () { showInfo(c); }, 350);
          });
          return h('div.channel-row', null, main, star);
        }, { chunk: 60, upTo: upTo });
        middle.appendChild(box);
      }
      const cats = categoryColumn(ctx, groupList('All channels', lib.groups), function (g) { info.textContent = ''; showChannels(g); });
      auto(cats.querySelector('.selected') || cats.firstChild);
      body.appendChild(cats);
      body.appendChild(middle);
      body.appendChild(info);
      showChannels(ctx.state.group);
    });
    return h('div.screen', null, heading('live', 'Live TV', p.name), body);
  }

  // ---------- movies and series ----------

  function posterCard(x, activate) {
    const meta = [x.year, x.rating ? '★ ' + x.rating : ''].filter(Boolean).join('  ·  ');
    return keyed(ui.focusable(h('div.poster', null, picture(x.poster, 'art', x.name), data.isFavourite(x.ref) ? ui.icon('favourites', 'mine') : null,
      h('div.poster-meta', null, h('div.card-title', { text: x.name }), h('div.card-sub', { text: meta }), progressBar(x.ref))), activate), core.refKey(x.ref));
  }

  function catalogue(kind, title, openItem) {
    return function (ctx) {
      const p = data.active();
      if (!p) return needPlaylist(ctx);
      const body = h('div.body');
      ctx.load(body, function () { return data.library(p, kind); }, function (lib) {
        if (ctx.state.group === undefined) ctx.state.group = '';
        const middle = h('div.middle');
        function show(group) {
          middle.textContent = '';
          const items = filterGroup(lib.items, group);
          if (!items.length) { middle.appendChild(empty('Nothing here yet.')); return; }
          const grid = h('div.grid.scroll', { 'data-zone': '' });
          let upTo = 0;
          items.forEach(function (x, i) { if (core.refKey(x.ref) === ctx.focusKey) upTo = i + 30; });
          ui.lazyList(grid, items, function (x) { return posterCard(x, function () { openItem(ctx, x); }); }, { chunk: 48, upTo: upTo });
          middle.appendChild(grid);
        }
        const cats = categoryColumn(ctx, groupList('All', lib.groups), show);
        auto(cats.querySelector('.selected') || cats.firstChild);
        body.appendChild(cats);
        body.appendChild(middle);
        show(ctx.state.group);
      });
      return h('div.screen', null, heading(kind, title, p.name), body);
    };
  }

  function favouriteButton(item) {
    const el = button('', function () {
      data.toggleFavourite(item);
      paint();
    });
    function paint() {
      const on = data.isFavourite(item.ref);
      el.textContent = on ? 'Remove favourite' : 'Add to favourites';
      ui.withIcon(el, 'favourites');
      el.classList.toggle('fav-on', on);
    }
    paint();
    return keyed(el, 'favourite');
  }

  function movie(ctx) {
    const m = ctx.params.movie;
    const p = data.playlist(m.ref.playlistId);
    const plot = h('p.plot', { text: m.plot || '' });
    const art = picture(m.poster, 'art', m.name);
    const at = resumeFor(m.ref);
    const play = function (from) { return function () { ctx.play([movieItem(m)], 0, from, function () { ctx.refresh(); }); }; };
    const buttons = row(
      auto(keyed(ui.withIcon(button(at ? 'Resume from ' + core.formatDuration(at) : 'Play', play(at || 0), 'primary'), 'play'), 'play')),
      at ? keyed(button('Play from start', play(0)), 'restart') : null,
      favouriteButton(m));
    if (p) {
      data.movieDetails(p, m).then(function (d) {
        if (!ctx.alive()) return;
        plot.textContent = d.plot || '';
        if (!m.poster && d.poster) { m.poster = d.poster; art.parentNode.replaceChild(picture(d.poster, 'art', m.name), art); }
      });
    }
    return h('div.screen', null, h('div.detail', null, art, h('div.grow', null, h('h1', { text: m.name }),
      h('div.card-sub', { text: [m.year, m.rating ? '★ ' + m.rating : '', m.group].filter(Boolean).join('  ·  ') }), plot, progressBar(m.ref), buttons)));
  }

  function show(ctx) {
    const s = ctx.params.series;
    const p = data.playlist(s.ref.playlistId);
    const body = h('div.episodes-wrap');
    const actions = row(favouriteButton(s));
    if (!p) return needPlaylist(ctx);
    ctx.load(body, function () { return data.seasons(p, s); }, function (seasons) {
      if (!seasons.length) { body.appendChild(empty('The provider lists no episodes for this series.')); return; }
      const all = [];
      seasons.forEach(function (x) { x.episodes.forEach(function (e) { all.push(e); }); });
      const queue = function () { return all.map(function (e) { return episodeItem(s, e); }); };
      const playEpisode = function (e, from) {
        ctx.state.season = e.season;
        ctx.play(queue(), all.indexOf(e), from, function () { ctx.refresh(); });
      };
      const sid = core.refKey(s.ref);
      const last = data.state.history.filter(function (x) { return x.parentId === sid; })[0];
      const lastEpisode = last ? all.filter(function (e) { return core.refKey(e.ref) === core.refKey(last.ref); })[0] : null;
      if (lastEpisode) {
        if (ctx.state.season === undefined) ctx.state.season = lastEpisode.season;
        const go = auto(keyed(ui.withIcon(button('Continue S' + lastEpisode.season + ' E' + lastEpisode.number,
          function () { playEpisode(lastEpisode, resumeFor(lastEpisode.ref)); }, 'primary'), 'play'), 'continue'));
        actions.insertBefore(go, actions.firstChild);
      }
      if (ctx.state.season === undefined) ctx.state.season = seasons[0].number;
      const episodes = h('div.list.scroll', { 'data-zone': '' });
      const tabs = h('div.tabs.scroll-x', { 'data-zone': '' });
      function pick(season) {
        ctx.state.season = season.number;
        Array.prototype.forEach.call(tabs.children, function (t, i) { t.classList.toggle('selected', seasons[i] === season); });
        episodes.textContent = '';
        episodes.scrollTop = 0;
        season.episodes.forEach(function (e) {
          episodes.appendChild(keyed(ui.focusable(h('div.episode', null, picture(e.image || s.poster, 'still', e.title),
            h('div.grow', null, h('b', { text: e.number + '.  ' + e.title }), h('span', { text: e.plot || '' }), progressBar(e.ref))),
            function () { playEpisode(e, resumeFor(e.ref)); }), core.refKey(e.ref)));
        });
      }
      seasons.forEach(function (season) { tabs.appendChild(keyed(button(season.name, function () { pick(season); }, 'seg'), 'season:' + season.number)); });
      body.appendChild(tabs);
      body.appendChild(episodes);
      pick(seasons.filter(function (x) { return x.number === ctx.state.season; })[0] || seasons[0]);
      if (!lastEpisode && episodes.firstChild) auto(episodes.firstChild);
    });
    return h('div.screen', null, h('div.detail.compact', null, picture(s.poster, 'art', s.name), h('div.grow', null, h('h1', { text: s.name }),
      h('div.card-sub', { text: [s.year, s.rating ? '★ ' + s.rating : '', s.group].filter(Boolean).join('  ·  ') }), h('p.plot', { text: s.plot || '' }), actions)), body);
  }

  // ---------- library ----------

  function asMovie(f) { return { ref: f.ref, name: f.title, poster: f.image, group: f.group, rating: '', year: '', plot: '' }; }

  function favourites(ctx) {
    const items = data.state.favourites;
    const screen = h('div.screen.scroll', null, heading('favourites', 'Favourites'));
    if (!items.length) { screen.appendChild(empty('Nothing saved yet. Use the heart on a channel, or “Add to favourites” on a movie or series.')); return screen; }
    const channels = items.filter(function (f) { return f.ref.kind === KIND.LIVE; })
      .map(function (f) { return { ref: f.ref, name: f.title, logo: f.image, group: f.group }; });
    [[KIND.LIVE, 'Live TV'], [KIND.MOVIE, 'Movies'], [KIND.SERIES, 'Series']].forEach(function (section) {
      const list = items.filter(function (f) { return f.ref.kind === section[0]; });
      if (!list.length) return;
      screen.appendChild(h('h2', { text: section[1] }));
      screen.appendChild(h('div.wrap', null, list.map(function (f, i) {
        return card(f.title, f.group, f.image, function () {
          if (f.ref.kind === KIND.LIVE) ctx.play(channels.map(channelItem), i, 0, function () { ctx.refresh(); });
          else if (f.ref.kind === KIND.MOVIE) ctx.go('movie', { movie: asMovie(f) });
          else ctx.go('show', { series: asMovie(f) });
        }, core.refKey(f.ref));
      })));
    });
    return screen;
  }

  function recent(ctx) {
    const items = data.state.history;
    const screen = h('div.screen', null, heading('recent', 'Recently Watched'));
    if (!items.length) { screen.appendChild(empty('Nothing watched yet.')); return screen; }
    screen.appendChild(row(keyed(button('Clear history', function () {
      ui.dialog('Clear history?', 'Watch history and resume positions will be removed.', [{ label: 'Cancel', value: false }, { label: 'Clear', value: true, style: 'danger' }])
        .then(function (yes) { if (yes) { data.clearHistory(); ctx.refresh(); } });
    }), 'clear')));
    screen.appendChild(h('div.wrap.scroll.grow', { 'data-zone': '' }, items.map(function (e, i) {
      const el = card(e.title, e.subtitle, e.image, function () { playRecent(ctx, e); }, core.refKey(e.ref), e.ref);
      return i ? el : auto(el);
    })));
    return screen;
  }

  function search(ctx) {
    const p = data.active();
    if (!p) return needPlaylist(ctx);
    const results = h('div.results.scroll');
    const input = keyed(ui.field('Search channels, movies and series', ctx.state.query || '', { placeholder: 'Type a name' }), 'query');
    input.input.addEventListener('input', function () { ctx.state.query = input.input.value; });
    input.input.addEventListener('keydown', function (e) { if (e.keyCode === 13) run(); });
    let runId = 0;
    function section(id, kind, title, openItem) {
      const box = h('div');
      results.appendChild(box);
      data.library(p, kind).then(function (lib) {
        if (id !== runId || !ctx.alive()) return;
        const match = core.matcher(ctx.state.query);
        const found = lib.items.filter(function (x) { return match(x.name); });
        box.appendChild(h('h2', { text: title + ' (' + found.length + ')' }));
        box.appendChild(h('div.wrap', null, found.slice(0, 40).map(function (x, i) {
          return card(x.name, x.group, x.logo || x.poster, function () { openItem(x, i, found.slice(0, 40)); }, core.refKey(x.ref));
        })));
        ctx.ready();
      }).catch(function (e) {
        if (id === runId && ctx.alive()) box.appendChild(h('div.status.error', { text: title + ': ' + core.friendlyError(e, data.secrets(p)) }));
      });
    }
    function run() {
      results.textContent = '';
      runId++;
      if (!(ctx.state.query || '').trim()) return;
      section(runId, 'live', 'Live TV', function (x, i, list) { ctx.play(list.map(channelItem), i, 0); });
      section(runId, 'movies', 'Movies', function (x) { ctx.go('movie', { movie: x }); });
      section(runId, 'series', 'Series', function (x) { ctx.go('show', { series: x }); });
    }
    run();
    return h('div.screen', null, heading('search', 'Search', p.name), input,
      row(auto(keyed(ui.withIcon(button('Search', run, 'primary'), 'search'), 'search'))), results);
  }

  // ---------- settings ----------

  function settings(ctx) {
    const s = data.state.settings;
    const formats = [['auto', 'Automatic'], ['m3u8', 'HLS (.m3u8)'], ['ts', 'MPEG-TS (.ts)']];
    function option(key, label, value, activate) {
      const v = h('span', { text: value() });
      return keyed(ui.focusable(h('div.option', null, h('b', { text: label }), v), function () { activate(); v.textContent = value(); }), key);
    }
    const list = h('div.list.scroll', { 'data-zone': '' },
      auto(option('format', 'Live stream format', function () { return formats.filter(function (f) { return f[0] === s.liveFormat; })[0][1]; }, function () {
        const i = formats.map(function (f) { return f[0]; }).indexOf(s.liveFormat);
        s.liveFormat = formats[(i + 1) % formats.length][0];
        data.saveSettings();
      })),
      option('clock', 'Clock', function () { return s.use24h ? '24-hour' : '12-hour'; }, function () { s.use24h = !s.use24h; data.saveSettings(); ctx.tick(); }),
      option('pairing', 'New phone link', function () { return 'Stops old QR codes working'; }, function () {
        ui.dialog('Make a new phone link?', 'Anyone who saved the old link will no longer be able to send playlists to this TV.',
          [{ label: 'Cancel', value: false }, { label: 'Make new link', value: true }]).then(function (yes) {
            if (yes) data.newPairingLink().then(function (id) { ui.toast('New code: ' + id.code); });
          });
      }),
      option('erase', 'Remove all data', function () { return 'Playlists, favourites, history and settings'; }, function () {
        ui.dialog('Remove all data?', 'This can’t be undone.', [{ label: 'Cancel', value: false }, { label: 'Remove everything', value: true, style: 'danger' }])
          .then(function (yes) { if (yes) { data.eraseEverything(); ctx.root('home'); } });
      }),
      h('div.about', null,
        h('h2', { text: 'RiggyIPTV ' + R.version }),
        h('p', { text: 'A media player only. It doesn’t provide, sell, host or link to any channels, playlists or media. Use only playlists you’re authorised to access.' }),
        h('p', { text: 'No accounts, ads, analytics or tracking. Playlists and logins are saved only in this app’s storage on this TV.' }),
        h('p', { text: 'Add from phone: details are encrypted on the phone for this TV only and passed through the public ntfy.sh relay.' })));
    return h('div.screen', null, heading('settings', 'Settings'), list);
  }

  R.screens = {
    home: home, playlists: playlists, add: add, live: live,
    movies: catalogue('movies', 'Movies', function (ctx, x) { ctx.go('movie', { movie: x }); }),
    series: catalogue('series', 'Series', function (ctx, x) { ctx.go('show', { series: x }); }),
    movie: movie, show: show, favourites: favourites, recent: recent, search: search, settings: settings
  };
})(window);
