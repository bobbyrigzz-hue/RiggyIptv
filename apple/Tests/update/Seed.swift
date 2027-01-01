// Takes the place of DemoMode.swift in the version that's in the App Store (see old.sh here). It fills the app as its users did, with
// the app's own functions, and leaves it with one download done and one half done: that one goes on while the app is closed, or with
// "-ends held" it had made way for something that was watched, and another one waits for its turn. (Lines with "//2 " in front are for
// versions from 2.0 on, which can do that.)
#if DEBUG
import SwiftUI

enum DemoMode {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static func value(_ key: String) -> String? {
        guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static var active: Bool { value("-seed") != nil }
    static var opening: Bool { false }
    /// Asked for by the pages of 2.2.
    static var current: String { "" }
}

extension Notification.Name { static let demoTap = Notification.Name("demoTap") }

struct DemoScreenRunner: ViewModifier {
    @EnvironmentObject var model: AppModel
    func body(content: Content) -> some View {
        content.task { if let s = DemoMode.value("-seed") { await model.seed(s) } }
    }
}

extension AppModel {
    private func until(_ limit: Double, _ f: () -> Bool) async -> Bool {
        let t = Date()
        while Date().timeIntervalSince(t) < limit { if f() { return true }; try? await Task.sleep(nanoseconds: 100_000_000) }
        return false
    }

    func seed(_ server: String) async {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var lines: [String] = []
        func write(_ s: String) { lines.append(s); try? lines.joined(separator: "\n").write(to: docs.appendingPathComponent("seed.txt"), atomically: true, encoding: .utf8) }
        func note(_ ok: Bool, _ s: String) { write((ok ? "ok    " : "FAIL  ") + s) }
        func set(_ q: String) async { _ = try? await Http.text(server + "/_set?" + q) }
        func watched(_ i: PlayItem, _ at: Int, _ of: Int) { onStarted(i); if of > 0 { onProgress(i, positionMs: at, durationMs: of, final: true) } }
        let dl = DownloadManager.shared
        await set("limit=4&linger=0.3&rate=0&dated=1&down=0")
        write("      version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?")")

        // A list from a file, one from an address, and a provider, which stays in use.
        let list = FileManager.default.temporaryDirectory.appendingPathComponent("My own list.m3u")
        let text = "#EXTM3U\n#EXTINF:-1 tvg-id=\"ch1\" group-title=\"UK | News\",UK: News One HD\n\(server)/live/u/p/1.ts\n#EXTINF:-1 group-title=\"UK | Sport\",UK: Sport Two FHD\n\(server)/live/u/p/2.ts\n#EXTINF:-1 group-title=\"Films\",A Film of Mine (2021)\n\(server)/movie/u/p/101.mkv\n"
        try? Data(text.utf8).write(to: list)
        let e1 = importM3uFile(list, name: "From a file", epgUrl: "")
        _ = await until(20) { live.value != nil }
        if let c = live.value?.channels.first { toggleFavourite(c); watched(PlayItem(ref: c.ref, title: c.name, subtitle: c.group, image: c.logo), 0, 0) }
        note(e1 == nil && live.value?.channels.count == 2, "a list from a file \(e1 ?? "")")
        let e2 = await saveM3uUrl(editing: nil, name: "From an address", url: server + "/art/list.m3u", epgUrl: server + "/xmltv.php?username=u&password=p")
        _ = await until(20) { live.value != nil }
        if let c = live.value?.channels.last { toggleFavourite(c) }
        note(e2 == nil && (live.value?.channels.count ?? 0) > 1, "a list from an address \(e2 ?? "")")
        let e3 = await saveXtream(editing: nil, name: "My TV", server: server, username: "u", password: "p", epgUrl: "")
        _ = await until(30) { live.value != nil }
        ensureMovies(); ensureSeries()
        _ = await until(30) { movies.value != nil && series.value != nil }
        guard let channels = live.value?.channels, let films = movies.value?.movies, let shows = series.value?.series, channels.count > 8, films.count > 5, let show = shows.first else {
            note(false, "a provider \(e3 ?? "")"); write("done"); return
        }
        note(e3 == nil && playlists.count == 3, "a provider, and \(playlists.count) playlists by now")

        // What was watched, and what they like.
        for c in channels[1...3] { toggleFavourite(c) }
        toggleFavourite(films[0]); toggleFavourite(films[4]); toggleFavourite(show)
        watched(PlayItem(ref: channels[5].ref, title: channels[5].name, subtitle: channels[5].group, image: channels[5].logo), 0, 0)
        watched(PlayItem(ref: films[2].ref, title: films[2].name, subtitle: films[2].year, image: films[2].poster), 95_000, 600_000)
        ensureSeasons(show)
        _ = await until(20) { seasons[show.id]?.value != nil }
        if let s = seasons[show.id]?.value?.first, let e = s.episodes.first {
            watched(PlayItem(ref: e.ref, title: e.title, subtitle: "\(show.name)  ·  S\(s.number) E\(e.number)", image: show.poster, parentId: show.id), 61_000, 600_000)
        }
        if let c = channels.first(where: \.hasCatchup) {
            ensureCatchup(c)
            _ = await until(20) { catchupLists[c.id]?.value != nil }
            if let p = catchupLists[c.id]?.value?.last(where: { $0.hasArchive && $0.stop < nowMs() && $0.stop - $0.start > 1_500_000 }), let i = catchupItem(c, p) { watched(i, 125_000, p.stop - p.start) }
        }
        note(history.count == 5 && favourites.count == 8, "\(history.count) watched, \(favourites.count) favourites")

        // Settings, and a parent's.
        setLiveFormat(.ts); setUse24h(false); setAutoplayNext(false); setLockAdult(false)
        // Another player, chosen when ours couldn't do everything yet: that's undone by 2.2, and whoever chooses one in that means it.
        if (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").compare("2.2", options: .numeric) == .orderedAscending { setPlayerEngine(.standard) }
        _ = await until(20) { live.value != nil && movies.value != nil }
        setPin(Belongings.code)
        if let g = allGroups(.live).last { setHidden(.live, g, true) }
        if let g = allGroups(.movie).last { setLocked(.movie, g, true) }
        note(hasPin && settings.hiddenGroups.count == 1 && settings.lockedGroups.count == 1, "a PIN, \(settings.hiddenGroups) hidden, \(settings.lockedGroups) locked")

        // A film that's saved, and one that's half there when the app is closed.
        func item(_ m: Movie) -> PlayItem { PlayItem(ref: m.ref, title: m.name, subtitle: m.year, image: m.poster) }
        download(item(films[1]))
        let first = await until(150) { dl.record(films[1].ref)?.isDone == true }
        note(first, "a film was saved: \(dl.record(films[1].ref).map { "\($0.bytes) bytes \($0.failure)" } ?? "nothing")")
        await set("rate=6e5")
        download(item(films[3]))
        let half = await until(60) { (dl.progress[films[3].ref.key] ?? 0) > 0.12 }
        note(half, "of another there's \(Int((dl.progress[films[3].ref.key] ?? 0) * 100)) %")
        //2 if DemoMode.value("-ends") == "held" {
        //2     dl.hold(true, by: self); download(item(films[5]))
        //2     func parts() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: DownloadManager.folder.path)) ?? []).filter { $0.hasSuffix(".resume") || $0.hasSuffix(".part") } }
        //2     _ = await until(10) { !parts().isEmpty }
        //2     note(parts().count == 1 && dl.records.filter(\.isQueued).count == 2, "it made way, with \(parts().count) to go on from; \(dl.records.filter(\.isQueued).count) wait")
        //2 }
        repo.saveHistory(history)
        Belongings(self).write("kept-old.json")
        write("done")
    }
}
#endif
