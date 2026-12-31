#if DEBUG
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Screenshot mode for the App Store pictures. Only in Debug builds (never in the App Store app).
/// Launch arguments: -demoServer URL  -demoScreen home|live|guide|movies|series|movie|show|player
enum DemoMode {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static func value(_ key: String) -> String? {
        guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static var screen: String? { value("-demoScreen") }
    /// Several screens one after another; the script asks for the next one (see run_ios.py).
    static var list: [String]? { value("-demoScreens")?.split(separator: ",").map(String.init) ?? screen.map { [$0] } }
    /// The one being shown.
    static var current = ""
    /// Shows the real opening too (it is skipped for the other pictures).
    static var opening: Bool { screen?.hasPrefix("opening") == true }
    static var active: Bool { list != nil || value("-selfTest") != nil || value("-perfTest") != nil }
}

extension Notification.Name { static let demoTap = Notification.Name("demoTap") }

extension AppModel {
    /// Adds the demo playlist, waits for it to load and fills in watch history and favourites.
    func runDemo() async {
        guard let url = DemoMode.value("-demoServer") else { return }
        if playlists.isEmpty {
            _ = await saveXtream(editing: nil, name: "My TV", server: url, username: "demo", password: "demo", epgUrl: "")
        }
        // A very large playlist takes a while on the machine that makes the pictures.
        for _ in 0..<400 where live.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        ensureMovies()
        ensureSeries()
        ensureEpg()
        for _ in 0..<400 where movies.value == nil || series.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        let base = url
        let channels = (live.value?.channels.prefix(200) ?? []).filter { !Names.isHeading($0.name) }
        let films = movies.value?.movies ?? []
        let shows = series.value?.series ?? []

        if var m = films.first {
            m.plot = "When a deep-space relay station picks up a message that shouldn't exist, its last engineer has one night to decide whether to answer — and who might be listening."
            m.rating = "8.4"
            m.extras = MediaExtras(genre: "Sci-Fi, Thriller", cast: "Ava Morgan, Daniel Reyes, Priya Shah, Tom Ellery",
                                   director: "Lena Hart", runtime: "2h 4m", country: "United Kingdom", ageRating: "12A",
                                   released: "2025-03-14", backdrop: "\(base)/art/backdrop-1.png", trailer: "")
            movieInfo[m.id] = m
        }
        if let s = shows.first {
            seriesExtras[s.id] = MediaExtras(genre: "Mystery, Drama", cast: "Maya Brooks, Leo Grant, Sam Okafor",
                                             director: "Jon Avery", runtime: "50 min", country: "Ireland", ageRating: "15",
                                             released: "2025", backdrop: "\(base)/art/backdrop-9.png", trailer: "")
        }

        let now = nowMs()
        var h: [WatchEntry] = []
        if films.count > 2 {
            h.append(WatchEntry(ref: films[1].ref, title: films[1].name, subtitle: films[1].year, image: films[1].poster,
                                positionMs: 3_100_000, durationMs: 6_600_000, updatedAt: now - 60_000))
            h.append(WatchEntry(ref: films[2].ref, title: films[2].name, subtitle: films[2].year, image: films[2].poster,
                                positionMs: 1_200_000, durationMs: 6_000_000, updatedAt: now - 3_600_000))
        }
        for (i, c) in channels.prefix(5).enumerated() {
            h.append(WatchEntry(ref: c.ref, title: c.name, subtitle: c.group, image: c.logo, updatedAt: now - ageMs(i)))
        }
        history = h
        await followsTwo(shows, now)
        favourites = channels.dropFirst(1).prefix(3).map { Favourite(ref: $0.ref, title: $0.name, image: $0.logo, group: $0.group, addedAt: now) }
            + films.suffix(2).map { Favourite(ref: $0.ref, title: $0.name, image: $0.poster, group: $0.group, addedAt: now) }
    }

    private func ageMs(_ i: Int) -> Int { 7_200_000 + i * 600_000 }

    /// One series to go on with, and one that has a new episode.
    private func followsTwo(_ shows: [Series], _ now: Int) async {
        for (i, s) in shows.prefix(2).enumerated() {
            ensureSeasons(s)
            for _ in 0..<80 where seasons[s.id]?.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
            let all = (seasons[s.id]?.value ?? []).flatMap(\.episodes).map { episodeItem(s, $0).entry }
            guard all.count > 4 else { continue }
            var e = all[i == 0 ? 2 : all.count - 2]
            e.positionMs = 2_970_000; e.durationMs = 3_000_000; e.updatedAt = now - 600_000 * (i + 1)
            history.append(e)
            nexts[s.id] = Following.answer(e, all, was: i == 0 ? nil : NextUp(after: e.id), changed: s.added, now: e.updatedAt)
        }
    }
}

/// Shows the requested screen for a screenshot.
struct DemoScreenRunner: ViewModifier {
    @EnvironmentObject var model: AppModel
    @State private var movie: Movie?
    @State private var show: Series?
    @State private var form = false
    @State private var cats = false
    @State private var borrowed = false
    @State private var probes = ""

    #if os(iOS)
    /// Moves the longest page on the screen down by most of a screen, for a second picture of it.
    @MainActor private static func scrollDown(_ by: CGFloat = 0.9) {
        func all(_ v: UIView) -> [UIScrollView] { v.subviews.flatMap(all) + ((v as? UIScrollView).map { [$0] } ?? []) }
        guard let w = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first,
              let s = all(w).filter({ $0.bounds.width > 200 && $0.contentSize.height > $0.bounds.height + 40 }).max(by: { $0.contentSize.height < $1.contentSize.height }) else { return }
        s.setContentOffset(CGPoint(x: s.contentOffset.x, y: min(s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom, s.contentOffset.y + s.bounds.height * by)), animated: false)
    }
    #endif

    private static func rest(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    #if os(iOS)
    @MainActor private static func turn(sideways: Bool) {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.requestGeometryUpdate(.iOS(interfaceOrientations: sideways ? .landscapeRight : .portrait))
    }
    #endif

    #if os(iOS)
    @MainActor private func tvWindow(front: Bool) { Television.shared.pretend(true, front: front) }
    #endif

    @MainActor private func watch(_ c: Channel?) { if let c, let lib = model.live.value { model.playChannel(c, context: lib.channels) } }

    /// Goes to a screen the way a person would.
    @MainActor private func present(_ screen: String) async {
        let first = model.live.value?.channels.first { !Names.isHeading($0.name) }
        // What's playing in the pictures is a stretch of coast, so it's the nature channel that's on.
        let scenic = model.live.value?.channels.prefix(50).first { $0.name == "Wild Earth" } ?? first
        switch screen {
        case "opening": break
        case "live", "categories", "keypad": model.section = .live
        // A category somewhere down the list, as people use it.
        case "group": model.section = .live; if let g = model.live.value?.groups, g.count > 20 { model.lastGroup[.live] = g[9] }
        case "dock": model.section = .live; await Self.rest(1.5); watch(scenic); model.playerMini = true
        // The simple list: a category that's open, with and without something on, the buttons over the picture, posters, what's found, and room for the keyboard.
        case "inside", "insidedock", "stage":
            model.section = .live; await Self.rest(1)
            if let c = scenic {
                let all = screen == "inside"
                if !all { watch(c); model.playerMini = true }
                model.lastGroup[.live] = all ? AppModel.all : c.group; model.within = .live
                if screen == "stage" { await Self.rest(12); NotificationCenter.default.post(name: .demoTap, object: "stage") }
            }
        case "films": model.section = .movies; await Self.rest(1); model.within = .movies
        case "filmpage", "filmbelow":
            model.section = .movies; await Self.rest(1); model.within = .movies; await Self.rest(1.5)
            if screen == "filmbelow" { watch(scenic); model.playerMini = true; await Self.rest(8) }
            NotificationCenter.default.post(name: .demoTap, object: "film"); await Self.rest(2)
        case "lookchannels": model.section = .live; await Self.rest(1.5); model.looking = "s"
        case "typing":
            model.section = .live; await Self.rest(1); watch(scenic); model.playerMini = true; model.looking = "sport"; await Self.rest(9)
            #if os(iOS)
            NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
            #endif
        case "guide": model.section = .guide
        case "card": model.section = .guide; await Self.rest(3); NotificationCenter.default.post(name: .demoTap, object: nil)
        case "movies": model.section = .movies
        case "series": model.section = .series
        case "look": model.section = .movies; await Self.rest(1.5); model.looking = "mid"
        case "looknone": model.section = .series; await Self.rest(1.5); model.looking = "zzz"
        case "vip": model.section = .live; if let g = model.live.value?.groups.first(where: { $0.hasPrefix("VIP") }) { model.lastGroup[.live] = g }
        case "catchup": model.section = .catchup
        case "search": model.section = .search
        case "searching": model.section = .search; await Self.rest(1.5); NotificationCenter.default.post(name: .demoTyping, object: "ne")
        case "found": model.section = .search; await Self.rest(1.5); NotificationCenter.default.post(name: .demoTyping, object: "si")
        case "favourites": model.section = .favourites
        case "sorting": model.section = .favourites; await Self.rest(1.5); model.sorting = true
        case "recent": model.section = .recent
        case "downloads", "downloadsopen", "homeoffline":
            #if os(iOS)
            if let m = model.movies.value?.movies, let s = model.series.value?.series.first {
                model.ensureSeasons(s)
                for _ in 0..<80 where model.seasons[s.id]?.value == nil { await Self.rest(0.25) }
                let all = (model.seasons[s.id]?.value ?? []).flatMap(\.episodes).prefix(6).map { model.episodeItem(s, $0) }
                DownloadManager.shared.pretend(m, all)
                // The first was watched, and half of the second.
                for (e, far) in zip(all, [99, 45]) where !model.history.contains(where: { $0.ref.key == e.ref.key }) { model.history.append(WatchEntry(ref: e.ref, title: e.title, subtitle: e.subtitle, image: e.image, positionMs: far * 30_000, durationMs: 3_000_000, updatedAt: nowMs() + 1000, parentId: e.parentId)) }
            }
            if screen == "homeoffline" { DownloadManager.shared.pretend(offline: true); model.section = .home; break }
            DownloadManager.shared.pretend(offline: false)
            #endif
            model.section = .downloads
            if screen == "downloadsopen" { await Self.rest(2); NotificationCenter.default.post(name: .demoTap, object: nil) }
        case "schedule", "recordings":
            model.section = .live
            await Self.rest(1)
            if let first { model.channelPage = .init(channel: first, catchup: screen == "recordings") }
        case "settings", "settings2", "settings3", "settings4", "settings5": model.section = .settings
        // The series are what was watched last.
        case "next", "next2": for i in model.history.indices where model.history[i].ref.kind == .movie { model.history[i].updatedAt -= 86_400_000 }; model.section = .home
        case "playlists", "playlists2": model.section = .playlists
        // The sheet of the picture before has to be gone first.
        case "scanning": model.section = .playlists; await Self.rest(2); model.sending = AppModel.Sending()
        case "addplaylist": model.section = .playlists; form = true
        #if os(iOS)
        case "offers": model.pretendOther(Playlist(id: "pad", name: "Cabin TV", type: .xtream, source: "http://cabin.example:8080", username: "u", password: "p"), favourites: (1...12).map { Favourite(ref: MediaRef(playlistId: "pad", kind: .live, id: "\($0)"), title: "") }); model.section = .playlists; model.meetOthers()
        #endif
        // How it looks to someone who has just installed it.
        case "welcome": model.playlists = []; model.section = .playlists
        case "vpn": model.section = .vpn
        case "cats", "catspin": if screen == "catspin" { model.setPin("2468"); model.parentalUnlocked = true } else if model.hasPin { model.removePin() }; cats = true
        case "licences": borrowed = true
        case "keysfree", "keysheld": probes = screen
        case "lands": model.section = .live; await Self.rest(1); model.choosingLands = true
        case "mylands": model.setLands(["GB", "MT", Lands.rest]); model.section = .live
        case "mini": watch(scenic); model.section = .movies; await Self.rest(1); model.playerMini = true
        case "movie": movie = model.movies.value?.movies.first
        case "movie2": movie = model.movies.value?.movies.dropFirst(1).first
        case "moviechoice": movie = model.movies.value?.movies.first; await Self.rest(3); NotificationCenter.default.post(name: .demoTap, object: "choose")
        case "show":
            guard let s = model.series.value?.series.first else { break }
            model.ensureSeasons(s); show = s
            for _ in 0..<80 where model.seasons[s.id]?.value == nil { await Self.rest(0.25) }
            await Self.rest(2)
        case "player", "channels", "playerup": watch(scenic)
        case "slow":
            let big = model.live.value?.channels.first { $0.name.hasPrefix("Wild Earth ") }
            watch(big ?? scenic); await Self.rest(3)
            #if os(iOS)
            for _ in 0..<160 where SelfTest.player?.versions.isEmpty != false { await Self.rest(0.25) }
            #endif
            await Self.rest(4); NotificationCenter.default.post(name: .demoTap, object: "slow")
        case "lips": watch(scenic); await Self.rest(9); NotificationCenter.default.post(name: .demoTap, object: "lips")
        case "details": watch(scenic); model.setEvenSound(true); await Self.rest(9); NotificationCenter.default.post(name: .demoTap, object: "details")
        case "sending": model.section = .playlists; model.sending = AppModel.Sending(tv: Pairing.television(model.pairingLink))
        // A channel the provider doesn't have (any more).
        case "error", "stageerror":
            if screen == "stageerror" { model.section = .live; await Self.rest(1) }
            if var c = first { c.ref.id = "99"; c.name = "Skyline Weather"; watch(c); model.playerMini = screen == "stageerror" }
        case "filmplayer": if let m = model.movies.value?.movies.first { model.playMovie(m) }
        #if os(iOS)
        // With a television: the phone as the remote, and what's on the television itself (tv…).
        case "remote", "remotedock", "remotemini", "remotestage", "tvlive": tvWindow(front: screen == "tvlive")
            if screen == "remotedock" || screen == "remotestage" { model.section = .live; await Self.rest(1.5) }
            watch(scenic)
            if screen == "remotemini" { model.section = .movies }
            if screen != "remote", screen != "tvlive" { await Self.rest(1); model.playerMini = true }
        case "remotefilm", "tvfilm": tvWindow(front: screen == "tvfilm"); if let m = model.movies.value?.movies.first { model.playMovie(m) }
            await Self.rest(12); if screen == "tvfilm" { SelfTest.player?.togglePause() }
        // (With a real one.)
        case "tvpaused": if let m = model.movies.value?.movies.first { model.playMovie(m) }; await Self.rest(12); SelfTest.player?.togglePause()
        case "news": await Self.rest(1); NotificationCenter.default.post(name: .demoTap, object: "news")
        case "checkup", "checkupslow", "checkupfine": model.checking = true; await Self.rest(2); NotificationCenter.default.post(name: .demoTap, object: screen)
        case "tvhelp": watch(scenic); await Self.rest(3); model.tvHelp = true
        #endif
        default: model.section = .home
        }
        #if os(iOS)
        if screen.hasSuffix("2") && screen != "movie2" { await Self.rest(2.5); Self.scrollDown() }
        if screen == "settings3" { await Self.rest(2.5); Self.scrollDown(0.62) }
        // What's on tonight, further down on the home; and more about the first of it.
        if screen.hasPrefix("tonight") { await Self.rest(2.5); Self.scrollDown(); await Self.rest(1); Self.scrollDown(0.4) }
        if screen == "tonightcard" { await Self.rest(1.5); NotificationCenter.default.post(name: .demoTap, object: "tonight") }
        if screen == "settings4" { await Self.rest(2.5); Self.scrollDown(); await Self.rest(1); Self.scrollDown(0.8) }
        if screen == "settings5" { await Self.rest(2.5); for _ in 0..<9 { Self.scrollDown(); await Self.rest(0.3) } }
        if screen == "channels" { await Self.rest(8); NotificationCenter.default.post(name: .demoTap, object: nil) }
        #endif
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let movie {
                    NavigationStack { FilmScreen(movie: movie).screenBackground() }.zIndex(5)
                } else if let show {
                    NavigationStack { SeriesPage(series: show).screenBackground() }.zIndex(5)
                } else if cats {
                    #if os(iOS)
                    NavigationStack { CategoriesScreen().screenBackground() }.zIndex(5)
                    #endif
                } else if borrowed {
                    #if os(iOS)
                    NavigationStack { LicencesScreen().screenBackground() }.zIndex(5)
                    #endif
                } else if !probes.isEmpty {
                    #if os(iOS) && DEBUG
                    KeysProbe(held: probes == "keysheld").id(probes).zIndex(5)
                    #endif
                } else if form {
                    NavigationStack { PlaylistForm(editing: nil).screenBackground() }.zIndex(5)
                }
            }
            .task {
                #if os(iOS)
                if SelfTest.server != nil { await SelfTest.run(model); return }
                if PerfTest.server != nil { await PerfTest.run(model); return }
                #endif
                guard let names = DemoMode.list else { return }
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let marker = docs.appendingPathComponent("demo-ready"), next = docs.appendingPathComponent("demo-next")
                try? FileManager.default.removeItem(at: marker); try? FileManager.default.removeItem(at: next)
                var loaded = false
                #if os(iOS)
                Rests.after = 900
                #endif
                for name in names {
                    var screen = name
                    // "-wide" at the end of a name: the same screen with the phone held sideways.
                    let wide = screen.hasSuffix("-wide")
                    if wide { screen.removeLast(5) }
                    DemoMode.current = screen
                    if names.count > 1 {
                        // Away from the last one.
                        if model.player != nil { model.closePlayer() }
                        NotificationCenter.default.post(name: .demoTap, object: "nonews"); model.tvHelp = false
                        model.choosingLands = false; model.checking = false; if model.lands != nil { model.setLands(nil) }
                        NotificationCenter.default.post(name: .demoTap, object: "chosen"); await Self.rest(0.4)
                        model.sending = nil; model.sorting = false; model.channelPage = nil; movie = nil; show = nil; form = false; cats = false; borrowed = false; probes = ""; model.toast = nil; model.section = .home
                        #if os(iOS)
                        Television.shared.pretend(false); model.pretendOther(nil); model.offers = []
                        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil)
                        #endif
                    }
                    #if os(iOS)
                    // On iPhone the player is shown sideways, as people watch it.
                    if wide || names.count > 1 || screen == "player" {
                        if !loaded { await Self.rest(0.3) }
                        Self.turn(sideways: wide || (screen == "player" && UIDevice.current.userInterfaceIdiom == .phone))
                        await Self.rest(names.count > 1 ? 1.2 : 0)
                    }
                    #endif
                    if screen != "welcome", !loaded {
                        await model.runDemo()
                        if let l = DemoMode.value("-demoLayout").flatMap(AppLayout.init) { model.settings.layout = l }
                        await Self.rest(0.5)
                    }
                    await present(screen)
                    if screen == "opening" { try? Data(name.utf8).write(to: marker); return }
                    // Give pictures and video time to appear, then tell the screenshot script it can shoot.
                    await Self.rest(["player", "playerup", "dock", "insidedock", "filmplayer", "mini", "remote", "remotedock", "remotemini", "remotestage"].contains(screen) ? 12 : loaded ? 3.5 : 6)
                    if screen == "error" || screen == "stageerror" { await Self.rest(26) }
                    loaded = true
                    #if os(iOS)
                    try? Data(Television.report().utf8).write(to: docs.appendingPathComponent("scenes.txt"))
                    #endif
                    try? Data(name.utf8).write(to: marker)
                    guard names.count > 1 else { return }
                    for _ in 0..<3000 where !FileManager.default.fileExists(atPath: next.path) { await Self.rest(0.1) }
                    try? FileManager.default.removeItem(at: marker); try? FileManager.default.removeItem(at: next)
                }
            }
    }
}
#endif
