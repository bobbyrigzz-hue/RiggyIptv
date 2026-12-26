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
    /// Shows the real opening too (it is skipped for the other pictures).
    static var opening: Bool { screen?.hasPrefix("opening") == true }
    static var active: Bool { screen != nil || value("-selfTest") != nil || value("-perfTest") != nil }
}

extension AppModel {
    /// Adds the demo playlist, waits for it to load and fills in watch history and favourites.
    func runDemo() async {
        guard let url = DemoMode.value("-demoServer") else { return }
        if playlists.isEmpty {
            _ = await saveXtream(editing: nil, name: "My TV", server: url, username: "demo", password: "demo", epgUrl: "")
        }
        for _ in 0..<80 where live.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        ensureMovies()
        ensureSeries()
        ensureEpg()
        for _ in 0..<80 where movies.value == nil || series.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        let base = url
        let channels = live.value?.channels ?? []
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
                                             released: "2025", backdrop: "", trailer: "")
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
        favourites = channels.dropFirst(1).prefix(3).map { Favourite(ref: $0.ref, title: $0.name, image: $0.logo, group: $0.group, addedAt: now) }
            + films.suffix(2).map { Favourite(ref: $0.ref, title: $0.name, image: $0.poster, group: $0.group, addedAt: now) }
    }

    private func ageMs(_ i: Int) -> Int { 7_200_000 + i * 600_000 }
}

/// Shows the requested screen for a screenshot.
struct DemoScreenRunner: ViewModifier {
    @EnvironmentObject var model: AppModel
    @State private var movie: Movie?
    @State private var show: Series?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let movie {
                    NavigationStack { MovieDetailView(movie: movie).screenBackground() }.zIndex(5)
                } else if let show {
                    NavigationStack { SeriesDetailView(series: show).screenBackground() }.zIndex(5)
                }
            }
            .task {
                #if os(iOS)
                if SelfTest.server != nil { await SelfTest.run(model); return }
                if PerfTest.server != nil { await PerfTest.run(model); return }
                #endif
                guard var screen = DemoMode.screen else { return }
                #if os(iOS)
                // "-wide" at the end of a name: the same screen with the phone held sideways.
                if screen.hasSuffix("-wide") {
                    screen.removeLast(5)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                    }
                }
                #endif
                let marker = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("demo-ready")
                try? FileManager.default.removeItem(at: marker)
                await model.runDemo()
                if DemoMode.value("-demoLayout") == "classic" { model.settings.layout = .classic }
                try? await Task.sleep(nanoseconds: 500_000_000)
                switch screen {
                case "opening": break
                case "live", "categories", "keypad": model.section = .live
                case "dock":
                    model.section = .live
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if let lib = model.live.value, let c = lib.channels.first { model.playChannel(c, context: lib.channels); model.playerMini = true }
                case "guide": model.section = .guide
                case "movies": model.section = .movies
                case "series": model.section = .series
                case "catchup": model.section = .catchup
                case "search": model.section = .search
                case "schedule", "recordings":
                    model.section = .live
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if let c = model.live.value?.channels.first { model.channelPage = .init(channel: c, catchup: screen == "recordings") }
                case "settings": model.section = .settings
                case "playlists": model.section = .playlists
                case "mini":
                    if let lib = model.live.value, let c = lib.channels.first {
                        model.playChannel(c, context: lib.channels)
                        model.section = .movies
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        model.playerMini = true
                    }
                case "movie": movie = model.movies.value?.movies.first
                case "show":
                    if let s = model.series.value?.series.first { model.ensureSeasons(s); show = s }
                case "player":
                    #if os(iOS)
                    // On iPhone the player is shown sideways, as people watch it.
                    if UIDevice.current.userInterfaceIdiom == .phone,
                       let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                    }
                    #endif
                    if let lib = model.live.value, let c = lib.channels.first {
                        model.playChannel(c, context: lib.channels)
                    }
                default: model.section = .home
                }
                if screen == "opening" { try? Data(screen.utf8).write(to: marker); return }
                // Give pictures and video time to appear, then tell the screenshot script it can shoot.
                try? await Task.sleep(nanoseconds: screen == "player" || screen == "dock" ? 14_000_000_000 : 6_000_000_000)
                try? Data(screen.utf8).write(to: marker)
            }
    }
}
#endif
