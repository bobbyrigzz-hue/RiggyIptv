import Foundation

/// When the clock that the picture and the sound share may start, when it has to stop for more to arrive, and when it goes on
/// without one of the two. All places are in seconds of the stream.
///
/// A channel sends the sound of a picture later than the picture itself, often by a second. A clock that starts as soon as
/// there's a little of either starts too early for the sound: every piece of it comes a moment after it should have been heard
/// and is left out, or it comes just in time, and not any more after the next hiccup.
///
/// Very large pictures come in parts of many seconds each, and a part takes seconds to arrive. What was enough for the last
/// pause between two of them isn't always enough for the next. So with every stop that follows soon after another it stands
/// still a little longer and gathers more, until the longest pause is covered: a few stops at the most instead of one every time.
struct ClockRule {
    struct Side {
        /// The stream has it at all.
        var exists = false
        /// Where the first piece that was handed to the phone begins; nil as long as there's none.
        var first: Double?
        /// Where the last one ends.
        var last = 0.0
        /// More has arrived and waits to be decoded.
        var waiting = false
        /// The phone has no room for more at the moment.
        var full = false
        /// Nothing more of it will come.
        var ended = false
        /// Where a part of it is missing.
        var gaps: [(from: Double, to: Double)] = []
        /// How far it has come in, decoded or not.
        var read = 0.0

        /// How much there is from a place on, ready to be seen or heard.
        func ahead(of at: Double) -> Double { full && last > at ? .infinity : last - at }
        /// How much has come in from a place on.
        func store(from at: Double) -> Double { max(read, last) - at }
    }

    var live = false
    /// How much is to have come in before it begins. One that comes no faster than it plays isn't waited for longer than that.
    var head: Double
    /// So long before the sound ends it has to stop: headphones without a wire are handed theirs early.
    var edge = 0.1
    /// The pictures come and the sound doesn't: it isn't waited for until it comes again.
    private(set) var silent = false
    private var back = 0.0, backUntil = 0.0
    /// Since when both are there; and since when it could have started, but with next to nothing in store.
    private var both: Double?, thin: Double?
    /// How much sound came after its time lately.
    private var late = 0.0
    /// How much further the pictures have come in than the sound, as a rule.
    private(set) var lead = 0.0
    /// When it had to stop in the last minute and a half.
    private var stops: [Double] = []
    /// How much is to have come in before it goes on, and how long it stands still at least.
    private(set) var cushion = 1.2, pause = 0.0

    static func head(live: Bool) -> Double { live ? 1.2 : 0 }
    init(live: Bool = false, head: Double? = nil) { self.live = live; self.head = head ?? Self.head(live: live) }

    /// For another place in the film: what was learnt about how it comes in stays.
    func anew() -> ClockRule { var r = ClockRule(live: live, head: head); r.edge = edge; r.stops = stops; r.lead = lead; return r }

    /// A piece of sound has come in, when the pictures had come in up to `read`.
    mutating func soundCame(at: Double, read: Double) {
        let by = min(8, max(0, read - at))
        lead = by > lead ? by : lead + (by - lead) * 0.002
    }

    /// Where to start, or nil to wait for more. `waited` is how long it has done that, `end` that nothing more will come, `brim`
    /// that there's no room for more, and `read` how far the pictures have been read.
    mutating func start(picture v: Side, sound s: Side, read: Double, waited: Double, end: Bool, brim: Bool = false) -> Double? {
        let firsts = [v.exists ? v.first : nil, s.exists ? s.first : nil].compactMap { $0 }
        guard let latest = firsts.max(), let earliest = firsts.min() else { return nil }
        guard (!v.exists || v.first != nil) && (!s.exists || s.first != nil) else {
            // One of the two isn't there. In a film it may be that there just isn't any sound at this place; where some has come in and only
            // waits for its decoder, there is.
            guard end || waited > 4 || (!live && v.first != nil && !s.waiting && waited > 1 && read - earliest > 8) else { return nil }
            silent = s.exists && s.first == nil
            return earliest
        }
        // Where both have something. In a film where one of them begins much later, that would leave out a part of it.
        let at = !live && latest - earliest > 3 ? earliest : latest
        // The phone has no room for all the sound before a film's first picture: it's heard until that comes.
        if !live, s.exists, let first = s.first, s.full, s.last <= at { return first }
        if both == nil { both = waited }
        let since = waited - (both ?? waited)
        if end || since > 5 + head { return at }
        let need = live ? 0.4 : 0.25
        guard !s.exists || s.ahead(of: at) >= need || since > 5 else { return nil }
        // Most channels send a few seconds at once when they're opened. One that doesn't would stop at its first hiccup: it
        // waits until there's a little more, once.
        let store = brim ? .infinity : min(v.exists ? v.store(from: at) : .infinity, s.exists ? s.store(from: at) : .infinity)
        if store < head {
            if thin == nil { thin = waited }
            if let thin, waited - thin < head { return nil }
        }
        // Some have very few pictures: a radio station with a slide now and then.
        return !v.exists || v.ahead(of: at) >= need || since > 1.5 ? at : nil
    }

    /// Whether it has to stop at `now`, because what comes next hasn't arrived. `read` is how far the pictures have been read.
    func runsDry(at now: Double, picture v: Side, sound s: Side, read: Double) -> Bool {
        if s.exists, !silent, s.first != nil, !s.ended {
            // Too much of it comes too late to be heard: the pictures have to wait for it once.
            if late > 0.6 { return true }
            guard !s.waiting, now > s.last - edge else { return false }
            // Where the pictures were read far beyond this place, there just isn't any sound here.
            return !v.exists || read - now < max(4, lead + 2)
        }
        return v.exists && v.first != nil && !v.ended && !v.waiting && now > v.last - 0.03
    }

    /// It stops. `clock` is any clock that runs on.
    mutating func stopped(at clock: Double) {
        stops.removeAll { clock - $0 > 90 || $0 > clock }
        stops.append(clock)
        let n = min(stops.count, 4) - 1
        cushion = [1.2, 2.5, 5, 8][n]; pause = [0, 1, 2.5, 4][n]
    }
    /// How often it stopped in the last minute and a half.
    func stopped(since clock: Double) -> Int { stops.lazy.filter { clock - $0 <= 90 }.count }

    /// Whether there's enough again to go on from `at`, where it stopped. `brim`: there's no room for more to come in.
    mutating func goesOn(from at: Double, picture v: Side, sound s: Side, waited: Double, end: Bool, brim: Bool = false) -> Bool {
        late = 0
        if end { return true }
        let p = v.exists && v.first != nil ? v : nil, q = s.exists && s.first != nil && !silent ? s : nil
        let sides = [p, q].compactMap { $0 }
        guard !sides.isEmpty, waited >= pause else { return false }
        // It counts what has come in: of very large pictures only a few can be ready at a time.
        let ready = sides.map { $0.ahead(of: at) }, store = brim ? .infinity : sides.map { $0.store(from: at) }.min() ?? 0
        if (ready.min() ?? 0) > 0.3, store > cushion { return true }
        // The pictures are here and the sound isn't, though it should have come with them.
        if let p, let q, p.store(from: at) > lead + 1.2, q.store(from: at) < 0.2, waited > 3 { silent = true; back = 0; return true }
        // The sound is here, and pictures are few, or take the phone longer.
        if let q, q.ahead(of: at) > 0.3, brim || q.store(from: at) > cushion, waited > 2 { return true }
        // It comes in too slowly for that: as soon as it's worth it.
        if waited > min(15, 3 * cushion + 2), (q ?? p)?.ahead(of: at) ?? 0 > 0.3, store > max(0.6, cushion / 4) { return true }
        return waited > 25 && (ready.max() ?? 0) > 0.3
    }

    /// A channel that lost a few seconds on its way: where to go on, when there's neither picture nor sound at `now`.
    func leap(at now: Double, picture v: Side, sound s: Side) -> Double? {
        guard live else { return nil }
        let both = (v.exists && v.first != nil ? [v] : []) + (s.exists && s.first != nil && !silent ? [s] : [])
        let ends = both.compactMap { side in side.gaps.first { now > $0.from - 0.03 && now < $0.to - 0.3 }?.to }
        return ends.count == both.count ? ends.min() : nil
    }

    /// A piece of sound has arrived; `now` is where the clock is, if it's running. One that begins before that is left out.
    mutating func came(from: Double, to: Double, now: Double?) {
        if let now, from < now - Self.slack { late += to - from } else { late = max(0, late - (to - from) * 0.1) }
        // One that comes back has to do so for a while before it's waited for again.
        guard silent else { return }
        if abs(from - backUntil) > 0.5 { back = 0 }
        back += to - from; backUntil = to
        if back > 1 { silent = false }
    }
    /// So much too late is still in time.
    static let slack = 0.005
}

/// Keeps the times of a channel running on when its provider starts it anew or plays it in a loop. The times in the stream jump
/// then, and picture and sound get to that place at moments of their own.
struct Timeline {
    private var last: [Int32: Double] = [:], shift: [Int32: Double] = [:]
    /// By how much the part of the stream that began last is moved.
    private var newest = 0.0
    /// Those that may get what they have had already, after a new connection.
    private var again: Set<Int32> = []

    /// There's a new connection: a provider sends the last few seconds once more then.
    mutating func reconnected() { again = Set(last.keys) }

    /// Where a packet belongs, or nil if it was here before.
    mutating func place(_ raw: Double, of i: Int32, lasts: Double) -> Double? {
        var by = shift[i] ?? newest
        if let before = last[i] {
            let jump = raw + by - before
            if jump <= 0, jump > -20, again.contains(i) { return nil }
            if jump > 10 || jump < -1 {
                // The other one was here first: they stay together as they are in the stream.
                if by != newest, abs(raw + newest - before) < 5 { by = newest }
                else { by = before + lasts - raw; newest = by }
            }
            again.remove(i)
        } else if let other = last.values.max(), abs(raw + by - other) > 10 {
            // Two clocks that have nothing to do with each other.
            by = other - raw
        }
        shift[i] = by
        last[i] = raw + by
        return raw + by
    }
}
