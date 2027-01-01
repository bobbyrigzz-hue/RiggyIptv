import AppIntents
import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers

// What can be asked of the app from outside: by Siri, by a shortcut or the Action button, and in the iPhone's own search.

/// What was asked for, until the app is there and can do it (see Shortcuts in NowPlaying.swift).
@MainActor enum Wish {
    static func make(_ what: String) {
        SceneDelegate.waiting = what
        NotificationCenter.default.post(name: SceneDelegate.went, object: nil)
    }
}

// MARK: - Siri and shortcuts

struct ChannelEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Channel"
    static var defaultQuery = ChannelQuery()
    let id: String
    let name: String
    let group: String
    var displayRepresentation: DisplayRepresentation { group.isEmpty ? DisplayRepresentation(title: "\(name)") : DisplayRepresentation(title: "\(name)", subtitle: "\(group)") }
    init(_ e: Spoken.Entry) { id = Spoken.id(e); name = e.name; group = e.group }
}

struct ChannelQuery: EntityStringQuery {
    func entities(for ids: [String]) async throws -> [ChannelEntity] { ids.map { ChannelEntity(Spoken.entry($0)) } }
    func entities(matching text: String) async throws -> [ChannelEntity] { Spoken.find(text, in: Speech.shared.names()).map(ChannelEntity.init) }
    func suggestedEntities() async throws -> [ChannelEntity] { Spoken.mine(Speech.shared.names()).map(ChannelEntity.init) }
}

struct WatchChannel: AppIntent {
    static var title: LocalizedStringResource = "Watch a channel"
    static var description = IntentDescription("Opens RiggyIPTV with this channel on.")
    static var openAppWhenRun = true
    @Parameter(title: "Channel", requestValueDialog: "Which channel?") var channel: ChannelEntity
    static var parameterSummary: some ParameterSummary { Summary("Watch \(\.$channel)") }
    @MainActor func perform() async throws -> some IntentResult { Wish.make("watch\n" + channel.id); return .result() }
}

struct CarryOnWatching: AppIntent {
    static var title: LocalizedStringResource = "Carry on watching"
    static var description = IntentDescription("Opens RiggyIPTV with what you watched last, from where you were.")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { Wish.make("resume"); return .result() }
}

struct LookUp: AppIntent {
    static var title: LocalizedStringResource = "Search channels, movies and series"
    static var description = IntentDescription("Opens RiggyIPTV and looks for this.")
    static var openAppWhenRun = true
    @Parameter(title: "Text", requestValueDialog: "What are you looking for?") var text: String
    static var parameterSummary: some ParameterSummary { Summary("Search RiggyIPTV for \(\.$text)") }
    @MainActor func perform() async throws -> some IntentResult { Wish.make("look\n" + text); return .result() }
}

/// These need no setting up: they can be said, and they're offered when somebody looks for the app.
struct RiggyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WatchChannel(), phrases: ["Watch \(\.$channel) on \(.applicationName)", "Put on \(\.$channel) on \(.applicationName)", "Play \(\.$channel) in \(.applicationName)", "Watch TV on \(.applicationName)"],
                    shortTitle: "Watch a channel", systemImageName: "tv")
        AppShortcut(intent: CarryOnWatching(), phrases: ["Carry on watching on \(.applicationName)", "Continue watching on \(.applicationName)", "Resume \(.applicationName)"],
                    shortTitle: "Carry on watching", systemImageName: "play.circle")
        AppShortcut(intent: LookUp(), phrases: ["Search \(.applicationName)", "Look something up on \(.applicationName)"],
                    shortTitle: "Search", systemImageName: "magnifyingglass")
    }
    static var shortcutTileColor: ShortcutTileColor = .red
}

/// The channels' names, kept for Siri, who asks when the app isn't open. What's hidden or locked isn't among them.
final class Speech: @unchecked Sendable {
    static let shared = Speech()
    private let lock = NSLock()
    private var known: [Spoken.Entry]?
    private static var file: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("names.sealed") }

    func names() -> [Spoken.Entry] {
        lock.lock(); defer { lock.unlock() }
        if let known { return known }
        guard let d = try? Data(contentsOf: Self.file), let plain = SecureStore.shared.unseal(d) else { return [] }
        let all = String(decoding: plain, as: UTF8.self).split(separator: "\n").compactMap { l -> Spoken.Entry? in
            let p = l.split(separator: "\t", omittingEmptySubsequences: false)
            return p.count == 4 ? Spoken.Entry(key: String(p[0]), name: String(p[1]), group: String(p[2]), mine: Int(p[3]) ?? 0) : nil
        }
        known = all
        return all
    }

    func keep(_ all: [Spoken.Entry]) {
        lock.lock(); defer { lock.unlock() }
        guard all != known else { return }
        known = all
        func plain(_ s: String) -> String { s.contains { $0 == "\t" || $0.isNewline } ? s.map { $0 == "\t" || $0.isNewline ? " " : String($0) }.joined() : s }
        let text = all.map { "\($0.key)\t\(plain($0.name))\t\(plain($0.group))\t\($0.mine)" }.joined(separator: "\n")
        if let d = SecureStore.shared.seal(Data(text.utf8)) { try? d.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }

    func forget() {
        lock.lock(); defer { lock.unlock() }
        known = nil
        try? FileManager.default.removeItem(at: Self.file)
    }
}

// MARK: - the iPhone's own search

/// Favourites and downloads are found from the Home Screen as well.
enum PhoneSearch {
    struct Item: Equatable { var id: String, title: String, words: String, image: String, wide = false }
    private static let domain = "riggy"
    private static let work = DispatchQueue(label: "riggy.search", qos: .utility)

    static func forget() { CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) }
    static func keep(_ all: [Item]) async {
        var out: [CSSearchableItem] = []
        for (n, i) in all.enumerated() {
            let a = CSSearchableItemAttributeSet(contentType: .movie)
            a.title = i.title; a.contentDescription = i.words
            // (Without a picture it's there with the app's own.)
            if n < 80, XtreamUrls.hasScheme(i.image), let p = await Darkroom.shared.picture(i.image, px: CGSize(width: 180, height: i.wide ? 180 : 270), fit: i.wide) { a.thumbnailData = p.pngData() }
            let item = CSSearchableItem(uniqueIdentifier: i.id, domainIdentifier: domain, attributeSet: a)
            item.expirationDate = Date.distantFuture
            out.append(item)
        }
        if Task.isCancelled { return }
        let items = out
        try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain])
        try? await CSSearchableIndex.default().indexSearchableItems(items)
    }
}

extension AppModel {
    /// A channel for the example of what can be said to Siri: a favourite, or the last one that was watched.
    var toldToSiri: String { (favouriteChannels.first ?? recentChannels.first).map { shownName($0) } ?? "Sports 1" }
}

/// Keeps Siri and the iPhone's search up to date with what somebody likes, and does what they ask for.
struct Asked: ViewModifier {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var downloads = DownloadManager.shared
    func body(content: Content) -> some View {
        content
            .task(id: stamp) {
                // Nothing is written down while what's locked can be seen, and not before things have settled.
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled, !model.parentalUnlocked, let live = model.liveShown.value else { return }
                await speaks(live.channels)
                guard !Task.isCancelled else { return }
                if model.settings.inPhoneSearch { await PhoneSearch.keep(things) } else { PhoneSearch.forget() }
            }
            .onContinueUserActivity(CSSearchableItemActionType) { a in
                if let id = a.userInfo?[CSSearchableItemActivityIdentifier] as? String { Wish.make("item\n" + id) }
            }
            .sheet(item: $model.visiting) { v in
                NavigationStack {
                    Group { switch v { case .film(let m): FilmScreen(movie: m); case .series(let s): SeriesPage(series: s) } }.screenBackground()
                }
                .environmentObject(model).preferredColorScheme(.dark)
            }
            .onChange(of: model.player?.id) { if $0 != nil, model.visiting != nil { model.visiting = nil } }
    }

    private var stamp: String {
        let last = model.liveShown.value?.channels.last?.ref.id ?? "", n = model.liveShown.value?.channels.count ?? 0
        return "\(model.settings.activePlaylistId)|\(n)|\(last)|\(model.favourites.count)|\(model.favourites.first?.ref.key ?? "")|\(model.lastWatchedChannel?.ref.key ?? "")|\(downloads.records.filter(\.isDone).count)|\(model.parentalUnlocked)|\(model.settings.inPhoneSearch)"
    }

    private func speaks(_ channels: [Channel]) async {
        var mine: [String: Int] = [:]
        for (i, e) in model.visibleHistory.filter({ $0.ref.kind == .live }).sorted(by: { $0.updatedAt > $1.updatedAt }).prefix(20).enumerated() { mine[e.ref.key] = 500 - i }
        for (i, c) in model.favouriteChannels.prefix(300).enumerated() { mine[c.ref.key] = 1000 - i }
        let mineNow = mine, tidy = model.settings.tidyNames
        await Task.detached(priority: .utility) {
            let before = Spoken.mine(Speech.shared.names())
            let all = channels.lazy.filter { !Names.isHeading($0.name) }.map { Spoken.Entry(key: $0.ref.key, name: tidy ? Names.channel($0.name).title : $0.name, group: tidy ? Names.category($0.group).title : $0.group, mine: mineNow[$0.ref.key] ?? 0) }
            Speech.shared.keep(Array(all))
            // What can be said with them is prepared by Siri.
            if Spoken.mine(Speech.shared.names()) != before { RiggyShortcuts.updateAppShortcutParameters() }
        }.value
    }

    /// What there is to find: the favourites, and what's downloaded.
    private var things: [PhoneSearch.Item] {
        var out = model.favouriteChannels.prefix(200).map { PhoneSearch.Item(id: "live\n" + Spoken.id(.init(key: $0.ref.key, name: model.shownName($0), group: "")), title: model.shownName($0), words: "Channel, one of your favourites", image: $0.logo, wide: true) }
        for f in model.visibleFavourites where f.ref.kind == .movie || f.ref.kind == .series {
            out.append(.init(id: "\(f.ref.kind.rawValue)\n\(f.ref.key)", title: model.shownFilm(f.title), words: f.ref.kind == .movie ? "Movie, one of your favourites" : "Series, one of your favourites", image: f.image))
        }
        for r in downloads.records where r.isDone && !model.isRestricted(r.ref, parentId: r.parentId) {
            out.removeAll { $0.id.hasSuffix("\n" + r.ref.key) }
            out.append(.init(id: "saved\n\(r.ref.key)", title: r.ref.kind == .movie ? model.shownFilm(r.title) : r.title, words: r.ref.kind == .movie ? "Movie, downloaded" : "\(r.subtitle), downloaded", image: r.poster ?? r.image))
        }
        return Array(out.prefix(400))
    }
}

/// A film's or a series' page that was asked for from outside: it opens over whatever is there.
enum Visit: Identifiable {
    case film(Movie), series(Series)
    var id: String { switch self { case .film(let m): return m.ref.key; case .series(let s): return s.id } }
}
