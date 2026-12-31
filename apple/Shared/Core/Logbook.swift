import Foundation

/// What happened to a stream while it played, for finding out why it didn't play well. It has never an address or a login in it.
struct Logbook: Equatable {
    private struct Line: Equatable { var at: Double, what: String, times = 1, until: Double }
    private var lines: [Line] = [], told: [String: Int] = [:], gone = 0
    private let most: Int
    init(most: Int = 120) { self.most = max(10, most) }

    var isEmpty: Bool { lines.isEmpty }

    /// `at`: seconds since it was opened. `kind`: of these there may be hundreds, and the first few say enough.
    mutating func add(_ what: String, at t: Double, kind: String? = nil) {
        if let kind { let n = (told[kind] ?? 0) + 1; told[kind] = n; if n > 5 { return } }
        let what = Self.clean(what)
        if let i = lines.indices.last, lines[i].what == what { lines[i].times += 1; lines[i].until = t; return }
        lines.append(Line(at: t, what: what, until: t))
        // How it began stays, and the end of it.
        if lines.count > most { lines.remove(at: most / 5); gone += 1 }
    }

    var text: String {
        var out: [String] = []
        for (i, l) in lines.enumerated() {
            if i == most / 5, gone > 0 { out.append("         (\(gone) more)") }
            out.append(String(format: "%7.1f  ", l.at) + l.what + (l.times > 1 ? String(format: " (%d times, until %.1f)", l.times, l.until) : ""))
        }
        for (k, n) in told.sorted(by: { $0.key < $1.key }) where n > 5 { out.append("         \(k): \(n) in all") }
        return out.joined(separator: "\n")
    }

    /// Whatever looks like an address is taken out of it.
    static func clean(_ s: String) -> String {
        guard s.contains("//") else { return s }
        return s.split(separator: " ", omittingEmptySubsequences: false).map { $0.contains("//") ? "(address)" : $0 }.joined(separator: " ")
    }
}

/// What happened to the last streams, the one that's playing at the end.
struct Playbook {
    /// `waits`: how often it had to stop, `lasted`: for how many seconds it was on.
    struct Page { var title: String, at: Date, log: String, waits = 0, lasted = 0.0 }
    private(set) var pages: [Page] = []
    let most: Int
    init(most: Int = 8) { self.most = most }

    /// One that was gone again at once says nothing.
    mutating func add(_ p: Page, lasted: Double) {
        guard lasted > 3, !p.log.isEmpty else { return }
        var p = p; p.lasted = lasted.isFinite ? lasted : 0
        pages.append(p)
        if pages.count > most { pages.removeFirst() }
    }

    func text(_ last: Page? = nil, clock: (Date) -> String) -> String {
        (pages + (last.map { [$0] } ?? [])).map { "\(clock($0.at))  \($0.title)\n\($0.log)" }.joined(separator: "\n\n")
    }
}
