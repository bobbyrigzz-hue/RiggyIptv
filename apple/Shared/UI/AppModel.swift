import Foundation
import SwiftUI

enum Load<T> {
    case idle, loading, ready(T), failed(String)
    var value: T? { if case .ready(let v) = self { return v }; return nil }
    var isLoading: Bool { if case .loading = self { return true }; return false }
    var hasFailed: Bool { if case .failed = self { return true }; return false }
}

enum VodSort: String, CaseIterable, Identifiable {
    case newest = "Newest", rating = "Rating", name = "A to Z"
    var id: String { rawValue }
}

enum AppSection: String, CaseIterable, Identifiable {
    case home, live, guide, catchup, movies, series, search, favourites, recent, downloads, playlists, vpn, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .live: return "Live TV"
        case .guide: return "TV Guide"
        case .catchup: return "Catch-up"
        case .movies: return "Movies"
        case .series: return "Series"
        case .search: return "Search"
        case .favourites: return "Favourites"
        case .recent: return "Recently watched"
        case .downloads: return "Downloads"
        case .playlists: return "Playlists"
        case .vpn: return "VPN"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .live: return "tv.fill"
        case .guide: return "calendar"
        case .catchup: return "clock.arrow.circlepath"
        case .movies: return "film.fill"
        case .series: return "play.rectangle.on.rectangle.fill"
        case .search: return "magnifyingglass"
        case .favourites: return "heart.fill"
        case .recent: return "clock.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .playlists: return "list.bullet.rectangle.fill"
        case .vpn: return "lock.shield.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct PlayItem: Identifiable, Equatable {
    var ref: MediaRef
    var title: String
    var subtitle: String = ""
    var image: String = ""
    var parentId: String = ""
    /// For episodes: the series' poster.
    var poster: String = ""
    /// Catch-up: when the programme started (ms), if known, so skipping can't go past "now".
    var airedFrom: Int = 0
    var id: String { ref.key }
    var isLive: Bool { ref.kind == .live }
    var soundKey: String { ref.soundKey(parent: parentId) }
}

/// What the player is asked to show: a list (channels in a group, episodes of a series) and where to start.
struct PlayerRequest: Identifiable {
    let id = UUID()
    var items: [PlayItem]
    var index: Int
    var startAtMs: Int
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var isError: Bool
}

struct SearchResults {
    var channels: [Channel] = []
    var movies: [Movie] = []
    var series: [Series] = []
    var isEmpty: Bool { channels.isEmpty && movies.isEmpty && series.isEmpty }
}

/// What has been typed for a new playlist when its page is left.
struct PlaylistDraft { var link = false, name = "", server = "", username = "", password = "", url = "", guide = "" }

@MainActor
final class AppModel: ObservableObject {
    nonisolated static let all = "All"
    /// The channels that were watched last, as a category of their own in the "Simple list".
    nonisolated static let recent = "★ Recent"
    let repo = Repository()

    @Published var playlists: [Playlist] = []
    @Published var settings = AppSettings() {
        didSet {
            if oldValue.hiddenGroups != settings.hiddenGroups || oldValue.lockedGroups != settings.lockedGroups
                || oldValue.lockAdult != settings.lockAdult || oldValue.pinHash != settings.pinHash
                || oldValue.activePlaylistId != settings.activePlaylistId || oldValue.landsOf != settings.landsOf { refilter() }
            if oldValue.pinHash != settings.pinHash || hasPin && (oldValue.lockedGroups != settings.lockedGroups || oldValue.lockAdult != settings.lockAdult || oldValue.activePlaylistId != settings.activePlaylistId) { findLocked() }
            #if os(iOS)
            Tidy.on = settings.tidyNames
            #endif
        }
    }
    @Published var history: [WatchEntry] = []
    /// What comes after the episodes that were watched to their end, by series (see AppModel+Following).
    @Published var nexts: [String: NextUp] = [:]
    var asking: Task<Void, Never>?
    var asksAgain = false
    @Published var favourites: [Favourite] = [] { didSet { favouriteKeys = Set(favourites.map(\.ref.key)) } }
    private(set) var favouriteKeys: Set<String> = []
    /// Favourites that came with a playlist from another phone, until the lists they're in are here: ids, by playlist and kind.
    private var comingFavourites: [String: [String]] = [:]

    /// Full catalogues from the provider.
    @Published var live: Load<LiveLibrary> = .idle { didSet { changed(.live); placeChannels(); bring(.live); countLands() } }
    @Published var movies: Load<VodLibrary> = .idle { didSet { changed(.movie); bring(.movie) } }
    @Published var series: Load<SeriesLibrary> = .idle { didSet { changed(.series); bring(.series); if series.value != nil { asksForMore() } } }
    /// Where each channel is in the list, to find one by its key at once.
    private var channelPlaces: [String: Int] = [:]
    private var placing: Task<Void, Never>?
    /// The same catalogues without hidden categories, and without locked ones while the PIN hasn't been entered.
    @Published var liveShown: Load<LiveLibrary> = .idle { didSet { if pendingChannelKey != nil { openPendingChannel() } } }
    @Published var moviesShown: Load<VodLibrary> = .idle
    @Published var seriesShown: Load<SeriesLibrary> = .idle
    /// Long lists that are being gone through for that.
    var sifting: [CategoryKind: Task<Void, Never>] = [:]
    /// How many channels there are and from how many countries, while it's worth asking which of them are wanted.
    @Published var manyLands: (channels: Int, lands: Int)?
    /// Playlists that are on the person's other devices and not here (see Elsewhere), and the one that's being got.
    @Published var offers: [Offer] = []
    @Published var taking: String?
    var othersTask: Task<Void, Never>?
    /// The page where countries are chosen is open.
    @Published var choosingLands = false
    var landsTask: Task<Void, Never>?
    /// True once the parental PIN was entered; locks again when the app goes to the background.
    @Published var parentalUnlocked = false { didSet { if oldValue != parentalUnlocked { refilter() } } }
    @Published var pinPrompt: PinPrompt?
    /// Ids of programme reminders waiting to go off.
    @Published var reminders: Set<String> = []
    /// What is in a locked category, by kind: for history, favourites and the player (see findLocked).
    var lockedItems: [CategoryKind: Set<String>] = [:]
    var pendingChannelKey: String?
    var pendingChannelName = ""
    @Published var epg: Load<EpgData> = .idle
    /// Which channel of the guide each channel is, by its key.
    @Published var epgMatch: [String: Int] = [:]
    /// Another number whenever the guide or what belongs to it is new, for what is drawn from it.
    @Published private(set) var epgStamp = 0
    @Published var seasons: [String: Load<[Season]>] = [:]
    @Published var catchupLists: [String: Load<[Programme]>] = [:]
    @Published var movieInfo: [String: Movie] = [:]
    @Published var seriesExtras: [String: MediaExtras] = [:]
    /// How big films and episodes are, by their key, where a server has said so.
    @Published private(set) var weights: [String: Int64] = [:]

    @Published var player: PlayerRequest? { didSet {
        guard player?.id != oldValue?.id else { return }
        playerMini = false
        if let p = player, p.items.indices.contains(p.index) { nowPlayingKey = p.items[p.index].ref.key }
    } }
    #if os(iOS)
    /// The opening shown while a playlist loads, over everything else.
    @Published var opening: Opening?
    /// Where the Live TV page wants the small player (in screen coordinates), instead of in a corner, and which view said so last.
    @Published var liveDock: CGRect?
    var dockKeeper: UUID?

    private func showOpening(_ kind: Opening.Kind) {
        #if DEBUG
        if DemoMode.active && !DemoMode.opening { return }
        #endif
        if player == nil { opening = Opening(kind, model: self) }
    }
    #endif

    /// The player is a small window over the app, so you can browse while watching.
    @Published var playerMini = false
    /// The channel or film in the player, to mark it in lists.
    @Published var nowPlayingKey = ""
    @Published var toast: Toast?
    @Published var section: AppSection = .home { didSet { if oldValue != section { looking = ""; within = nil; if channelPage != nil { channelPage = nil } } } }
    /// The "Simple list": the part of the app that has one of its categories open, the last one chosen there, and what's looked for in it.
    @Published var within: AppSection? { didSet { if oldValue != within { lookingWithin = "" } } }
    @Published var lookingWithin = ""
    /// What was found by its name is on the page.
    var seeking: Bool { section == .search || !(within == nil ? looking : lookingWithin).isBlank }
    /// What's being looked for on the Movies or Series page. Another page starts with everything again.
    @Published var looking = ""
    /// Something didn't play, and the connection is being checked.
    @Published var checking = false
    /// It's being explained how the picture gets to a television.
    @Published var tvHelp = false
    /// What's to be looked for on the Search page, asked for from outside.
    @Published var lookUp: String?
    #if os(iOS)
    /// A film's or a series' page that was asked for from outside.
    @Published var visiting: Visit?
    #endif
    /// Everything is being fetched because it was asked for.
    @Published private(set) var updating = false
    /// How many items each category has, for the category lists.
    @Published var groupCounts: [AppSection: [String: Int]] = [:]
    @Published var vodSort: VodSort = .newest
    /// What has been typed for a new playlist, as long as the app is open.
    var draft: PlaylistDraft?
    /// A channel's catch-up or schedule page, opened from its menu in a list.
    struct ChannelPage { let channel: Channel; let catchup: Bool }
    @Published var channelPage: ChannelPage?
    /// The category last chosen in each part of the app.
    @Published var lastGroup: [AppSection: String] = [:]
    func groupBinding(_ s: AppSection) -> Binding<String> {
        Binding(get: { [weak self] in self?.lastGroup[s] ?? AppModel.all }, set: { [weak self] in self?.lastGroup[s] = $0 })
    }

    @Published var pairing: PairingIdentity
    @Published var phoneStatus = ""
    /// A playlist is being sent to a TV: first its code is scanned, unless a link has brought it.
    struct Sending: Identifiable { let id = UUID(); var tv: Pairing.Television? }
    @Published var sending: Sending?
    /// The favourite channels are being put in an order of their own.
    @Published var sorting = false
    @Published var vpn: VpnState = .unknown
    @Published var busy = false

    private var pairingSince = ""
    /// Lists that a refresh wants from the provider even though a saved copy exists.
    private var fromProvider: Set<String> = []
    private var lastPhoneCheck = Date.distantPast
    private var phoneTask: Task<Void, Never>?
    private var catalogueTasks: [String: Task<Void, Never>] = [:]
    private var epgTask: Task<Void, Never>?
    private var fetchingEpg = false
    /// Lists and guides are asked for again after this long.
    private static let newEnough = 8 * 3_600_000
    private var lastHistorySave = Date.distantPast

    init() {
        _ = repo.bringBack()
        playlists = repo.loadPlaylists()
        let kept = repo.loadSettings(), saved = repo.loadFavourites()
        settings = kept
        #if os(iOS)
        Tidy.on = kept.tidyNames
        #endif
        history = repo.loadHistory()
        nexts = repo.loadNexts()
        favourites = saved
        favouriteKeys = Set(saved.map(\.ref.key))
        comingFavourites = repo.loadComing()
        let (id, since) = repo.loadOrCreatePairing()
        pairing = id
        pairingSince = since
        if activePlaylist == nil, let first = playlists.first {
            settings.activePlaylistId = first.id
            repo.saveSettings(settings)
        }
        if playlists.isEmpty { section = .playlists }
        refreshVpn()
        if let p = activePlaylist { loadLive(p) }
        #if os(iOS)
        if let p = activePlaylist {
            let ready = CategoryKind.allCases.allSatisfy { repo.savedAge(p, $0) != nil }
            showOpening(ready ? .quick : .full)
        } else {
            showOpening(.intro)
        }
        DownloadManager.shared.addressFor = { [weak self] ref in
            MainActor.assumeIsolated {
                guard let self, let p = self.playlists.first(where: { $0.id == ref.playlistId }), let all = try? self.repo.streamUrls(p, ref, format: self.settings.liveFormat) else { return nil }
                return (ref.kind == .catchup ? Catchup.whole(all) : all).first.flatMap { URL(string: $0) }
            }
        }
        DownloadManager.shared.wished = settings.lanes
        DownloadManager.shared.onMobile = settings.savesOnMobile
        DownloadManager.shared.connections = { [weak self] ref in
            guard let self, let p = await self.playlists.first(where: { $0.id == ref.playlistId }), p.type == .xtream, let a = try? await self.repo.auth(p, .fresh) else { return nil }
            return (a.maxConnections, a.activeConnections)
        }
        DownloadManager.shared.onSize = { [weak self] key, bytes in MainActor.assumeIsolated { self?.weighs(key, bytes) } }
        DownloadManager.shared.startNext()
        #endif
    }

    /// Everything from the phone before this one is there, and only the key to it hasn't come yet (see KeyRing).
    var comesLater: Bool { playlists.isEmpty && repo.store.waits }
    /// Looks whether it has. Then everything is as it was on that phone.
    func bringBack() {
        guard comesLater, repo.bringBack() else { return }
        settings = repo.loadSettings(); playlists = repo.loadPlaylists()
        history = repo.loadHistory(); nexts = repo.loadNexts(); favourites = repo.loadFavourites(); comingFavourites = repo.loadComing()
        (pairing, pairingSince) = repo.loadOrCreatePairing()
        guard let p = activePlaylist ?? playlists.first else { return }
        settings.activePlaylistId = p.id
        section = .home
        clearCatalogues()
        loadLive(p)
        #if os(iOS)
        showOpening(.full)
        show("Everything from your last \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") is here")
        #endif
    }

    var activePlaylist: Playlist? { playlists.first { $0.id == settings.activePlaylistId } }

    func show(_ text: String, error: Bool = false) { toast = Toast(text: text, isError: error) }

    private func message(_ e: Error, secrets: [String] = []) -> String {
        var text = (e as? UserFacingError)?.message ?? (Http.friendly(e) as? UserFacingError)?.message ?? "Something went wrong. Try again."
        for s in secrets where s.count >= 3 { text = text.replacingOccurrences(of: s, with: "•••") }
        return text
    }

    private func secrets(_ p: Playlist?) -> [String] { [p?.password ?? "", p?.username ?? ""] }

    func refreshVpn() { vpn = VpnMonitor.current() }

    // MARK: playlists

    func selectPlaylist(_ p: Playlist) {
        guard settings.activePlaylistId != p.id else { return }
        settings.activePlaylistId = p.id
        repo.saveSettings(settings)
        clearCatalogues()
        loadLive(p)
        #if os(iOS)
        showOpening(CategoryKind.allCases.allSatisfy { repo.savedAge(p, $0) != nil } ? .quick : .full)
        #else
        show("Now using \(p.name)")
        #endif
    }

    func refreshPlaylist(_ p: Playlist) {
        repo.invalidate(p.id, keepSaved: true)
        if p.id == settings.activePlaylistId {
            clearCatalogues()
            loadLive(p, refresh: true)
            #if os(iOS)
            showOpening(.full)
            #endif
            tellWhenUpdated()
        } else {
            repo.invalidate(p.id)
            show("\(p.name) will load again next time you use it")
        }
    }

    /// Everything the provider has, fetched anew: channels, films, series and the guide. What there was stays if that
    /// doesn't work out.
    func updateContent() {
        guard !updating, let p = activePlaylist else { return }
        refreshPlaylist(p)
    }

    /// When the channels last came from the provider, or nil when they never did.
    var updatedAt: Int? {
        guard let p = activePlaylist, p.type != .m3uFile, let age = repo.savedAge(p, .live) else { return nil }
        return nowMs() - Int(age * 1000)
    }

    private func tellWhenUpdated() {
        updating = true
        fellShort = nil
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            @MainActor func wait(_ done: @MainActor (AppModel) -> Bool) async {
                while !Task.isCancelled, let m = self, !done(m) { try? await Task.sleep(nanoseconds: 250_000_000) }
            }
            await wait { !$0.live.isLoading }
            guard let m = self, !Task.isCancelled else { return }
            defer { m.updating = false }
            // The page itself says what went wrong.
            guard let channels = m.live.value?.channels else { return }
            m.ensureMovies(); await wait { !$0.movies.isLoading }
            m.ensureSeries(); await wait { !$0.series.isLoading }
            #if os(iOS)
            await wait { $0.opening == nil }
            #endif
            if Task.isCancelled { return }
            if let text = m.fellShort { m.show(text, error: true); return }
            let n = [(m.groupCounts[.live]?[Self.all] ?? channels.count, "channel", "channels"), (m.movies.value?.movies.count ?? 0, "movie", "movies"), (m.series.value?.series.count ?? 0, "series", "series")]
            m.show("Up to date: " + n.filter { $0.0 > 0 }.map(counted).joined(separator: ", "))
        }
    }
    private var updateTask: Task<Void, Never>?
    /// What to say when the opening is over: the provider couldn't be reached.
    private var fellShort: String?

    /// What was saved before is shown again, because the provider couldn't be reached just now.
    private func kept(_ p: Playlist, _ error: Error) {
        let text = "Couldn't update, so what you had is still here. \(message(error, secrets: secrets(p)))"
        if updating { if fellShort == nil { fellShort = text } } else { show(text, error: true) }
    }

    func deletePlaylist(_ p: Playlist) {
        unsay(p)
        repo.deletePlaylistData(p)
        playlists.removeAll { $0.id == p.id }
        repo.savePlaylists(playlists)
        history.removeAll { $0.ref.playlistId == p.id }
        favourites.removeAll { $0.ref.playlistId == p.id }
        nexts = nexts.filter { !$0.key.hasPrefix(p.id + "|") }
        if settings.landsOf[p.id] != nil || settings.landsAsked.contains(p.id) { settings.landsOf[p.id] = nil; settings.landsAsked.removeAll { $0 == p.id }; repo.saveSettings(settings) }
        repo.saveHistory(history); repo.saveNexts(nexts)
        repo.saveFavourites(favourites)
        if settings.activePlaylistId == p.id {
            settings.activePlaylistId = playlists.first?.id ?? ""
            repo.saveSettings(settings)
            clearCatalogues()
            if let next = activePlaylist { loadLive(next) }
        }
        show("Deleted \(p.name)")
    }

    private func clearCatalogues() {
        for t in catalogueTasks.values { t.cancel() }
        catalogueTasks.removeAll()
        epgTask?.cancel()
        guideMove?.cancel()
        fetchingEpg = false
        live = .idle; movies = .idle; series = .idle; epg = .idle
        epgMatch = [:]; seasons = [:]; catchupLists = [:]; movieInfo = [:]
        lastGroup = [:]; within = nil
    }

    private func upsert(_ p: Playlist, activate: Bool) {
        // Its guide stays where it was moved to.
        if let i = playlists.firstIndex(where: { $0.id == p.id }) { let moved = playlists[i].guideMinutes; playlists[i] = p; playlists[i].guideMinutes = moved } else { playlists.append(p) }
        repo.savePlaylists(playlists)
        // Somebody wants it here after all.
        if p.type != .m3uFile { settings.offersNot.removeAll { $0 == Elsewhere.key(p) }; repo.saveSettings(settings) }
        meetOthers()
        if activate || activePlaylist == nil {
            settings.activePlaylistId = p.id
            repo.saveSettings(settings)
            clearCatalogues()
            loadLive(p)
            #if os(iOS)
            showOpening(.full)
            #endif
        }
    }

    private func newId() -> String { "p\(nowMs())" }

    private func hostName(_ url: String) -> String {
        url.after("://").before("/").before(":").ifBlank("Playlist")
    }

    /// Adds or updates an Xtream playlist after checking the login. Returns an error message, or nil on success.
    func saveXtream(editing: Playlist?, name: String, server: String, username: String, password: String, epgUrl: String) async -> String? {
        if username.isBlank || password.isBlank { return "Enter the username and password from your provider." }
        busy = true
        defer { busy = false }
        do {
            // A space that came along with a password that was copied isn't part of it.
            let password = password.trimmed
            let (base, auth) = try await repo.verifyXtream(server: server, username: username.trimmed, password: password)
            var p = Playlist(id: editing?.id ?? newId(), name: name.trimmed.ifBlank(hostName(base)), type: .xtream, source: base,
                             username: username.trimmed, password: password, epgUrl: epgUrl.trimmed,
                             addedAt: editing?.addedAt ?? nowMs(), expiresAt: auth.expiresAt)
            if editing == nil, let existing = playlists.first(where: { $0.type == .xtream && $0.source == base && $0.username == p.username }) {
                p.id = existing.id
                p.addedAt = existing.addedAt
            }
            repo.invalidate(p.id)
            upsert(p, activate: true)
            show("\(p.name) is ready")
            section = .home
            return nil
        } catch {
            return message(error, secrets: [password, username])
        }
    }

    func saveM3uUrl(editing: Playlist?, name: String, url: String, epgUrl: String) async -> String? {
        let u = url.trimmed
        if !XtreamUrls.hasScheme(u) { return "Enter the full playlist link, starting with http:// or https://" }
        if let link = XtreamUrls.parseGetPhpLink(u) {
            // An Xtream get.php link works better as an Xtream playlist (movies, series, catch-up).
            return await saveXtream(editing: editing, name: name, server: link.server, username: link.username, password: link.password, epgUrl: epgUrl)
        }
        busy = true
        defer { busy = false }
        do {
            let id = editing?.id ?? newId()
            let lib = try await repo.fetchM3u(playlistId: id, url: u)
            let p = Playlist(id: id, name: name.trimmed.ifBlank(hostName(u)), type: .m3uUrl, source: u, epgUrl: epgUrl.trimmed,
                             addedAt: editing?.addedAt ?? nowMs(), advertisedEpgUrl: lib.epgUrl)
            upsert(p, activate: true)
            show("\(p.name) is ready")
            section = .home
            return nil
        } catch {
            return message(error)
        }
    }

    func importM3uFile(_ url: URL, name: String, epgUrl: String) -> String? {
        let id = newId()
        do {
            let lib = try repo.importM3uFile(playlistId: id, from: url)
            let fileName = url.deletingPathExtension().lastPathComponent
            let p = Playlist(id: id, name: name.trimmed.ifBlank(fileName.ifBlank("M3U file")), type: .m3uFile, source: "\(id).m3u",
                             epgUrl: epgUrl.trimmed, addedAt: nowMs(), advertisedEpgUrl: lib.epgUrl)
            upsert(p, activate: true)
            show("\(p.name) is ready")
            section = .home
            return nil
        } catch {
            return message(error)
        }
    }

    func saveDetailsOnly(_ p: Playlist, name: String, epgUrl: String) {
        var q = p
        q.name = name.trimmed.ifBlank(p.name)
        q.epgUrl = epgUrl.trimmed
        upsert(q, activate: false)
        if q.id == settings.activePlaylistId, q.epgUrl != p.epgUrl { epgTask?.cancel(); fetchingEpg = false; epg = .idle; epgMatch = [:]; ensureEpg() }
        show("Saved \(q.name)")
    }

    // MARK: catalogues

    private func run(_ key: String, _ work: @escaping () async -> Void) {
        catalogueTasks[key]?.cancel()
        catalogueTasks[key] = Task { [weak self] in
            await work()
            if !Task.isCancelled { self?.catalogueTasks[key] = nil }
        }
    }

    /// The app is in front again, perhaps after days: iOS keeps it as it was left. What couldn't be loaded then is tried
    /// again, and what has grown old is fetched anew without anybody noticing.
    func freshen() {
        guard let p = activePlaylist, !updating, player == nil else { return }
        #if os(iOS)
        if opening != nil { return }
        #endif
        guard live.value != nil else { if case .failed = live { loadLive(p) }; return }
        func old(_ kind: CategoryKind) -> Bool { p.type != .m3uFile && (repo.savedAge(p, kind) ?? 0) * 1000 > Double(Self.newEnough) }
        if catalogueTasks["live"] == nil, old(.live) { run("live") { [weak self] in await self?.renewLive(p) } }
        if case .failed = movies { ensureMovies(force: true) } else if movies.value != nil, catalogueTasks["movies"] == nil, old(.movie) {
            run("movies") { [weak self] in
                guard let self, let new = try? await self.repo.movies(p, from: .provider), !new.movies.isEmpty, !Task.isCancelled else { return }
                if await self.differs(new.movies, self.movies.value?.movies) { self.movies = .ready(new) }
            }
        }
        if case .failed = series { ensureSeries(force: true) } else if series.value != nil, catalogueTasks["series"] == nil, old(.series) {
            run("series") { [weak self] in
                guard let self, let new = try? await self.repo.series(p, from: .provider), !new.series.isEmpty, !Task.isCancelled else { return }
                if await self.differs(new.series, self.series.value?.series) { self.series = .ready(new) }
            }
        }
        if case .failed = epg { ensureEpg(force: true) } else { ensureEpg() }
    }

    /// Everything that hangs on a list is worked out again when it's replaced, so not for the same one.
    private func differs<T: Equatable & Sendable>(_ new: [T], _ old: [T]?) async -> Bool {
        await Task.detached(priority: .utility) { new != old }.value && !Task.isCancelled
    }

    private func renewLive(_ p: Playlist) async {
        guard let new = try? await repo.live(p, format: settings.liveFormat, from: .fresh), !new.channels.isEmpty, !Task.isCancelled else { return }
        noteExpiry(p)
        guard await differs(new.channels, live.value?.channels) || new.groups != live.value?.groups, !Task.isCancelled else { return }
        live = .ready(new)
        matchAgain()
    }

    func loadLive(_ p: Playlist, refresh: Bool = false) {
        live = .loading
        lastChannel = nil; channelOn = nil
        fromProvider = refresh ? ["movies", "series"] : []
        let format = settings.liveFormat
        run("live") { [weak self] in
            guard let self else { return }
            // What was saved last time opens at once; a newer list then replaces it quietly.
            if !refresh, let lib = try? await self.repo.live(p, format: format, from: .saved), !lib.channels.isEmpty {
                if Task.isCancelled { return }
                self.live = .ready(lib)
                self.ensureEpg()
                if (self.repo.savedAge(p, .live) ?? 0) > 1_800 { await self.renewLive(p) }
                return
            }
            do {
                let lib = try await self.repo.live(p, format: format)
                if Task.isCancelled { return }
                self.live = .ready(lib)
                self.noteExpiry(p)
                self.ensureEpg(force: refresh)
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                guard refresh, let lib = try? await self.repo.live(p, format: format, from: .saved), !lib.channels.isEmpty else {
                    self.live = .failed(self.message(error, secrets: self.secrets(p)))
                    return
                }
                if Task.isCancelled { return }
                // The films and series are no newer either.
                self.fromProvider = []
                self.live = .ready(lib)
                self.ensureEpg()
                self.kept(p, error)
            }
        }
    }

    private func noteExpiry(_ p: Playlist) {
        guard let a = repo.cachedAuth(p.id), let i = playlists.firstIndex(where: { $0.id == p.id }), playlists[i].expiresAt != a.expiresAt else { return }
        playlists[i].expiresAt = a.expiresAt
        repo.savePlaylists(playlists)
    }

    func retryLive() { if let p = activePlaylist { repo.invalidate(p.id, keepSaved: true); loadLive(p, refresh: true) } }

    func ensureMovies(force: Bool = false) {
        guard let p = activePlaylist else { return }
        if !force, movies.value != nil || movies.isLoading { return }
        movies = .loading
        run("movies") { [weak self] in
            guard let self else { return }
            let skipSaved = force || self.fromProvider.remove("movies") != nil
            if !skipSaved, let lib = try? await self.repo.movies(p, from: .saved) {
                if Task.isCancelled { return }
                self.movies = .ready(lib)
                guard (self.repo.savedAge(p, .movie) ?? 0) > 6 * 3_600 else { return }
                if let new = try? await self.repo.movies(p, from: .provider), !new.movies.isEmpty, await self.differs(new.movies, lib.movies) { self.movies = .ready(new) }
                return
            }
            do {
                let lib = try await self.repo.movies(p)
                if !Task.isCancelled { self.movies = .ready(lib) }
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                if skipSaved, let lib = try? await self.repo.movies(p, from: .saved) {
                    if !Task.isCancelled { self.movies = .ready(lib); self.kept(p, error) }
                } else { self.movies = .failed(self.message(error, secrets: self.secrets(p))) }
            }
        }
    }

    func ensureSeries(force: Bool = false) {
        guard let p = activePlaylist else { return }
        if !force, series.value != nil || series.isLoading { return }
        series = .loading
        run("series") { [weak self] in
            guard let self else { return }
            let skipSaved = force || self.fromProvider.remove("series") != nil
            if !skipSaved, let lib = try? await self.repo.series(p, from: .saved) {
                if Task.isCancelled { return }
                self.series = .ready(lib)
                guard (self.repo.savedAge(p, .series) ?? 0) > 6 * 3_600 else { return }
                if let new = try? await self.repo.series(p, from: .provider), !new.series.isEmpty, await self.differs(new.series, lib.series) { self.series = .ready(new) }
                return
            }
            do {
                let lib = try await self.repo.series(p)
                if !Task.isCancelled { self.series = .ready(lib) }
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                if skipSaved, let lib = try? await self.repo.series(p, from: .saved) {
                    if !Task.isCancelled { self.series = .ready(lib); self.kept(p, error) }
                } else { self.series = .failed(self.message(error, secrets: self.secrets(p))) }
            }
        }
    }

    func ensureSeasons(_ s: Series, force: Bool = false) {
        guard let p = playlists.first(where: { $0.id == s.ref.playlistId }) else { return }
        let key = s.id
        if !force, let cur = seasons[key], cur.value != nil || cur.isLoading { return }
        seasons[key] = .loading
        Task {
            do {
                let (list, extras) = try await repo.seriesInfo(p, s)
                seasons[key] = .ready(list)
                seriesExtras[key] = extras
            }
            catch { seasons[key] = .failed(message(error, secrets: secrets(p))) }
        }
    }

    func ensureMovieInfo(_ m: Movie) {
        guard movieInfo[m.id] == nil, let p = playlists.first(where: { $0.id == m.ref.playlistId }) else { return }
        movieInfo[m.id] = m
        Task { movieInfo[m.id] = await repo.movieDetails(p, m) }
    }

    // MARK: how big something is

    func weighs(_ key: String, _ bytes: Int64) { if bytes > 0, weights[key] != bytes { weights[key] = bytes } }
    /// In bytes: as its server says, or else about as the provider does; 0 if neither does.
    func weight(_ m: Movie) -> Int64 { weights[m.id] ?? (movieInfo[m.id] ?? m).extras.bytes }
    func weight(_ e: Episode) -> Int64 { weights[e.id] ?? e.bytes }

    #if os(iOS)
    /// For a film whose provider doesn't say: its server is asked. But only while nothing else comes from there and the subscription has a
    /// connection to spare: with a single one, whoever presses Play next would have to wait until the provider has noticed it's free again.
    func weigh(_ m: Movie) async {
        guard weight(m) == 0, player == nil, !DownloadManager.shared.isBusy, connections > 1, DownloadManager.shared.record(m.ref) == nil,
              let p = playlists.first(where: { $0.id == m.ref.playlistId }), let address = (try? repo.streamUrls(p, m.ref, format: settings.liveFormat))?.first,
              !address.lowercased().contains(".m3u8"), let url = URL(string: address), url.scheme?.lowercased().hasPrefix("http") == true else { return }
        var r = URLRequest(url: url)
        r.setValue(m.ref.userAgent.ifBlank(Http.userAgent), forHTTPHeaderField: "User-Agent")
        if !m.ref.referrer.isBlank { r.setValue(m.ref.referrer, forHTTPHeaderField: "Referer") }
        weighs(m.id, await Weigher.ask(r))
    }
    #endif

    /// The guide: the last one opens at once as long as it still says what's on, and a newer one then replaces it without
    /// anybody noticing.
    /// `anew`: a newer one is fetched whatever there is, and that stays until it's here.
    func ensureEpg(force: Bool = false, anew: Bool = false) {
        guard let p = activePlaylist, let lib = live.value else { return }
        let showing = epg.value
        if !force, !anew, epg.isLoading || fetchingEpg || showing.map({ nowMs() - $0.madeAt < Self.newEnough }) == true { return }
        if showing == nil || force { epg = .loading }
        epgTask?.cancel()
        fetchingEpg = true
        let channels = lib.channels, repo = self.repo
        epgTask = Task { [weak self] in
            defer { if !Task.isCancelled { self?.fetchingEpg = false } }
            func last() async -> (EpgData, [String: Int])? {
                await Task.detached(priority: .userInitiated) { repo.savedGuide(p).map { ($0, EpgMatcher.match(channels, $0)) } }.value
            }
            if !force, showing == nil, let (data, match) = await last() {
                guard let self, !Task.isCancelled else { return }
                self.open(data, match, channels.count)
                if nowMs() - data.madeAt < Self.newEnough { return }
            }
            do {
                let flag = CancelFlag()
                let (data, match) = try await withTaskCancellationHandler {
                    try await Task.detached(priority: .utility) {
                        let data = try await repo.epg(p, channels: channels, isActive: { !flag.isSet })
                        return (data, EpgMatcher.match(channels, data))
                    }.value
                } onCancel: { flag.set() }
                guard let self, !Task.isCancelled else { return }
                self.open(data, match, channels.count)
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                let old = force ? await last() : nil
                guard let self, !Task.isCancelled, self.epg.value == nil else { return }
                if let old { self.open(old.0, old.1, channels.count) } else { self.epg = .failed(self.message(error, secrets: self.secrets(p))) }
            }
        }
    }

    private func open(_ data: EpgData, _ match: [String: Int], _ channels: Int) {
        epgMatch = match
        epg = .ready(data)
        epgStamp += 1
        // The channels were replaced by newer ones in the meantime.
        if live.value?.channels.count != channels { matchAgain() }
    }

    /// Newer channels find their place in the guide that's there.
    private func matchAgain() {
        guard let data = epg.value, let channels = live.value?.channels else { return }
        Task { [weak self] in
            let m = await Task.detached(priority: .utility) { EpgMatcher.match(channels, data) }.value
            guard let self, self.epg.value === data else { return }
            self.epgMatch = m
            self.epgStamp += 1
        }
    }

    /// Some providers' guides say everything an hour early or late: all of it is moved, recordings and reminders too.
    func moveGuide(to minutes: Int) {
        guard let i = playlists.firstIndex(where: { $0.id == settings.activePlaylistId }) else { return }
        let to = max(-720, min(720, minutes)), by = to - playlists[i].guideShift
        guard by != 0 else { return }
        playlists[i].guideMinutes = to == 0 ? nil : to
        repo.savePlaylists(playlists)
        let p = playlists[i], repo = self.repo
        catchupLists = [:]
        moveReminders(p, minutes: by)
        guard epg.value != nil else { ensureEpg(force: true); return }
        epgTask?.cancel(); fetchingEpg = false
        guideMove?.cancel()
        guideMove = Task { [weak self] in
            // The one that's here shows it at once. It was cut to what's near, so a new one follows when nobody moves it any more.
            let moved = await Task.detached(priority: .userInitiated) { repo.savedGuide(p) }.value
            guard let self, !Task.isCancelled else { return }
            if let moved { self.epg = .ready(moved); self.epgStamp += 1 }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, self.activePlaylist?.id == p.id else { return }
            self.ensureEpg(anew: true)
        }
    }
    private var guideMove: Task<Void, Never>?

    /// A channel and what the guide says is on, to see whether it's right: the one that was watched last, or the first that has one.
    var guideExample: (channel: String, now: Programme)? {
        guard epg.value != nil, let list = live.value?.channels else { return nil }
        let last = visibleHistory.filter { $0.ref.kind == .live }.sorted { $0.updatedAt > $1.updatedAt }.prefix(5).compactMap { channel(for: $0.ref) }
        for c in last + list.prefix(400) where epgMatch[c.id] != nil {
            if let now = nowNext(c).0, !isRestricted(c.ref) { return (shownName(c), now) }
        }
        return nil
    }

    func programmes(for ch: Channel) -> [Programme] {
        guard let data = epg.value, let n = epgMatch[ch.id] else { return [] }
        return data.list(n)
    }

    /// When the guide of a channel begins and ends.
    func guideSpan(_ ch: Channel) -> (from: Int, to: Int)? {
        guard let data = epg.value, let n = epgMatch[ch.id] else { return nil }
        return data.span(n)
    }

    func nowNext(_ ch: Channel, now: Int = nowMs()) -> (Programme?, Programme?) {
        guard let data = epg.value, let n = epgMatch[ch.id] else { return (nil, nil) }
        return data.nowNext(n, now: now)
    }

    // MARK: catch-up

    /// Past programmes for a catch-up channel: from the provider (Xtream) or from the TV guide (M3U).
    func catchup(for ch: Channel) -> Load<[Programme]> {
        guard let p = playlists.first(where: { $0.id == ch.ref.playlistId }) else { return .failed("This channel's playlist was deleted.") }
        if p.type == .xtream { return catchupLists[ch.id] ?? .loading }
        switch epg {
        case .ready: return .ready(programmes(for: ch))
        case .failed(let m): return .failed("Catch-up for this playlist uses the TV guide, which couldn't be loaded. \(m)")
        default: return .loading
        }
    }

    func ensureCatchup(_ ch: Channel, force: Bool = false) {
        guard let p = playlists.first(where: { $0.id == ch.ref.playlistId }) else { return }
        if p.type != .xtream { ensureEpg(force: force); return }
        let key = ch.id
        if !force, let cur = catchupLists[key], cur.value != nil || cur.isLoading { return }
        catchupLists[key] = .loading
        Task {
            do { catchupLists[key] = .ready(try await repo.catchupListings(p, ch)) }
            catch { catchupLists[key] = .failed(message(error, secrets: secrets(p))) }
        }
    }

    func playCatchup(_ ch: Channel, _ prog: Programme) {
        guard let item = catchupItem(ch, prog) else { return show("This channel's playlist was deleted.", error: true) }
        open([item], index: 0, startAt: resumePosition(item))
    }

    /// The playable item for a past (or on-now) programme on a catch-up channel.
    func catchupItem(_ ch: Channel, _ prog: Programme, subtitle: String? = nil) -> PlayItem? {
        guard let p = playlists.first(where: { $0.id == ch.ref.playlistId }) else { return nil }
        let ref: MediaRef
        if p.type == .xtream {
            let computed = Catchup.xtreamStart(for: prog.start, timeZoneId: repo.serverTimezone(p))
            let start = prog.serverStart.ifBlank(computed)
            ref = MediaRef(playlistId: p.id, kind: .catchup, id: "\(ch.ref.id)|\(start)|\(Catchup.durationMinutes(prog))|\(computed)", ext: "ts")
        } else {
            let url = Catchup.m3uUrl(channelUrl: ch.ref.directUrl, type: ch.catchupType, source: ch.catchupSource,
                                     start: prog.start, stop: prog.stop, now: nowMs())
            ref = MediaRef(playlistId: p.id, kind: .catchup, id: "\(ch.ref.id)|\(prog.start)|\(prog.stop)", directUrl: url,
                           userAgent: ch.ref.userAgent, referrer: ch.ref.referrer)
        }
        return PlayItem(ref: ref, title: prog.title, subtitle: subtitle ?? "\(shownName(ch)), \(Fmt.dayTime(prog.start, use24h: settings.use24h))", image: ch.logo, airedFrom: prog.start)
    }

    /// Length of a recording in ms, 0 if unknown.
    func catchupLength(_ item: PlayItem) -> Int {
        item.ref.kind == .catchup ? Catchup.lengthMs(id: item.ref.id, m3u: !item.ref.directUrl.isEmpty) : 0
    }

    /// Addresses for a recording from `minutes` into it.
    func catchupUrls(_ item: PlayItem, fromMinute minutes: Int) throws -> [String] {
        guard minutes > 0 else { return try resolveUrls(item) }
        var moved = item
        if item.ref.directUrl.isEmpty {
            moved.ref.id = Catchup.later(id: item.ref.id, minutes: minutes)
            return try resolveUrls(moved)
        }
        let parts = item.ref.id.components(separatedBy: "|")
        guard parts.count >= 3, let start = parts[parts.count - 2].whole, let stop = parts[parts.count - 1].whole else { return try resolveUrls(item) }
        let channelId = parts.dropLast(2).joined(separator: "|")
        guard let ch = live.value?.channels.first(where: { $0.ref.playlistId == item.ref.playlistId && $0.ref.id == channelId }) else { return try resolveUrls(item) }
        return [Catchup.m3uUrl(channelUrl: ch.ref.directUrl, type: ch.catchupType, source: ch.catchupSource,
                               start: start + minutes * 60_000, stop: stop, now: nowMs())]
    }

    /// This channel's recordings come as one piece that can be kept.
    func keepsTapes(_ c: Channel) -> Bool { c.ref.directUrl.isEmpty || c.catchupType.trimmed.lowercased() == "xc" }

    /// True when the provider only allows one connection (or doesn't say), so a download must wait while something plays.
    func oneConnection(_ ref: MediaRef) -> Bool {
        guard let p = playlists.first(where: { $0.id == ref.playlistId }) else { return true }
        return (repo.cachedAuth(p.id)?.maxConnections ?? 1) <= 1
    }

    // MARK: phone pairing

    var pairingLink: String { Pairing.link(pageUrl: AppInfo.pairingPageUrl, pairing) }

    func checkPhonePlaylists(force: Bool = false) {
        if phoneTask != nil { return }
        if !force && Date().timeIntervalSince(lastPhoneCheck) < 8 { return }
        lastPhoneCheck = Date()
        let id = pairing
        phoneTask = Task { [weak self] in
            guard let self else { return }
            defer { self.phoneTask = nil }
            do {
                let messages = try await PairingRelay.poll(topic: id.topic, since: self.pairingSince)
                for m in messages {
                    if let text = try? Pairing.decrypt(id, message: m.text), let r = try? Pairing.parsePlaylist(text) {
                        await self.importFromPhone(r)
                    }
                    self.pairingSince = m.id
                    self.repo.savePairing(id, since: m.id)
                }
                self.phoneStatus = "Last checked \(Fmt.clock(nowMs(), use24h: self.settings.use24h))"
            } catch {
                self.phoneStatus = "Couldn't check for playlists from your phone: \(self.message(error))"
            }
        }
    }

    func importFromPhone(_ r: RemotePlaylist, from: String = "your phone") async {
        do {
            let link = r.type == "m3u" ? XtreamUrls.parseGetPhpLink(r.url) : nil
            var built: Playlist
            if r.type == "xtream" || link != nil {
                let user = link?.username ?? r.username
                let pass = link?.password ?? r.password
                let (base, auth) = try await repo.verifyXtream(server: link?.server ?? r.server, username: user, password: pass)
                built = Playlist(id: newId(), name: r.name.ifBlank(hostName(base)), type: .xtream, source: base, username: user,
                                 password: pass, epgUrl: r.epgUrl, addedAt: nowMs(), expiresAt: auth.expiresAt)
            } else {
                let id = newId()
                let lib = try await repo.fetchM3u(playlistId: id, url: r.url)
                built = Playlist(id: id, name: r.name.ifBlank(hostName(r.url)), type: .m3uUrl, source: r.url, epgUrl: r.epgUrl,
                                 addedAt: nowMs(), advertisedEpgUrl: lib.epgUrl)
            }
            // The same login sent twice updates the existing playlist instead of adding a copy.
            if let existing = playlists.first(where: { $0.type == built.type && $0.source == built.source && $0.username == built.username }) {
                built.id = existing.id
                built.addedAt = existing.addedAt
            }
            let first = activePlaylist == nil, along = r.favourites.values.reduce(0) { $0 + $1.count }
            if along > 0 {
                for (kind, ids) in r.favourites { comingFavourites["\(built.id)|\(kind.rawValue)"] = ids }
                if r.ownOrder, r.favourites[.live] != nil { comingFavourites["\(built.id)|order"] = ["1"] }
                repo.saveComing(comingFavourites)
            }
            let with = along == 0 ? "" : along == 1 ? ", with its favourite" : ", with its \(along) favourites"
            upsert(built, activate: first)
            if first {
                section = .home
                show("Added \(built.name) from \(from)\(with)")
            } else if built.id == settings.activePlaylistId {
                bring(.live); bring(.movie); bring(.series)
                show("\(built.name) came from \(from) again\(with).")
            } else {
                show("Added \(built.name) from \(from)\(with). Choose it in Playlists to use it.")
            }
        } catch {
            show("The playlist from \(from) couldn't be added: \(message(error, secrets: [r.password, r.username]))", error: true)
        }
    }

    /// Sends a playlist to a TV. Returns what went wrong, or nil when it's on its way.
    func send(_ p: Playlist, to tv: Pairing.Television, favourites along: Bool = false) async -> String? {
        do { try await PairingRelay.send(try Pairing.message(p, for: tv, favourites: along ? favourites(in: p) : []), to: tv.topic); return nil }
        catch { return message(error, secrets: secrets(p)) }
    }
    /// The ones that another device can find in its own lists.
    func favourites(in p: Playlist) -> [Favourite] { favourites.filter { $0.ref.playlistId == p.id && [.live, .movie, .series].contains($0.ref.kind) } }

    /// What was a favourite on the phone that a playlist came from is one here too, as soon as the list it's in has come.
    private func bring(_ kind: ContentKind) {
        guard !comingFavourites.isEmpty, let p = activePlaylist, let wanted = comingFavourites["\(p.id)|\(kind.rawValue)"] else { return }
        let set = Set(wanted)
        var here: [String: Favourite] = [:]
        switch kind {
        case .live: for c in live.value?.channels ?? [] where set.contains(c.ref.id) { here[c.ref.id] = Favourite(ref: c.ref, title: c.name, image: c.logo, group: c.group, addedAt: 0) }
        case .movie: for m in movies.value?.movies ?? [] where set.contains(m.ref.id) { here[m.ref.id] = Favourite(ref: m.ref, title: m.name, image: m.poster, group: m.group, addedAt: 0) }
        case .series: for s in series.value?.series ?? [] where set.contains(s.ref.id) { here[s.ref.id] = Favourite(ref: s.ref, title: s.name, image: s.poster, group: s.group, addedAt: 0) }
        default: return
        }
        // Nothing has come yet.
        guard kind == .live ? live.value != nil : kind == .movie ? movies.value != nil : series.value != nil else { return }
        comingFavourites["\(p.id)|\(kind.rawValue)"] = nil
        // In the order they have there.
        let sorted = kind == .live && comingFavourites["\(p.id)|order"] != nil
        if sorted { comingFavourites["\(p.id)|order"] = nil }
        repo.saveComing(comingFavourites)
        let now = nowMs()
        let fresh = wanted.enumerated().compactMap { i, id -> Favourite? in var f = here[id]; f?.addedAt = now + i; return f }.filter { !isFavourite($0.ref) }
        if !fresh.isEmpty { favourites += fresh }
        if sorted { favourites = favourites.inOrder(wanted.compactMap { here[$0]?.ref.key }) }
        if !fresh.isEmpty || sorted { repo.saveFavourites(favourites) }
    }

    /// The favourite channels in their order, without those behind the PIN.
    var favouriteChannels: [Channel] { visibleFavourites.filter { $0.ref.kind == .live }.compactMap { channel(for: $0.ref) } }
    func sortFavourites(_ list: [Channel]) { favourites = favourites.inOrder(list.map(\.ref.key)); repo.saveFavourites(favourites) }

    /// A link that was opened from somewhere else: the code of a TV.
    func opened(_ url: URL) { if let tv = Pairing.television(url.absoluteString) { sending = Sending(tv: tv) } }

    /// Makes a new QR code / link; the old one stops working.
    func resetPhoneLink() {
        pairing = Pairing.generate()
        pairingSince = ""
        repo.savePairing(pairing, since: "")
        show("New phone link created. The old QR code no longer works.")
    }

    // MARK: settings & library

    func setLiveFormat(_ f: LiveFormat) {
        settings.liveFormat = f
        repo.saveSettings(settings)
        if let p = activePlaylist { loadLive(p) }
    }

    func setPlayerEngine(_ e: PlayerEngine) { settings.playerEngine = e; repo.saveSettings(settings) }

    func setLayout(_ v: AppLayout) {
        // Only the simple list has that one.
        if lastGroup[.live] == Self.recent { lastGroup[.live] = nil }
        // The pages of the new one say where the picture may stand.
        if settings.layout != v { dockKeeper = nil; liveDock = nil }
        settings.layout = v; repo.saveSettings(settings)
    }
    func setGroupOrder(_ v: GroupOrder) { settings.groupOrder = v; repo.saveSettings(settings) }
    func setChannelsByName(_ v: Bool) { settings.channelsByName = v; repo.saveSettings(settings) }
    func setUse24h(_ v: Bool) { settings.use24h = v; repo.saveSettings(settings) }
    func setTidyNames(_ v: Bool) { settings.tidyNames = v; repo.saveSettings(settings) }
    func setRoomLight(_ v: Bool) { settings.roomLight = v; repo.saveSettings(settings) }
    func setFillsTv(_ v: Bool) { settings.fillsTv = v; repo.saveSettings(settings) }
    func setInPhoneSearch(_ v: Bool) { settings.inPhoneSearch = v; repo.saveSettings(settings) }
    func setAutoplayNext(_ v: Bool) { settings.autoplayNext = v; repo.saveSettings(settings) }
    func setEvenSound(_ v: Bool) { settings.evenSound = v; repo.saveSettings(settings) }
    /// Films and channels in several languages begin in this one; as they're sent when it's empty.
    func setSoundIn(_ language: String) { settings.soundIn = language; repo.saveSettings(settings) }
    func setSubtitles(_ key: String, _ to: SubtitleChoice?) { settings.setSubtitles(key, to); repo.saveSettings(settings) }
    func setWords(_ v: WordSize) { settings.words = v; repo.saveSettings(settings) }
    func setShape(_ v: PictureShape, of key: String) { settings.shapeOf[key] = v == .sent ? nil : v; repo.saveSettings(settings) }
    func setWordsBoxed(_ v: Bool) { settings.wordsBoxed = v; repo.saveSettings(settings) }
    func setOpenLast(_ v: Bool) { settings.openLast = v; repo.saveSettings(settings) }
    func setListens(_ v: Bool) { settings.listens = v; repo.saveSettings(settings) }
    #if os(iOS)
    func setLanes(_ n: Int) { settings.lanes = n; repo.saveSettings(settings); DownloadManager.shared.wished = n }
    func setSavesOnMobile(_ on: Bool) { settings.savesOnMobile = on; repo.saveSettings(settings); DownloadManager.shared.onMobile = on }
    func setClearsWatched(_ on: Bool) { settings.clearsWatched = on; repo.saveSettings(settings) }
    func setKeepsNext(_ n: Int) { settings.keepsNext = n; repo.saveSettings(settings) }
    /// A day after a download was watched to the end it's thrown away, for those who want that.
    func clearWatched() {
        guard settings.clearsWatched else { return }
        let dl = DownloadManager.shared, on = player == nil ? "" : nowPlayingKey
        dl.delete(Kept.watched(dl.records, history, before: nowMs() - 86_400_000).filter { $0.id != on }.map(\.ref))
    }
    /// How many devices the subscription is for, as far as the provider says so.
    var connections: Int { activePlaylist.flatMap { repo.cachedAuth($0.id)?.maxConnections } ?? 0 }
    #endif
    /// The sound of one channel or film, or of everything, so many milliseconds later (or sooner).
    func moveLips(_ item: PlayItem?, by ms: Int) { settings.moveLips(item?.soundKey, by: ms); repo.saveSettings(settings) }
    /// One thing is taken out of what was watched.
    func forget(_ e: WatchEntry) {
        withAnimation(.easeOut(duration: 0.25)) { history.removeAll { $0.id == e.id } }
        var out = settings.historyWithout; out[e.id] = nowMs()
        settings.historyWithout = Dictionary(uniqueKeysWithValues: out.sorted { $0.value > $1.value }.prefix(80).map { ($0.key, $0.value) })
        repo.saveSettings(settings); repo.saveHistory(history); meetOthers()
    }
    func clearHistory() { history = []; nexts = [:]; settings.historyCleared = nowMs(); settings.historyWithout = [:]; repo.saveSettings(settings); repo.saveHistory(history); repo.saveNexts(nexts); meetOthers(); show("Watch history cleared") }
    func clearFavourites() { favourites = []; repo.saveFavourites(favourites); show("Favourites cleared") }

    func eraseEverything() {
        player = nil
        unsayAll(); for p in playlists { unsay(p) }
        repo.eraseEverything()
        #if os(iOS)
        Speech.shared.forget(); PhoneSearch.forget()
        #endif
        playlists = []; history = []; nexts = [:]; favourites = []; comingFavourites = [:]; settings = AppSettings()
        clearCatalogues()
        pairing = Pairing.generate()
        pairingSince = ""
        repo.savePairing(pairing, since: "")
        section = .playlists
        show("Everything was erased from this device")
    }

    func isFavourite(_ ref: MediaRef) -> Bool { !favouriteKeys.isEmpty && favouriteKeys.contains(ref.key) }

    func toggleFavourite(_ ref: MediaRef, title: String, image: String, group: String) {
        if isFavourite(ref) {
            favourites.removeAll { $0.ref.key == ref.key }
            show("Removed from favourites")
        } else {
            favourites.append(Favourite(ref: ref, title: title, image: image, group: group, addedAt: nowMs()))
            show("Added to favourites")
        }
        repo.saveFavourites(favourites)
    }

    func toggleFavourite(_ c: Channel) { toggleFavourite(c.ref, title: c.name, image: c.logo, group: c.group) }
    func toggleFavourite(_ m: Movie) { toggleFavourite(m.ref, title: m.name, image: m.poster, group: m.group) }
    func toggleFavourite(_ s: Series) { toggleFavourite(s.ref, title: s.name, image: s.poster, group: s.group) }

    func search(_ q: String) -> SearchResults {
        let words = Fmt.fold(q).split(separator: " ").map(String.init)
        if words.isEmpty { return SearchResults() }
        func hit(_ name: String) -> Bool { let t = Fmt.fold(name); return words.allSatisfy { t.contains($0) } }
        return SearchResults(
            channels: Array((liveShown.value?.channels ?? []).lazy.filter { hit($0.name) }.prefix(60)),
            movies: Array((moviesShown.value?.movies ?? []).lazy.filter { hit($0.name) }.prefix(60)),
            series: Array((seriesShown.value?.series ?? []).lazy.filter { hit($0.name) }.prefix(60))
        )
    }

    func channel(for ref: MediaRef) -> Channel? {
        guard let list = live.value?.channels else { return nil }
        if !channelPlaces.isEmpty {
            guard let i = channelPlaces[ref.key], i < list.count else { return nil }
            return list[i]
        }
        return list.first { $0.ref.id == ref.id && $0.ref.playlistId == ref.playlistId }
    }

    private func placeChannels() {
        channelPlaces = [:]
        placing?.cancel()
        guard let list = live.value?.channels, !list.isEmpty else { return }
        placing = Task { [weak self] in
            let m = await Task.detached(priority: .userInitiated) {
                Dictionary(list.enumerated().map { ($0.element.ref.key, $0.offset) }, uniquingKeysWith: { a, _ in a })
            }.value
            if !Task.isCancelled { self?.channelPlaces = m }
        }
    }

    // MARK: names as they're shown

    #if os(iOS)
    func shownName(_ c: Channel) -> String { Tidy.channel(c.name).title }
    func shownGroup(_ g: String) -> String { Tidy.group(g).title }
    func shownFilm(_ n: String) -> String { Tidy.film(n).title }
    #else
    func shownName(_ c: Channel) -> String { c.name }
    func shownGroup(_ g: String) -> String { g }
    func shownFilm(_ n: String) -> String { n }
    #endif

    // MARK: playback

    func open(_ items: [PlayItem], index: Int, startAt: Int) {
        guard !items.isEmpty else { return }
        let i = max(0, min(index, items.count - 1))
        if isRestricted(items[i].ref, parentId: items[i].parentId) {
            requestUnlock { [weak self] in self?.player = PlayerRequest(items: items, index: i, startAtMs: startAt) }
            return
        }
        // Channel lists skip locked channels so changing channel can't reach them.
        let allowed = items.enumerated().filter { $0.offset == i || !isRestricted($0.element.ref, parentId: $0.element.parentId) }
        let newIndex = allowed.firstIndex { $0.offset == i } ?? 0
        player = PlayerRequest(items: allowed.map { $0.element }, index: newIndex, startAtMs: startAt)
    }

    /// Live categories and their channels for the player's side panel (hidden and locked ones left out).
    var liveGroupsForPanel: [String] { liveShown.value?.groups ?? [] }
    func liveChannelsForPanel(_ group: String?) -> [Channel] {
        let all = liveShown.value?.channels ?? []
        let list = group.map { g in all.filter { $0.isIn(g) } } ?? all
        return list.filter { !isRestricted($0.ref) }
    }
    func panelItems(_ channels: [Channel]) -> [PlayItem] { channels.map(item) }

    func closePlayer() { player = nil; repo.saveHistory(history); meetOthers(after: 2) }
    /// How that went which has just been closed by hand: for how many minutes it was on, how often it had to wait, and whether there was an error.
    var watchedLast: (minutes: Int, stops: Int, failed: Bool)?

    private func item(_ c: Channel) -> PlayItem { PlayItem(ref: c.ref, title: c.name, subtitle: c.group, image: c.logo) }

    func playChannel(_ c: Channel, context: [Channel]) {
        let near = around(c, in: context)
        open(near.list.map(item), index: near.index, startAt: 0)
    }

    /// The channels around one in its list. They're enough for next and previous, and a list can have tens of thousands.
    func around(_ c: Channel, in context: [Channel]) -> (list: [Channel], index: Int) {
        var list = context
        var idx = list.firstIndex { $0.ref.id == c.ref.id && $0.ref.playlistId == c.ref.playlistId } ?? -1
        // Not in that list (any more): it still plays, in front of the others.
        if idx < 0 { list.insert(c, at: 0); idx = 0 }
        if list.count > 900 {
            let from = max(0, idx - 400)
            list = Array(list[from..<min(list.count, idx + 400)]); idx -= from
        }
        // Titles between channels ("##### SPORT #####") aren't stops on the way.
        let real = list.enumerated().filter { $0.offset == idx || !Names.isHeading($0.element.name) }
        return (real.map(\.element), real.firstIndex { $0.offset == idx } ?? 0)
    }

    func playMovie(_ m: Movie) {
        let it = PlayItem(ref: m.ref, title: m.name, subtitle: [m.year, shownGroup(m.group)].filter { !$0.isBlank }.joined(separator: ", "), image: m.poster)
        open([it], index: 0, startAt: resumePosition(it))
    }

    private func items(_ s: Series, _ all: [Season]) -> [PlayItem] {
        all.flatMap { season in
            season.episodes.map { e in
                PlayItem(ref: e.ref, title: e.title, subtitle: "\(shownFilm(s.name)), S\(season.number) E\(e.number)",
                         image: e.image.ifBlank(s.poster), parentId: s.id, poster: s.poster)
            }
        }
    }

    /// All the episodes of the series that one belongs to, for one that was opened by itself. Without internet it's those that are downloaded.
    func episodes(around item: PlayItem) async -> [PlayItem]? {
        guard item.ref.kind == .episode, !item.parentId.isEmpty else { return nil }
        if let all = await allEpisodes(around: item) { return all }
        let there = Kept.episodes(of: item.parentId, in: DownloadManager.shared.records)
        return there.count > 1 && !Task.isCancelled ? there.map(\.playItem) : nil
    }
    /// `anew`: as the provider has them now, not as they were when somebody looked at them before.
    func allEpisodes(around item: PlayItem, anew: Bool = false) async -> [PlayItem]? {
        guard let p = playlists.first(where: { $0.id == item.ref.playlistId }) else { return nil }
        if p.id == activePlaylist?.id {
            ensureSeries()
            for _ in 0..<120 where series.isLoading { try? await Task.sleep(nanoseconds: 250_000_000) }
        }
        let id = item.parentId.components(separatedBy: "|").dropFirst(2).joined(separator: "|")
        guard !Task.isCancelled, !id.isEmpty else { return nil }
        let s = series.value?.series.first { $0.id == item.parentId }
            ?? Series(ref: MediaRef(playlistId: p.id, kind: .series, id: id), name: item.subtitle.components(separatedBy: ", S").dropLast().joined(separator: ", S").ifBlank(item.title), group: "", poster: item.image)
        if !anew, let all = seasons[s.id]?.value { return items(s, all) }
        guard let (all, extras) = try? await repo.seriesInfo(p, s), !all.isEmpty else { return nil }
        seasons[s.id] = .ready(all); seriesExtras[s.id] = extras
        return items(s, all)
    }

    func playEpisode(_ s: Series, all: [Season], _ ep: Episode) {
        let items = self.items(s, all)
        let idx = items.firstIndex { $0.ref.key == ep.ref.key } ?? 0
        open(items, index: idx, startAt: items.isEmpty ? 0 : resumePosition(items[idx]))
    }

    /// The channels that were watched, the last one first.
    var recentChannels: [Channel] {
        visibleHistory.filter { $0.ref.kind == .live && $0.ref.playlistId == settings.activePlaylistId }.sorted { $0.updatedAt > $1.updatedAt }.compactMap { channel(for: $0.ref) }
    }

    /// The channel that was on last, if the playlist still has it.
    var lastWatchedChannel: WatchEntry? {
        visibleHistory.filter { $0.ref.kind == .live && $0.ref.playlistId == settings.activePlaylistId }.max { $0.updatedAt < $1.updatedAt }.flatMap { channel(for: $0.ref) == nil ? nil : $0 }
    }

    func playEntry(_ e: WatchEntry, fromStart: Bool = false) {
        if e.ref.kind == .live, let lib = live.value, let c = channel(for: e.ref) {
            playChannel(c, context: lib.channels.filter { $0.isIn(c.group) })
            // The simple list has the picture on top; a touch fills the screen with it.
            if settings.layout == .list { playerMini = player != nil }
            return
        }
        let it = PlayItem(ref: e.ref, title: e.title, subtitle: e.subtitle, image: e.image, parentId: e.parentId)
        open([it], index: 0, startAt: fromStart ? 0 : resumePosition(it))
    }

    /// Addresses to try for an item, best first. A downloaded copy comes first, so it plays offline.
    func resolveUrls(_ item: PlayItem) throws -> [String] {
        let local = DownloadManager.shared.localURL(item.ref).map { [$0.absoluteString] } ?? []
        guard let p = playlists.first(where: { $0.id == item.ref.playlistId }) else {
            if !local.isEmpty { return local }
            throw UserFacingError("The playlist for this item was deleted.")
        }
        if local.isEmpty { return try repo.streamUrls(p, item.ref, format: settings.liveFormat) }
        return local + ((try? repo.streamUrls(p, item.ref, format: settings.liveFormat)) ?? [])
    }

    // MARK: downloads

    func download(_ item: PlayItem) {
        do {
            guard let p = playlists.first(where: { $0.id == item.ref.playlistId }) else {
                throw UserFacingError("The playlist for this item was deleted.")
            }
            let name = "“\(shownFilm(item.title))”", size = weightOf(item), free = DownloadManager.room
            if size > 0, free > 0, size > free { throw UserFacingError("There isn't enough room: \(name) is \(Weight.words(size)), and there's \(Weight.words(free)) free.") }
            try DownloadManager.shared.start(item, urls: try repo.streamUrls(p, item.ref, format: settings.liveFormat))
            if player != nil && oneConnection(item.ref) { return show("\(name) will download when you stop watching.") }
            Task {
                // How big it is comes with the first of it.
                for _ in 0..<20 where weightOf(item) == 0 && DownloadManager.shared.isRunning(item.ref) { try? await Task.sleep(nanoseconds: 100_000_000) }
                guard let r = DownloadManager.shared.record(item.ref), r.failure.isEmpty else { return }
                let n = Weight.words(weightOf(item))
                show("Downloading \(name)\(n.isEmpty ? "" : ", \(n)"). That's fastest while the app is open, and it goes on when you leave.")
            }
        } catch {
            show((error as? UserFacingError)?.message ?? "This video can't be downloaded.", error: true)
        }
    }

    private func weightOf(_ item: PlayItem) -> Int64 {
        if let n = weights[item.ref.key] { return n }
        if item.ref.kind == .movie { return movieInfo[item.ref.key]?.extras.bytes ?? 0 }
        return seasons[item.parentId]?.value?.lazy.flatMap(\.episodes).first { $0.ref.key == item.ref.key }?.bytes ?? 0
    }

    func episodeItem(_ s: Series, _ e: Episode) -> PlayItem {
        PlayItem(ref: e.ref, title: e.title, subtitle: "\(shownFilm(s.name)), S\(e.season) E\(e.number)", image: e.image.ifBlank(s.poster), parentId: s.id, poster: s.poster)
    }

    /// A whole season, one episode after another.
    func download(_ s: Series, _ episodes: [Episode]) {
        guard let p = playlists.first(where: { $0.id == s.ref.playlistId }) else { return show("The playlist for this item was deleted.", error: true) }
        var n = 0
        do {
            for e in episodes { try DownloadManager.shared.start(episodeItem(s, e), urls: try repo.streamUrls(p, e.ref, format: settings.liveFormat)); n += 1 }
        } catch { if n == 0 { return show((error as? UserFacingError)?.message ?? "These videos can't be downloaded.", error: true) } }
        show(player != nil && oneConnection(s.ref) ? "\(n) episode\(n == 1 ? "" : "s") will download when you stop watching." : "Downloading \(n) episode\(n == 1 ? "" : "s"), one after another. That's fastest while the app is open.")
    }

    func playDownload(_ r: DownloadRecord) {
        let it = r.playItem
        open([it], index: 0, startAt: resumePosition(it))
    }

    func resumePosition(_ item: PlayItem) -> Int {
        guard !item.isLive, let e = history.first(where: { $0.ref.key == item.ref.key }), e.durationMs > 0 else { return 0 }
        if e.positionMs < 30_000 || e.positionMs > e.durationMs * 95 / 100 { return 0 }
        return e.positionMs
    }

    /// The channel that was on before this one, for going back and forth between two matches.
    @Published private(set) var lastChannel: Channel?
    private var channelOn: Channel?

    /// What the player needs to go back to it: the channels of its category, and which one of them it is.
    func lastSeat() -> (items: [PlayItem], index: Int)? {
        guard let c = lastChannel, let all = liveShown.value?.channels, !isRestricted(c.ref) else { return nil }
        let near = around(c, in: all.filter { $0.isIn(c.group) && !isRestricted($0.ref) })
        return (near.list.map(item), near.index)
    }

    func onStarted(_ item: PlayItem) {
        if item.isLive, channelOn?.ref.key != item.ref.key, let c = channel(for: item.ref) { lastChannel = channelOn; channelOn = c }
        if nowPlayingKey != item.ref.key { nowPlayingKey = item.ref.key }
        let existing = history.first { $0.ref.key == item.ref.key }
        let entry = WatchEntry(ref: item.ref, title: item.title, subtitle: item.subtitle, image: item.image,
                               positionMs: existing?.positionMs ?? 0, durationMs: existing?.durationMs ?? 0,
                               updatedAt: nowMs(), parentId: item.parentId, locked: isUnderLock(item.ref, parentId: item.parentId, known: existing?.locked) ? true : nil)
        history = Following.trimmed([entry] + history.filter { $0.ref.key != item.ref.key })
        repo.saveHistory(history)
        lastHistorySave = Date()
        #if os(iOS)
        readies(item)
        #endif
    }

    func onProgress(_ item: PlayItem, positionMs: Int, durationMs: Int, final: Bool) {
        guard let i = history.firstIndex(where: { $0.ref.key == item.ref.key }) else { return }
        history[i].positionMs = positionMs
        history[i].durationMs = durationMs
        history[i].updatedAt = nowMs()
        if final || Date().timeIntervalSince(lastHistorySave) > 30 {
            repo.saveHistory(history)
            lastHistorySave = Date()
        }
        if final { follows(history[i]) }
    }
}

enum Fmt {
    static func clock(_ ms: Int, use24h: Bool) -> String { format(ms, use24h ? "HH:mm" : "h:mm a") }
    static func dayTime(_ ms: Int, use24h: Bool) -> String { format(ms, use24h ? "EEE d MMM, HH:mm" : "EEE d MMM, h:mm a") }
    static func day(_ ms: Int) -> String { format(ms, "EEE d MMM") }
    /// "today at 18:40", "yesterday at 9:12", "on Friday 25 December".
    static func when(_ ms: Int, use24h: Bool) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        if Calendar.current.isDateInToday(d) { return "today at \(clock(ms, use24h: use24h))" }
        if Calendar.current.isDateInYesterday(d) { return "yesterday at \(clock(ms, use24h: use24h))" }
        return "on " + format(ms, "EEEE d MMMM")
    }

    /// Making a date formatter takes longer than using it a hundred times.
    private static let lock = NSLock()
    private static var formatters: [String: DateFormatter] = [:]
    static func format(_ ms: Int, _ pattern: String) -> String {
        lock.lock(); defer { lock.unlock() }
        let f: DateFormatter
        if let kept = formatters[pattern], kept.timeZone == TimeZone.current { f = kept } else {
            f = DateFormatter(); f.dateFormat = pattern; formatters[pattern] = f
        }
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    /// "1 h 30 min later": by how much the guide is moved.
    static func shift(_ minutes: Int) -> String {
        if minutes == 0 { return "As your provider sends it" }
        let m = abs(minutes)
        return [m >= 60 ? "\(m / 60) h" : "", m % 60 > 0 ? "\(m % 60) min" : ""].filter { !$0.isEmpty }.joined(separator: " ") + (minutes > 0 ? " later" : " earlier")
    }

    static func duration(_ ms: Int) -> String {
        let s = max(0, ms / 1000)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Lower-case and ordinary letters, accents removed, for search.
    static func fold(_ s: String) -> String { Names.fold(s) }
}
