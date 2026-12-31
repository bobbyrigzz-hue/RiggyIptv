import Foundation

/// What's on this evening on the channels somebody watches: the longer programmes, by the time they begin.
enum Tonight {
    struct Pick: Equatable, Sendable { let channel: Int, programme: Programme }

    /// The part of this evening that's still to come. Nothing late at night, when it's over.
    static func span(now: Int, calendar: Calendar = .current) -> Range<Int>? {
        let d = Date(timeIntervalSince1970: Double(now) / 1000)
        guard calendar.component(.hour, from: d) >= 5, let from = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: d), let to = calendar.date(bySettingHour: 23, minute: 15, second: 0, of: d) else { return nil }
        let a = max(Int(from.timeIntervalSince1970 * 1000), now + 60_000), b = Int(to.timeIntervalSince1970 * 1000)
        return a < b ? a..<b : nil
    }

    /// `lists`: the programmes of each channel by time, the channel that's watched most first. Everybody's best comes before anybody's second.
    static func pick(_ lists: [[Programme]], now: Int, most: Int = 12, calendar: Calendar = .current) -> [Pick] {
        guard let t = span(now: now, calendar: calendar) else { return [] }
        var rounds: [[Pick]] = [[], []], titles = Set<String>()
        for (c, list) in lists.enumerated() {
            let all = list.filter { t.contains($0.start) && $0.stop - $0.start >= 25 * 60_000 && !$0.title.isBlank }.sorted { ($1.stop - $1.start, $0.start) < ($0.stop - $0.start, $1.start) }
            var n = 0
            for p in all where n < 2 {
                // The same on two channels, or twice in an evening, is there once.
                guard titles.insert(Names.fold(p.title)).inserted else { continue }
                rounds[n].append(Pick(channel: c, programme: p)); n += 1
            }
        }
        return (rounds[0] + rounds[1]).prefix(most).sorted { ($0.programme.start, $0.channel) < ($1.programme.start, $1.channel) }
    }
}
