import Foundation

/// What comes after the episode of a series that was watched to its end.
struct NextUp: Codable, Equatable {
    /// The one that was watched.
    var after: String
    /// Nothing while the series has no more.
    var next: WatchEntry? = nil
    /// It came out after all the others had been watched.
    var isNew = false
    /// When the provider was asked last (ms), and when it had changed the series last by then (seconds, 0 when it doesn't say).
    var asked = 0
    var changed = 0
    /// Its episodes are kept on the phone.
    var kept: Bool? = nil
}

/// A line under "Continue watching".
struct GoingOn: Identifiable, Equatable {
    enum Why { case begun, next, new }
    var entry: WatchEntry
    var why: Why
    var id: String { entry.id }
}

/// What somebody is in the middle of, and which episode is to be watched next.
enum Following {
    /// Past this it was watched to its end: the rest is names.
    static let end = 0.95

    /// As much of the history as is kept, the newest first. Going through a hundred channels doesn't push a film out.
    static func trimmed(_ all: [WatchEntry], live: Int = 60, others: Int = 500) -> [WatchEntry] {
        var channels = 0, rest = 0
        return all.filter {
            if $0.ref.kind == .live { channels += 1; return channels <= live }
            rest += 1; return rest <= others
        }
    }

    /// Films and recordings that were begun and, for every series, the one episode to go on with. The last one watched is first.
    static func lines(_ history: [WatchEntry], _ nexts: [String: NextUp]) -> [GoingOn] {
        let real = Set(history.lazy.filter { $0.ref.kind == .episode && $0.progress > 0.01 }.map(\.parentId))
        var seen = Set<String>(), out: [GoingOn] = []
        for e in history.sorted(by: { $0.updatedAt > $1.updatedAt }) where e.ref.kind != .live {
            let series = e.ref.kind == .episode ? e.parentId : ""
            if !series.isEmpty, !seen.insert(series).inserted { continue }
            if e.aside == true { continue }
            if e.progress >= end {
                guard !series.isEmpty, let n = nexts[series], n.after == e.id, var x = n.next else { continue }
                x.updatedAt = n.isNew ? max(e.updatedAt, n.asked) : e.updatedAt
                out.append(GoingOn(entry: x, why: n.isNew ? .new : .next))
            } else if e.progress > 0.01 { out.append(GoingOn(entry: e, why: .begun)) }
            // Hardly begun, after others of the same series.
            else if !series.isEmpty, real.contains(series) { out.append(GoingOn(entry: e, why: .next)) }
        }
        return out.sorted { $0.entry.updatedAt > $1.entry.updatedAt }
    }

    /// The series whose next episode isn't known yet or that may have got a new one by now, as the episodes that were watched last in them.
    /// `changed`: when the provider changed a series last, 0 when it doesn't say, nothing for one that it no longer has.
    static func toAsk(_ history: [WatchEntry], _ nexts: [String: NextUp], now: Int, most: Int = 12, changed: (String) -> Int?) -> [WatchEntry] {
        var out: [WatchEntry] = []
        for e in last(history) where out.count < most && e.progress >= end && e.aside != true {
            guard let c = changed(e.parentId) else { continue }
            if let n = nexts[e.parentId], n.after == e.id, n.next != nil || !(c > n.changed || c == 0 && now - n.asked > 86_400_000) { continue }
            out.append(e)
        }
        return out
    }

    /// The last episode of each series that was watched, the newest first.
    static func last(_ history: [WatchEntry]) -> [WatchEntry] {
        var seen = Set<String>()
        return history.filter { $0.ref.kind == .episode && !$0.parentId.isEmpty }.sorted { $0.updatedAt > $1.updatedAt }.filter { seen.insert($0.parentId).inserted }
    }

    /// What the provider's list of episodes (`all`, in their order) says about it.
    static func answer(_ e: WatchEntry, _ all: [WatchEntry], was: NextUp?, changed: Int, now: Int) -> NextUp {
        let x = place(e, in: all).flatMap { all.indices.contains($0 + 1) ? all[$0 + 1] : nil }
        // It had been asked for before, and wasn't there then.
        let same = was?.after == e.id
        return NextUp(after: e.id, next: x, isNew: x != nil && same && was?.next == nil, asked: now, changed: changed, kept: same ? was?.kept : nil)
    }

    /// Those of the next `n` that aren't on the phone yet, nor asked for.
    static func wanted(after e: WatchEntry, _ n: Int, in all: [WatchEntry], have: Set<String>) -> [WatchEntry] {
        guard n > 0, let i = place(e, in: all) else { return [] }
        return all[(i + 1)...].prefix(n).filter { !have.contains($0.id) }
    }

    /// Where it is among them. A provider that puts a series in anew gives its episodes other numbers, but it's still season 2, episode 5.
    private static func place(_ e: WatchEntry, in all: [WatchEntry]) -> Int? {
        if let i = all.firstIndex(where: { $0.id == e.id }) { return i }
        guard let p = Kept.place(e.subtitle) else { return nil }
        return all.firstIndex { Kept.place($0.subtitle).map { $0.season == p.season && $0.number == p.number } ?? false }
    }
}
