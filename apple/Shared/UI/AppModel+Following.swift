import Foundation

extension PlayItem {
    var entry: WatchEntry { WatchEntry(ref: ref, title: title, subtitle: subtitle, image: image, parentId: parentId) }
}

// What comes next: the episode after the one that was watched, and new ones as they come out (see Following).
extension AppModel {
    /// What's under "Continue watching", the last one watched first.
    var goingOn: [GoingOn] { Following.lines(visibleHistory, nexts) }

    /// To go on with something that was watched: the next episode, when that one is over.
    func onwards(_ e: WatchEntry) -> GoingOn {
        guard e.ref.kind == .episode, e.progress >= Following.end, let n = nexts[e.parentId], n.after == e.id, var x = n.next else { return GoingOn(entry: e, why: .begun) }
        x.updatedAt = e.updatedAt
        return GoingOn(entry: x, why: n.isNew ? .new : .next)
    }

    /// Something was left or is over. If that was an episode, which one is the next?
    func follows(_ e: WatchEntry) {
        guard e.ref.kind == .episode, !e.parentId.isEmpty, e.progress >= Following.end, nexts[e.parentId]?.after != e.id else { return }
        Task { await ask(e, anew: false) }
    }

    /// A series that was watched as far as it went may have gone on since. Asked when the provider's list has come.
    func asksForMore() {
        asksAgain = true
        guard asking == nil else { return }
        asking = Task { [weak self] in
            defer { self?.asking = nil }
            while self?.asksAgain == true {
                // The first page comes first.
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                self.asksAgain = false
                guard let all = self.series.value?.series else { continue }
                let over = Set(Following.last(self.history).lazy.filter { $0.progress >= Following.end }.map(\.parentId))
                if over.isEmpty { continue }
                let changed = await Task.detached(priority: .utility) { all.reduce(into: [String: Int]()) { if over.contains($1.id) { $0[$1.id] = $1.added } } }.value
                for e in Following.toAsk(self.history, self.nexts, now: nowMs(), changed: { changed[$0] }) { await self.ask(e, anew: true, changed: changed[e.parentId]) }
            }
        }
    }

    private func ask(_ e: WatchEntry, anew: Bool, changed: Int? = nil) async {
        guard let all = await allEpisodes(around: PlayItem(ref: e.ref, title: e.title, subtitle: e.subtitle, image: e.image, parentId: e.parentId), anew: anew) else { return }
        let was = nexts[e.parentId], entries = all.map(\.entry)
        var n = Following.answer(e, entries, was: was, changed: changed ?? series.value?.series.first { $0.id == e.parentId }?.added ?? 0, now: nowMs())
        // Meanwhile the next one may have begun by itself.
        let at = Following.last(history).first { $0.parentId == e.parentId } ?? e
        #if os(iOS)
        // It was watched from the phone, or others of the same series are there.
        if DownloadManager.shared.records.contains(where: { $0.parentId == e.parentId }) { n.kept = true }
        if n.kept == true { keep(after: at, all) }
        #endif
        guard at.id == e.id else { return }
        nexts[e.parentId] = n
        repo.saveNexts(nexts)
    }

    #if os(iOS)
    /// An episode from the phone has begun: the next ones are to be there when it's over.
    func readies(_ item: PlayItem) {
        guard settings.keepsNext > 0, item.ref.kind == .episode, !item.parentId.isEmpty, DownloadManager.shared.record(item.ref)?.isDone == true else { return }
        Task {
            // Not for one that's only looked at.
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard player != nil, nowPlayingKey == item.ref.key, let all = await allEpisodes(around: item) else { return }
            keep(after: item.entry, all)
        }
    }

    /// Downloads that nobody has to ask for. They wait for Wi-Fi like all others, if that's wanted, and never fill the phone.
    private func keep(after e: WatchEntry, _ all: [PlayItem]) {
        let want = Set(Following.wanted(after: e, settings.keepsNext, in: all.map(\.entry), have: Set(DownloadManager.shared.records.map(\.id))).map(\.id))
        if want.isEmpty { return }
        let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard (v?.volumeAvailableCapacityForImportantUsage ?? .max) > 5_000_000_000 else { return }
        for i in all where want.contains(i.id) {
            guard let p = playlists.first(where: { $0.id == i.ref.playlistId }), let urls = try? repo.streamUrls(p, i.ref, format: settings.liveFormat) else { continue }
            try? DownloadManager.shared.start(i, urls: urls)
        }
    }
    #endif

    /// Takes it away from "Continue watching". Where it was left is still known.
    func setAside(_ g: GoingOn) {
        let series = g.entry.ref.kind == .episode ? g.entry.parentId : ""
        guard let id = series.isEmpty ? g.entry.id : Following.last(history).first(where: { $0.parentId == series })?.id,
              let i = history.firstIndex(where: { $0.id == id }) else { return }
        history[i].aside = true
        repo.saveHistory(history)
    }
}
