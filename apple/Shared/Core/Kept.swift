import Foundation

/// A film or an episode that's kept on the phone, or is going to be.
struct DownloadRecord: Codable, Identifiable, Equatable {
    var ref: MediaRef
    var title: String
    var subtitle: String = ""
    var image: String = ""
    /// For episodes: the series they belong to, and its poster.
    var parentId: String = ""
    var poster: String? = nil
    /// File name inside the downloads folder. Empty until the download has finished.
    var fileName: String = ""
    var bytes: Int64 = 0
    var addedAt: Int = 0
    /// Set when the last attempt failed; cleared when it is retried.
    var failure: String = ""
    /// Waiting for its turn (one download at a time), or for the player to finish.
    var queued: Bool? = nil
    /// True when the connection dropped part-way and the download will carry on from where it stopped.
    var waitingForNetwork: Bool? = nil
    /// Of a recording only the first so many minutes came.
    var minutes: Int? = nil

    var id: String { ref.key }
    var isDone: Bool { !fileName.isEmpty }
    var isQueued: Bool { queued == true && !isDone }
}

/// A line on the page of downloads: a film, or a series with those of its episodes that are kept.
struct KeptLine: Identifiable, Equatable {
    var id: String
    /// The series' name. Empty for a film, and for an episode that's the only one of its series.
    var series = ""
    var records: [DownloadRecord]

    var poster: String { records.lazy.compactMap(\.poster).first ?? records.first?.image ?? "" }
    var bytes: Int64 { records.reduce(0) { $0 + ($1.isDone ? $1.bytes : 0) } }
}

/// What's kept on the phone, in the order in which it's shown and watched.
enum Kept {
    /// "Harbour Lights, S2 E5": whose episode it is, and which one. (Older versions of the app put a dot there.)
    static func place(_ r: DownloadRecord) -> (series: String, season: Int, number: Int)? { r.ref.kind == .episode ? place(r.subtitle) : nil }
    static func place(_ subtitle: String) -> (series: String, season: Int, number: Int)? {
        let s = subtitle.replacingOccurrences(of: "  ·  ", with: ", ")
        guard let i = s.range(of: ", S", options: .backwards) else { return nil }
        let n = s[i.upperBound...].components(separatedBy: " E")
        guard n.count == 2, let season = Int(n[0]), let number = Int(n[1]) else { return nil }
        return (String(s[..<i.lowerBound]), season, number)
    }

    /// `all` has the newest first, and so have the lines. The episodes of a series are together, where the newest of them is, and follow
    /// one another.
    static func lines(_ all: [DownloadRecord]) -> [KeptLine] {
        var out: [KeptLine] = [], at: [String: Int] = [:]
        for r in all {
            let whose = r.ref.kind == .episode ? r.parentId : ""
            if !whose.isEmpty {
                if let i = at[whose] { out[i].records.append(r); continue }
                at[whose] = out.count
            }
            out.append(KeptLine(id: r.id, records: [r]))
        }
        for i in out.indices where out[i].records.count > 1 {
            out[i].id = out[i].records[0].parentId
            out[i].records = inOrder(out[i].records)
            out[i].series = out[i].records.lazy.compactMap { place($0)?.series }.first ?? out[i].records[0].title
        }
        return out
    }

    /// The episodes of a series that are there. Without internet they follow one another.
    static func episodes(of series: String, in all: [DownloadRecord]) -> [DownloadRecord] {
        series.isEmpty ? [] : inOrder(all.filter { $0.isDone && $0.ref.kind == .episode && $0.parentId == series })
    }

    /// Season by season. Those that don't say which one they are come last, the oldest of them first.
    private static func inOrder(_ all: [DownloadRecord]) -> [DownloadRecord] {
        let known = all.enumerated().map { i, r -> (r: DownloadRecord, season: Int, number: Int, old: Int) in
            let p = place(r)
            return (r, p?.season ?? .max, p?.number ?? .max, -i)
        }
        return known.sorted { ($0.season, $0.number, $0.old) < ($1.season, $1.number, $1.old) }.map(\.r)
    }

    /// Those that were watched to the end since they were asked for, and not after `before`.
    static func watched(_ all: [DownloadRecord], _ history: [WatchEntry], before: Int = .max) -> [DownloadRecord] {
        let seen = Dictionary(history.lazy.filter { $0.progress > 0.95 && $0.updatedAt <= before }.map { ($0.ref.key, $0.updatedAt) }, uniquingKeysWith: max)
        return seen.isEmpty ? [] : all.filter { $0.isDone && (seen[$0.id] ?? 0) > $0.addedAt }
    }
}
