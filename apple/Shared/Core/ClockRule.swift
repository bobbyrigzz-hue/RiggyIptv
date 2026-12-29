import Foundation

/// When the clock that the picture and the sound share may start, when it has to stop for more to arrive, and when it goes on
/// without one of the two. All places are in seconds of the stream.
///
/// A channel sends the sound of a picture later than the picture itself, often by a second. A clock that starts as soon as
/// there's a little of either starts too early for the sound: every piece of it comes a moment after it should have been heard
/// and is left out, or it comes just in time, and not any more after the next hiccup.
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

        /// How much there is from a place on.
        func ahead(of at: Double) -> Double { full && last > at ? .infinity : last - at }
        /// How much has come in from a place on.
        func store(from at: Double) -> Double { max(read, last) - at }
    }

    var live = false
    /// The pictures come and the sound doesn't: it isn't waited for until it comes again.
    private(set) var silent = false
    private var back = 0.0, backUntil = 0.0
    /// Since when it could have started, but with next to nothing in store.
    private var thin: Double?
    /// How much sound came after its time, one piece after another.
    private var late = 0.0

    init(live: Bool = false) { self.live = live }

    /// Where to start, or nil to wait for more. `waited` is how long it has done that, `end` that nothing more will come, and
    /// `read` how far the pictures have been read.
    mutating func start(picture v: Side, sound s: Side, read: Double, waited: Double, end: Bool) -> Double? {
        let firsts = [v.exists ? v.first : nil, s.exists ? s.first : nil].compactMap { $0 }
        guard let latest = firsts.max(), let earliest = firsts.min() else { return nil }
        guard (!v.exists || v.first != nil) && (!s.exists || s.first != nil) else {
            // One of the two isn't there. In a film it may be that there just isn't any sound at this place.
            guard end || waited > 4 || (!live && v.first != nil && waited > 1 && read - earliest > 8) else { return nil }
            silent = s.exists && s.first == nil
            return earliest
        }
        // Where both have something. In a film where one of them begins much later, that would leave out a part of it.
        let at = !live && latest - earliest > 3 ? earliest : latest
        // The phone has no room for all the sound before a film's first picture: it's heard until that comes.
        if !live, s.exists, let first = s.first, s.full, s.last <= at { return first }
        if end || waited > 5 { return at }
        let need = live ? 0.4 : 0.25
        guard !s.exists || s.ahead(of: at) >= need else { return nil }
        // Most channels send a few seconds at once when they're opened. One that doesn't would stop at its first hiccup: it
        // waits until there's a little more, once.
        let store = min(v.exists ? v.store(from: at) : .infinity, s.exists ? s.store(from: at) : .infinity)
        if live, store < 1.2 {
            if thin == nil { thin = waited }
            if let since = thin, waited - since < 1.2 { return nil }
        }
        // Some have very few pictures: a radio station with a slide now and then.
        return !v.exists || v.ahead(of: at) >= need || waited > 1.5 ? at : nil
    }

    /// Whether it has to stop at `now`, because what comes next hasn't arrived. `read` is how far the pictures have been read.
    func runsDry(at now: Double, picture v: Side, sound s: Side, read: Double) -> Bool {
        if s.exists, !silent, s.first != nil, !s.ended {
            // All of it comes too late to be heard: the pictures have to wait for it once.
            if late > 0.8 { return true }
            guard !s.waiting, now > s.last - 0.1 else { return false }
            // Where the pictures were read far beyond this place, there just isn't any sound here.
            return !v.exists || read - now < 4
        }
        return v.exists && v.first != nil && !v.ended && !v.waiting && now > v.last - 0.03
    }

    /// Whether there's enough again to go on from `at`, where it stopped.
    mutating func goesOn(from at: Double, picture v: Side, sound s: Side, waited: Double, end: Bool) -> Bool {
        late = 0
        if end { return true }
        let pictures = v.exists && v.first != nil ? v.ahead(of: at) : nil
        let sound = s.exists && s.first != nil && !silent ? s.ahead(of: at) : nil
        let both = [pictures, sound].compactMap { $0 }
        guard let least = both.min(), let most = both.max() else { return false }
        if least > 1.2 || (waited > 5 && least > 0.2) { return true }
        // The pictures are here and the sound isn't.
        if let p = pictures, let q = sound, p > 1.2, q < 0.2, waited > 3 { silent = true; back = 0; return true }
        // The sound is here, and pictures are few.
        if let q = sound, q > 1.2, waited > 2 { return true }
        return waited > 8 && most > 0.2
    }

    /// A channel that lost a few seconds on its way: where to go on, when there's neither picture nor sound at `now`.
    func leap(at now: Double, picture v: Side, sound s: Side) -> Double? {
        guard live else { return nil }
        let both = (v.exists && v.first != nil ? [v] : []) + (s.exists && s.first != nil && !silent ? [s] : [])
        let ends = both.compactMap { side in side.gaps.first { now > $0.from - 0.03 && now < $0.to - 0.3 }?.to }
        return ends.count == both.count ? ends.min() : nil
    }

    /// A piece of sound has arrived; `now` is where the clock is, if it's running.
    mutating func came(from: Double, to: Double, now: Double?) {
        if let now, to < now { late += to - from } else { late = 0 }
        // One that comes back has to do so for a while before it's waited for again.
        guard silent else { return }
        if abs(from - backUntil) > 0.5 { back = 0 }
        back += to - from; backUntil = to
        if back > 1 { silent = false }
    }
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
