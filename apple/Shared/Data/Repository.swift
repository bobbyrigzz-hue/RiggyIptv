import Foundation

/// Playlists, catalogues, guide and stream addresses. Network work runs off the main thread.
final class Repository {
    let store = SecureStore.shared
    private let lock = NSLock()
    private var m3uCache: [String: M3uLibrary] = [:]
    private var authCache: [String: XtreamAuth] = [:]

    /// Where a catalogue comes from: what was saved last time, the provider (reusing this session's login), or everything anew.
    enum Source { case saved, provider, fresh }

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    // MARK: saved data

    private func load<T: Decodable>(_ key: String, _ def: T) -> T {
        guard let text = store.read(key), let v = try? decoder.decode(T.self, from: Data(text.utf8)) else { return def }
        return v
    }

    private func save<T: Encodable>(_ key: String, _ value: T) {
        guard let d = try? encoder.encode(value) else { return }
        store.write(key, String(decoding: d, as: UTF8.self))
    }

    /// What was saved on the phone before this one, once the key to it has come, unless there's something new here by then. Whether it came.
    func bringBack() -> Bool { store.waits && loadPlaylists().isEmpty && store.comeBack() }

    func loadPlaylists() -> [Playlist] { load("playlists", []) }
    func loadHistory() -> [WatchEntry] { load("history", []) }
    func loadFavourites() -> [Favourite] { load("favourites", []) }
    func loadSettings() -> AppSettings { load("settings", AppSettings()) }
    /// Favourites that came with a playlist from another phone and wait for its lists: their ids, by playlist and kind.
    func loadComing() -> [String: [String]] { load("coming", [:]) }
    func saveComing(_ v: [String: [String]]) { save("coming", v) }
    func savePlaylists(_ v: [Playlist]) { save("playlists", v) }
    /// While something plays this is saved again and again, so not on the thread that draws.
    private let pen = DispatchQueue(label: "history", qos: .utility)
    func saveHistory(_ v: [WatchEntry]) { pen.async { [self] in save("history", v) } }
    /// What comes after the episodes that were watched, by series.
    func loadNexts() -> [String: NextUp] { load("nexts", [:]) }
    func saveNexts(_ v: [String: NextUp]) { pen.async { [self] in save("nexts", v) } }
    func saveFavourites(_ v: [Favourite]) { save("favourites", v) }
    func saveSettings(_ v: AppSettings) { save("settings", v) }

    func loadOrCreatePairing() -> (PairingIdentity, String) {
        if let text = store.read("pairing"), let p = Pairing.identityFromJson(text) { return p }
        let id = Pairing.generate()
        savePairing(id, since: "")
        return (id, "")
    }

    func savePairing(_ id: PairingIdentity, since: String) { store.write("pairing", Pairing.identityToJson(id, since: since)) }

    func eraseEverything() {
        pen.sync {}
        store.wipe()
        try? FileManager.default.removeItem(at: playlistDir())
        try? FileManager.default.removeItem(at: savedDir())
        try? FileManager.default.removeItem(at: guides())
        locked { m3uCache.removeAll(); authCache.removeAll() }
    }

    // MARK: adding playlists

    /// Logs in to an Xtream server. Without http/https, HTTPS is tried first and plain HTTP if HTTPS fails.
    func verifyXtream(server: String, username: String, password: String) async throws -> (String, XtreamAuth) {
        let t = server.trimmed
        if t.isEmpty { throw UserFacingError("Enter the server address from your provider.") }
        let candidates = XtreamUrls.hasScheme(t) ? [t] : ["https://\(t)", "http://\(t)"]
        var last: Error = UserFacingError("Couldn't connect to the server.")
        for c in candidates {
            let account = XtreamAccount(server: c, username: username, password: password)
            do {
                let text = try await Http.text(account.apiUrl())
                return (account.base, try XtreamParser.parseAuth(try J.parse(text)))
            } catch let e as UserFacingError where e.message.hasPrefix("Login refused") || e.message.contains("expired") || e.message.contains("disabled") {
                throw e
            } catch {
                last = error
            }
        }
        throw last
    }

    func fetchM3u(playlistId: String, url: String) async throws -> M3uLibrary {
        let text = try await Http.text(url, timeout: 90)
        let lib = try library(playlistId, text)
        keep(Data(text.utf8), playlistId, "m3u")
        return lib
    }

    private func library(_ playlistId: String, _ text: String) throws -> M3uLibrary {
        let result = M3uParser.parse(text)
        if result.entries.isEmpty {
            throw UserFacingError("No channels or videos were found at that address. Check that it's an M3U playlist link.")
        }
        let lib = M3uParser.toLibrary(playlistId: playlistId, result: result)
        locked { m3uCache[playlistId] = lib }
        return lib
    }

    /// Copies a picked M3U file into private app storage so it keeps working if the original is moved.
    func importM3uFile(playlistId: String, from url: URL) throws -> M3uLibrary {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let target = playlistDir().appendingPathComponent("\(playlistId).m3u")
        guard let data = try? Data(contentsOf: url) else { throw UserFacingError("The selected file couldn't be opened.") }
        try data.write(to: target, options: .completeFileProtection)
        let lib = try parseLocal(playlistId: playlistId, file: target)
        if lib.live.channels.isEmpty && lib.movies.movies.isEmpty && lib.series.series.isEmpty {
            try? FileManager.default.removeItem(at: target)
            throw UserFacingError("That file doesn't contain any M3U entries.")
        }
        return lib
    }

    private func parseLocal(playlistId: String, file: URL) throws -> M3uLibrary {
        guard let data = try? Data(contentsOf: file) else {
            throw UserFacingError("This playlist's file is missing. Delete the playlist and import the file again.")
        }
        let lib = M3uParser.toLibrary(playlistId: playlistId, result: M3uParser.parse(String(decoding: data, as: UTF8.self)))
        locked { m3uCache[playlistId] = lib }
        return lib
    }

    func deletePlaylistData(_ p: Playlist) {
        try? FileManager.default.removeItem(at: playlistDir().appendingPathComponent("\(p.id).m3u"))
        invalidate(p.id)
    }

    /// Forgets the login and lists of this session, and unless `keepSaved`, the ones saved for the next start too.
    func invalidate(_ playlistId: String, keepSaved: Bool = false) {
        locked { m3uCache[playlistId] = nil; authCache[playlistId] = nil }
        if keepSaved { return }
        store.delete("auth.\(playlistId)")
        try? FileManager.default.removeItem(at: guideFile(playlistId))
        for f in (try? FileManager.default.contentsOfDirectory(at: savedDir(), includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("\(playlistId).") {
            try? FileManager.default.removeItem(at: f)
        }
    }

    // MARK: lists saved for the next start (encrypted; iOS may clear them when space is short)

    private func savedDir() -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("catalogue", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private func savedFile(_ playlistId: String, _ name: String) -> URL { savedDir().appendingPathComponent("\(playlistId).\(name)") }

    private func keep(_ data: Data, _ playlistId: String, _ name: String) {
        guard let sealed = store.seal(data) else { return }
        try? sealed.write(to: savedFile(playlistId, name), options: .atomic)
    }

    private func saved(_ playlistId: String, _ name: String) throws -> Data {
        guard let d = try? Data(contentsOf: savedFile(playlistId, name)), let plain = store.unseal(d) else { throw UserFacingError("Nothing saved yet.") }
        return plain
    }

    private func savedName(_ p: Playlist, _ kind: CategoryKind) -> String {
        if p.type != .xtream { return "m3u" }
        switch kind {
        case .live: return "get_live_streams"
        case .movie: return "get_vod_streams"
        case .series: return "get_series"
        }
    }

    /// How long ago a list was saved, in seconds, or nil if it isn't.
    func savedAge(_ p: Playlist, _ kind: CategoryKind) -> TimeInterval? {
        if p.type == .m3uFile { return 0 }
        let a = try? FileManager.default.attributesOfItem(atPath: savedFile(p.id, savedName(p, kind)).path)
        return (a?[.modificationDate] as? Date).map { max(0, Date().timeIntervalSince($0)) }
    }

    private func playlistDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("playlists", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: catalogues

    private func m3u(_ p: Playlist, _ from: Source = .provider) async throws -> M3uLibrary {
        if from != .fresh, let c = locked({ m3uCache[p.id] }) { return c }
        if from == .saved, p.type == .m3uUrl { return try library(p.id, String(decoding: try saved(p.id, "m3u"), as: UTF8.self)) }
        if p.type == .m3uFile { return try parseLocal(playlistId: p.id, file: playlistDir().appendingPathComponent(p.source)) }
        return try await fetchM3u(playlistId: p.id, url: p.source)
    }

    private func account(_ p: Playlist) -> XtreamAccount { XtreamAccount(server: p.source, username: p.username, password: p.password) }

    func auth(_ p: Playlist, _ from: Source = .provider) async throws -> XtreamAuth {
        if from != .fresh, let a = locked({ authCache[p.id] }) { return a }
        let text: String
        if from == .saved {
            guard let t = store.read("auth.\(p.id)") else { throw UserFacingError("Nothing saved yet.") }
            text = t
        } else {
            text = try await Http.text(account(p).apiUrl())
        }
        let a = try XtreamParser.parseAuth(try J.parse(text))
        if from != .saved { store.write("auth.\(p.id)", text) }
        locked { authCache[p.id] = a }
        return a
    }

    func cachedAuth(_ playlistId: String) -> XtreamAuth? { locked { authCache[playlistId] } }

    private func list(_ p: Playlist, _ action: String, _ from: Source) async throws -> [J] {
        let data = from == .saved ? try saved(p.id, action) : try await Http.data(account(p).apiUrl(action), timeout: 120)
        let items = J.list(data, only: XtreamParser.listed) ?? (try? J.parse(data))?.items ?? []
        if from != .saved && !items.isEmpty { keep(data, p.id, action) }
        return items
    }

    /// The categories; the ones it had before, when the provider doesn't give any this time.
    private func categories(_ p: Playlist, _ action: String, _ from: Source) async -> [XtreamCategory] {
        if from != .saved, let d = try? await Http.data(account(p).apiUrl(action)), let j = try? J.parse(d) {
            let cats = XtreamParser.parseCategories(j)
            if !cats.isEmpty { keep(d, p.id, action); return cats }
        }
        guard let d = try? saved(p.id, action), let j = try? J.parse(d) else { return [] }
        return XtreamParser.parseCategories(j)
    }

    /// Everything of a kind, each thing in all of its categories, and the categories in the provider's order.
    private func shelves<T: Shelved>(_ p: Playlist, _ cats: [XtreamCategory], _ action: String, _ from: Source, _ parse: (J, [String: String]) -> T?) async throws -> ([T], [String]) {
        let names = Dictionary(cats.map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })
        var items = once(try await list(p, action, from).compactMap { parse($0, names) })
        let more = await left(p, cats, items, action, from, parse)
        if !more.isEmpty { items = once(items + more) }
        return (items, filled(cats, items))
    }

    /// What's in the categories that came back empty. Some panels name one category for a channel and no more, so a package
    /// made of channels from elsewhere seems to have nothing in it until it's asked for by itself. A handful are asked
    /// for, the VIP ones first, and only for a few seconds.
    private func left<T: Shelved>(_ p: Playlist, _ cats: [XtreamCategory], _ items: [T], _ action: String, _ from: Source, _ parse: (J, [String: String]) -> T?) async -> [T] {
        func read(_ name: String, _ list: [J]) -> [T] { list.compactMap { parse($0, [:]) }.map { var x = $0; x.group = name; x.also = []; return x } }
        if from == .saved {
            guard let d = try? saved(p.id, action + ".left"), let j = try? J.parse(d) else { return [] }
            return cats.flatMap { read($0.name, j[$0.id].array) }
        }
        var used = Set<String>()
        for x in items { used.insert(x.group); for g in x.also { used.insert(g) } }
        let empty = cats.filter { !used.contains($0.name) }
        let vip = empty.filter { Names.isVip($0.name) }
        let ask = (vip + empty.filter { c in !vip.contains { $0.id == c.id } }).prefix(60)
        var out: [T] = [], kept: [String: Any] = [:], failed = 0
        let until = Date().addingTimeInterval(vip.isEmpty ? 5 : 12)
        for c in ask {
            if Task.isCancelled || Date() > until || failed > 1 { break }
            guard let d = try? await Http.data(account(p).apiUrl(action, extra: "&category_id=\(c.id)"), timeout: 8), let list = J.list(d, only: XtreamParser.listed) else { failed += 1; continue }
            if XtreamParser.isEverything(list.count, of: items.count) { out = []; kept = [:]; break }
            if list.isEmpty { continue }
            out += read(c.name, list)
            kept[c.id] = list.map { $0.raw ?? NSNull() }
        }
        if !Task.isCancelled, let d = try? JSONSerialization.data(withJSONObject: kept) { keep(d, p.id, action + ".left") }
        return out
    }

    func live(_ p: Playlist, format: LiveFormat, from: Source = .provider) async throws -> LiveLibrary {
        guard p.type == .xtream else { return try await m3u(p, from).live }
        let a = try await auth(p, from)
        let ext = XtreamUrls.chooseLiveExt(format, allowed: a.allowedFormats)
        let cats = await categories(p, "get_live_categories", from)
        let (channels, groups) = try await shelves(p, cats, "get_live_streams", from) { XtreamParser.parseLive($0, playlistId: p.id, cats: $1, ext: ext) }
        return LiveLibrary(channels: channels, groups: groups)
    }

    func movies(_ p: Playlist, from: Source = .provider) async throws -> VodLibrary {
        guard p.type == .xtream else { return try await m3u(p, from).movies }
        _ = try await auth(p, from)
        let cats = await categories(p, "get_vod_categories", from)
        let (items, groups) = try await shelves(p, cats, "get_vod_streams", from) { XtreamParser.parseMovie($0, playlistId: p.id, cats: $1) }
        return VodLibrary(movies: items, groups: groups)
    }

    func series(_ p: Playlist, from: Source = .provider) async throws -> SeriesLibrary {
        guard p.type == .xtream else { return try await m3u(p, from).series }
        _ = try await auth(p, from)
        let cats = await categories(p, "get_series_categories", from)
        let (items, groups) = try await shelves(p, cats, "get_series", from) { XtreamParser.parseSeries($0, playlistId: p.id, cats: $1) }
        return SeriesLibrary(series: items, groups: groups)
    }

    func seasons(_ p: Playlist, _ s: Series) async throws -> [Season] { try await seriesInfo(p, s).0 }

    /// Episodes plus the series' extra details (cast, genre, backdrop, trailer) when the provider has them.
    func seriesInfo(_ p: Playlist, _ s: Series) async throws -> ([Season], MediaExtras) {
        guard p.type == .xtream else { return (try await m3u(p).seasons[s.ref.id] ?? [], MediaExtras()) }
        let j = try J.parse(try await Http.data(account(p).apiUrl("get_series_info", extra: "&series_id=\(s.ref.id)")))
        return (XtreamParser.parseSeriesInfo(j, playlistId: p.id), MediaExtras.from(j["info"]))
    }

    /// Latest movie details (plot, year) for Xtream; returns the input if the provider has none.
    func movieDetails(_ p: Playlist, _ m: Movie) async -> Movie {
        guard p.type == .xtream,
              let d = try? await Http.data(account(p).apiUrl("get_vod_info", extra: "&vod_id=\(m.ref.id)")),
              let j = try? J.parse(d) else { return m }
        let info = j["info"]
        var out = m
        out.plot = info["plot"].str.ifBlank(info["description"].str).ifBlank(m.plot)
        out.year = m.year.ifBlank(info["releasedate"].str.take(4))
        out.poster = m.poster.ifBlank(info["movie_image"].str)
        out.rating = m.rating.ifBlank(info["rating"].str.trimmed == "0" ? "" : info["rating"].str.trimmed)
        out.extras = MediaExtras.from(info)
        return out
    }

    func epgUrl(for p: Playlist) -> String {
        if !p.epgUrl.isBlank { return p.epgUrl }
        if p.type == .xtream { return account(p).xmltvUrl() }
        let advertised = locked { m3uCache[p.id]?.epgUrl } ?? ""
        return advertised.ifBlank(p.advertisedEpgUrl)
    }

    // The guide has no names or passwords in it, so it isn't encrypted: it's read a little at a time, where it lies.
    private func guides() -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("guide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private func guideFile(_ playlistId: String) -> URL { guides().appendingPathComponent("\(playlistId).guide") }
    /// Another address means another guide.
    private func guideKey(_ p: Playlist) -> Int32 {
        var h: UInt32 = 2_166_136_261
        for b in "\(p.type)|\(p.source)|\(p.epgUrl.ifBlank(p.advertisedEpgUrl))".utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int32(bitPattern: h)
    }

    /// The guide as it was last received, as long as it still says what's on.
    func savedGuide(_ p: Playlist) -> EpgData? {
        guard let g = EpgData(guideFile(p.id), shift: p.guideShift * 60_000), g.key == guideKey(p), g.until > nowMs() + 2 * 3_600_000 else { return nil }
        return g
    }

    func epg(_ p: Playlist, channels: [Channel], isActive: @escaping () -> Bool) async throws -> EpgData {
        let url = epgUrl(for: p)
        if url.isBlank { throw UserFacingError("No TV guide address is set for this playlist. Add an XMLTV address in Playlists.") }
        let file = try await Http.download(url, timeout: 180)
        defer { try? FileManager.default.removeItem(at: file) }
        // M3U catch-up programmes come from the guide, so keep past days for those playlists.
        let catchupDays = p.type == .xtream ? 0 : min(14, channels.map(\.catchupDays).max() ?? 0)
        let keepBefore = catchupDays > 0 ? catchupDays * Catchup.dayMs : 3 * 3_600_000
        let now = nowMs(), part = guides().appendingPathComponent("\(p.id).\(UUID().uuidString).part"), writer = try GuideWriter(part)
        do {
            let source = try Unpacked(file)
            let reader = XmltvReader(now: now - p.guideShift * 60_000, keepBeforeMs: keepBefore, into: writer, wanted: EpgMatcher.wantedPredicate(channels), isActive: isActive)
            let warning = try reader.read(source.next)
            try writer.finish(madeAt: now, key: guideKey(p), warning: warning)
        } catch { writer.drop(); throw error }
        // The last one may be open; whoever reads it goes on reading it.
        guard rename(part.path, guideFile(p.id).path) == 0, let g = EpgData(guideFile(p.id), shift: p.guideShift * 60_000) else {
            try? FileManager.default.removeItem(at: part)
            throw UserFacingError("The TV guide couldn't be saved. There may be no room left on this device.")
        }
        return g
    }

    /// The provider's past programme list for one Xtream channel, with recording flags.
    func catchupListings(_ p: Playlist, _ ch: Channel) async throws -> [Programme] {
        _ = try await auth(p)
        let j = try J.parse(try await Http.data(account(p).apiUrl("get_simple_data_table", extra: "&stream_id=\(ch.ref.id)")))
        return XtreamParser.parseEpgTable(j, channelId: ch.epgId.ifBlank(ch.ref.id)).map { $0.moved(p.guideShift) }
    }

    func serverTimezone(_ p: Playlist) -> String { cachedAuth(p.id)?.serverTimezone ?? "" }

    /// All addresses worth trying for `ref`, best first. Catch-up differs between Xtream panels, so the
    /// common variants are returned and the player moves on to the next one if a variant fails.
    func streamUrls(_ p: Playlist, _ ref: MediaRef, format: LiveFormat) throws -> [String] {
        guard ref.kind == .catchup, ref.directUrl.isEmpty, p.type == .xtream else { return [try streamUrl(p, ref, format: format)] }
        // id = "<stream id>|<start from provider list>|<minutes>[|<start computed in provider time zone>]"
        let parts = ref.id.components(separatedBy: "|")
        guard parts.count >= 3 else { throw UserFacingError("This catch-up programme can't be played.") }
        let id = parts[0]
        let minutes = Int(parts[2]) ?? 60
        var starts: [String] = []
        for s in [parts[1], parts.count > 3 ? parts[3] : ""] where !s.isBlank && !starts.contains(s) { starts.append(s) }
        let a = account(p)
        let preferred = XtreamUrls.chooseLiveExt(format, allowed: cachedAuth(p.id)?.allowedFormats ?? [])
        // Apple TV and iPhone play HLS most reliably, so HLS is always tried early.
        let exts = preferred == "m3u8" ? ["m3u8", "ts"] : ["ts", "m3u8"]
        var urls: [String] = []
        for ext in exts { for s in starts { urls.append(a.timeshiftUrl(id, start: s, minutes: minutes, ext: ext)) } }
        for s in starts { urls.append(a.timeshiftPhpUrl(id, start: s, minutes: minutes)) }
        var seen = Set<String>()
        return urls.filter { seen.insert($0).inserted }
    }

    /// Builds the playable URL for a reference. Xtream URLs are rebuilt from saved credentials every time.
    func streamUrl(_ p: Playlist, _ ref: MediaRef, format: LiveFormat) throws -> String {
        if !ref.directUrl.isEmpty { return ref.directUrl }
        guard p.type == .xtream else { throw UserFacingError("This item is no longer in the playlist. Refresh the playlist and try again.") }
        let a = account(p)
        switch ref.kind {
        case .live:
            let ext: String
            if let known = cachedAuth(p.id) { ext = XtreamUrls.chooseLiveExt(format, allowed: known.allowedFormats) }
            else if format == .auto && !ref.ext.isEmpty { ext = ref.ext }
            else { ext = XtreamUrls.chooseLiveExt(format, allowed: []) }
            return a.liveUrl(ref.id, ext: ext)
        case .movie: return a.movieUrl(ref.id, ext: ref.ext)
        case .episode: return a.episodeUrl(ref.id, ext: ref.ext)
        case .series: throw UserFacingError("Choose an episode to play.")
        case .catchup:
            let parts = ref.id.components(separatedBy: "|")
            guard parts.count >= 3 else { throw UserFacingError("This catch-up programme can't be played.") }
            return a.timeshiftUrl(parts[0], start: parts[1], minutes: Int(parts[2]) ?? 60, ext: ref.ext.ifBlank("ts"))
        }
    }
}
