import Foundation

/// Only some of a playlist's countries (see Lands).
extension AppModel {
    /// Those that were chosen for this playlist; nil while all of them are shown.
    var lands: [String]? { settings.landsOf[settings.activePlaylistId] }

    /// nil: everything, as the provider sends it.
    func setLands(_ codes: [String]?) {
        let id = settings.activePlaylistId
        guard !id.isEmpty else { return }
        var s = settings
        s.landsOf[id] = codes
        if !s.landsAsked.contains(id) { s.landsAsked.append(id) }
        settings = s
        repo.saveSettings(settings)
        manyLands = nil
        // A category that was open may not be there any more.
        lastGroup = [:]
    }

    /// Nobody has to be asked about this playlist again.
    func keepsAllLands() {
        guard !settings.landsAsked.contains(settings.activePlaylistId) else { return }
        settings.landsAsked.append(settings.activePlaylistId)
        repo.saveSettings(settings)
        manyLands = nil
    }

    /// Whether to ask: a few thousand channels from many countries, and nobody has said anything about that yet.
    func countLands() {
        landsTask?.cancel()
        guard let lib = live.value, lib.channels.count >= 2_500, lands == nil, !settings.landsAsked.contains(settings.activePlaylistId) else { if manyLands != nil { manyLands = nil }; return }
        let n = lib.channels.count, groups = lib.groups
        landsTask = Task { [weak self] in
            let codes = await Task.detached(priority: .utility) { Set(groups.map(Lands.of)).subtracting([Lands.rest]).count }.value
            guard let self, !Task.isCancelled else { return }
            self.manyLands = codes >= 6 ? (n, codes) : nil
        }
    }

    /// All there are, with how much is from each: counted away from the screen.
    func landsThere() async -> [Lands.Land] {
        let l = live.value, m = movies.value, s = series.value
        return await Task.detached(priority: .userInitiated) {
            func count<S: Sequence>(_ things: S, _ groups: [String]) -> [(String, Int)] where S.Element: Shelved {
                var n: [String: Int] = [:]
                for x in things { n[x.group, default: 0] += 1 }
                return groups.map { ($0, n[$0] ?? 0) }
            }
            return Lands.all(live: count((l?.channels ?? []).lazy.filter { !Names.isHeading($0.name) }, l?.groups ?? []), films: count(m?.movies ?? [], m?.groups ?? []), series: count(s?.series ?? [], s?.groups ?? []))
        }.value
    }

    /// Where the channels are from that were watched or are favourites.
    var landsWatched: [String] {
        let id = settings.activePlaylistId
        var out: [String] = []
        for g in favourites.filter({ $0.ref.kind == .live && $0.ref.playlistId == id }).map(\.group) + recentChannels.map(\.group) {
            let c = Lands.of(g)
            if !out.contains(c) { out.append(c) }
        }
        return out
    }
}
