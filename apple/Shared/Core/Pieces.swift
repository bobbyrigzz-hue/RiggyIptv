import Foundation

/// A large file that comes in several pieces at a time: what of it is there, and what each connection is to fetch next.
struct Pieces: Codable, Equatable {
    /// From the first byte up to the one before `to`.
    struct Span: Codable, Equatable {
        var from: Int64, to: Int64
        var count: Int64 { max(0, to - from) }
    }

    /// How large the whole of it is, as soon as that's known.
    var size: Int64 = 0
    /// What's there: in order, and never two that touch.
    private(set) var done: [Span] = []

    var bytes: Int64 { done.reduce(0) { $0 + $1.count } }
    var isWhole: Bool { size > 0 && bytes >= size }

    mutating func add(_ s: Span) {
        guard s.count > 0 else { return }
        var s = s, out: [Span] = []
        for d in done { if d.to < s.from || d.from > s.to { out.append(d) } else { s.from = min(s.from, d.from); s.to = max(s.to, d.to) } }
        out.append(s)
        done = out.sorted { $0.from < $1.from }
    }

    /// What's missing.
    var gaps: [Span] {
        var out: [Span] = [], at: Int64 = 0
        for d in done { if d.from > at { out.append(Span(from: at, to: d.from)) }; at = max(at, d.to) }
        if size > at { out.append(Span(from: at, to: size)) }
        return out
    }

    /// What one more connection is to fetch while others are at `busy`. When there's nothing left that nobody is at, it takes the second
    /// half off the longest of them (`from`: which one), unless that would be less than `least`: asking for it takes time as well.
    func next(busy: [Span], least: Int64) -> (span: Span, from: Int?)? {
        var all = self
        for b in busy { all.add(b) }
        if let g = all.gaps.first { return (g, nil) }
        guard let i = busy.indices.max(by: { busy[$0].count < busy[$1].count }), busy[i].count >= 2 * least else { return nil }
        return (Span(from: busy[i].from + busy[i].count / 2, to: busy[i].to), i)
    }

    /// How large the file is and where this part begins, as a server puts it: "bytes 100-199/1000".
    static func read(_ range: String?) -> (from: Int64, size: Int64)? {
        guard let s = range?.lowercased().replacingOccurrences(of: "bytes", with: "").replacingOccurrences(of: "=", with: ""), let slash = s.lastIndex(of: "/"), let dash = s.firstIndex(of: "-"), dash < slash,
              let from = Int64(s[..<dash].trimmingCharacters(in: .whitespaces)), let size = Int64(s[s.index(after: slash)...].trimmingCharacters(in: .whitespaces)), from >= 0, size > from else { return nil }
        return (from, size)
    }
}

/// One connection too many, and many providers send a film of a few seconds that says so, with every sign of success: that isn't to be taken
/// for the one that was asked for.
enum Notice {
    /// No film and no episode is as small as this.
    static let least: Int64 = 3_000_000
    /// `size`: how large all of it is by the answer, less than 0 when it doesn't say. `known`: how large the film is, 0 when that isn't known yet.
    static func isOne(size: Int64, known: Int64, kind: String, ext: String) -> Bool {
        if known > 0 { return size < 0 || size != known && size < min(60_000_000, known / 4) }
        if size >= 0, size < least { return true }
        // Those come as television does. (Of an unknown size it's only believed when it's over, and there was very little of it.)
        return kind == "video/mp2t" && !["ts", "m2ts", "mts", ""].contains(ext.lowercased()) && size >= 0 && size < 60_000_000
    }
}

/// How fast something comes in.
struct Pace {
    private var marks: [(clock: Double, bytes: Int64)] = []
    private var all: Int64 = 0
    mutating func came(_ n: Int64, clock: Double) {
        all += n
        if let l = marks.last, clock - l.clock < 0.2 { return }
        marks.append((clock, all))
        while marks.count > 2, clock - marks[1].clock > 15 { marks.removeFirst() }
    }
    /// In bytes a second, over the last `span` seconds or as long as it has been going.
    func speed(over span: Double, clock: Double) -> Double {
        guard let first = marks.first else { return 0 }
        let from = marks.last { clock - $0.clock >= span } ?? first, t = clock - from.clock
        return t < 0.5 ? 0 : Double(all - from.bytes) / t
    }
}

/// Many providers send the beginning of what's asked for as fast as they can, and the rest hardly faster than it's watched. Asked again
/// from there on it's as fast as before. Where that didn't help, or it took too long to be let in again, it's tried less and less often.
struct Slowdown {
    private var pause = 30.0, next = 0.0
    private var last: (speed: Double, clock: Double)?

    /// Whether to ask again. `now`, `just` and `best`: how fast this connection is, was in the last two seconds, and was at its best;
    /// `age`: how long it has been there, `brought`: how much came with it, `left`: how much is still to come.
    mutating func asksAgain(now: Double, just: Double, best: Double, age: Double, brought: Int64, left: Int64, clock: Double) -> Bool {
        guard clock >= next, age > 9, best > 400_000, now < 0.4 * best, Double(left) > 15 * max(just, 1) else { return false }
        // All the time that has gone by since the last one was let go: would that one have brought more?
        if let l = last, Double(brought) < 1.3 * l.speed * (clock - l.clock) { last = nil; pause = min(pause * 3, 1_800); next = clock + pause; return false }
        last = (max(just, now / 2), clock)
        return true
    }
}

/// How many connections downloads may use at a time.
enum Lanes {
    static let most = 4
    /// `allowed`: how many the subscription has; `others`: how many of them are in use, but not by downloads. With three or more
    /// one stays free: somebody may want to watch on another device.
    static func count(allowed: Int, others: Int) -> Int {
        max(1, min(most, allowed - max(0, others) - (allowed >= 3 ? 1 : 0)))
    }
    /// What's left to wait, in a few words.
    static func left(_ bytes: Int64, at speed: Double) -> String? {
        guard speed > 20_000, bytes > 0 else { return nil }
        let s = Double(bytes) / speed
        if s < 50 { return "less than a minute left" }
        let m = Int((s / 60).rounded(.up))
        if m < 60 { return "\(m) min left" }
        return "\(m / 60) h \(m % 60) min left"
    }
    /// In the unit people know from their line.
    static func speed(_ bytes: Double) -> String {
        bytes >= 995_000 ? String(format: bytes >= 9_950_000 ? "%.0f MB/s" : "%.1f MB/s", bytes / 1_000_000) : "\(Int((bytes / 1000).rounded())) KB/s"
    }
}
