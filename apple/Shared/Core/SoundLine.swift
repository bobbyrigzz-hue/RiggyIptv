import Foundation

/// Decoded sound on one unbroken line.
///
/// A stream says when each small piece of its sound (about a fiftieth of a second) is to be heard, but seldom exactly: films in
/// MKV files, and many channels, round it to a thousandth of a second. Played at just those times there's a tiny gap or an overlap
/// after every piece, and that's heard as a crackle. So the pieces are put right after one another, as they were cut, and their times
/// only say where the line begins and whether it strays from the picture. That is put right too slowly to be heard.
///
/// Surround sound mixed down for two ears can also get louder than there's room for. It's turned down for that moment instead of
/// being cut off, which is heard as rattling.
///
/// With `evens` on, loud and quiet channels are also made equally loud (see Evener).
///
/// A piece that came damaged is left out (see `broken`): decoded all the same it can be a beep ten times as loud as what's on. The
/// hole, about a thirtieth of a second, is filled with what was heard last, dying away.
///
/// Everything is in samples, 48,000 a second, as pairs of left and right. Used from the sound thread only.
struct SoundLine {
    /// A stretch of sound that's ready: where it begins on the line, and what's in it.
    struct Stretch {
        let start: Int; let samples: [Float]
        var end: Int { start + samples.count / 2 }
        /// The same, but it begins softly: what should come before it wasn't heard.
        var rising: Stretch {
            var s = samples; let n = min(SoundLine.fade, s.count / 2)
            for i in 0..<n { let g = Float(i) / Float(n); s[2 * i] *= g; s[2 * i + 1] *= g }
            return Stretch(start: start, samples: s)
        }
    }

    static let rate = 48_000
    /// So much is handed on at once: a twentieth of a second.
    private static let whole = 2_400
    /// More than this isn't rounding: something is missing, or comes a second time.
    private static let torn = 4_800
    /// Further from the picture than this and it's put right, until it's as near as that.
    private static let far = 720.0, near = 48.0
    /// It's put right by one sample in this many, which nobody can hear.
    private static let unit = 480
    private static let around = 8
    private static let fade = 144
    /// The loudness is looked at in steps this long, one step ahead.
    private static let step = 240
    private static let ceiling: Float = 0.98
    /// How much louder it may get again with each step.
    private static let back: Float = 1.004
    /// What a hole is filled with is quiet after this long, and what comes after it is as loud as it should be after this.
    private static let dying = 1_920, rising = 240

    /// What's still to be put on the line while that is being put right, and the few samples that were before it.
    private var raw: [Float] = []
    private var past = [Float](repeating: 0, count: 2 * SoundLine.around)
    /// On the line, not handed on yet.
    private var ready: [Float] = []
    /// Where the first of `ready` is; nil when there's no line.
    private var start: Int?
    /// Where the sound ended that was heard last, so nothing is heard twice.
    private var heard = Int.min
    private var fadeIn = 0
    /// How far the stream's times are from the line, evened out; and whether that's being put right (1: one too many, -1: one too few).
    private var lean = 0.0
    private var turn = 0
    private var gain: Float = 1
    /// The other factor, for making it equally loud; and what works that out.
    private var loud: Float = 1
    private var evener: Evener?
    /// The last that was put on the line, for filling a hole; and that there's one before the next piece.
    private var recent: [Float] = []
    private var hole = false
    /// How often the line had to begin anew, for the tests.
    private(set) var breaks = 0
    /// How many times it was put right by a sample, for the tests.
    private(set) var nudges = 0
    /// How many holes were filled.
    private(set) var filled = 0

    private var end: Int? { start.map { $0 + (ready.count + raw.count) / 2 } }
    /// When a piece that doesn't say when it's to be heard is: right after the one before.
    var next: Double? { end.map { Double($0) / Double(Self.rate) } }

    /// Forgets everything, for another place in the film or another sound track. It's as loud there as here.
    mutating func reset() {
        let b = breaks, n = nudges, f = filled, e = evener
        self = SoundLine(); breaks = b; nudges = n; filled = f
        if let e { even(true, remembered: e.knows ? e.factor : nil) }
    }

    /// Makes it equally loud from now on, or leaves it as it is. `remembered`: what this channel was played with before.
    mutating func even(_ on: Bool, remembered: Float? = nil) {
        evener = on ? Evener(remembered: remembered) : nil
        if on, start == nil { loud = evener?.factor ?? 1 }
    }
    var evens: Bool { evener != nil }
    /// What it's played with right now.
    var factor: Float { evener?.factor ?? 1 }
    /// What it's played with, once that's known well enough to be remembered.
    var evened: Float? { evener.flatMap { $0.knows ? $0.factor : nil } }

    /// A piece is missing here, or it came damaged and was left out. What follows is joined to what was before it without a click.
    mutating func broken() { if start != nil { hole = true } }

    /// Whether a piece is so much louder than what was just heard that it can't be right, when it's known to have come damaged.
    func absurd(_ p: UnsafePointer<Float>, count: Int) -> Bool {
        guard count > 0, recent.count >= 2 * Self.rising else { return true }
        func strength(_ n: Int, _ v: (Int) -> Float) -> Float { var s: Float = 0; for i in 0..<n { let x = v(i); s += x * x }; return (s / Float(n)).squareRoot() }
        let now = strength(2 * count) { p[$0] }, before = recent.withUnsafeBufferPointer { r in strength(r.count) { r[$0] } }
        return !(now < max(0.02, 1.8 * before))
    }

    /// The next piece, and when the stream says it's to be heard. Returns what's ready. `doubtful`: something may be missing before it.
    mutating func add(_ p: UnsafePointer<Float>, count: Int, at time: Double, doubtful: Bool = false) -> [Stretch] {
        guard count > 0, time.isFinite, abs(time) < 1e8 else { return [] }
        let said = Int((time * Double(Self.rate)).rounded())
        var from = 0, out: [Stretch] = []
        if let end {
            let off = said - end
            if abs(off) > Self.torn {
                out = finish()
                breaks += 1
            } else if hole || doubtful, off > Self.rising {
                hole = true
                fill(off)
            } else {
                lean += (Double(off) - lean) * 0.03
                if turn == 0 { if abs(lean) > Self.far { turn = lean < 0 ? 1 : -1 } } else if lean * Double(turn) > -Self.near { turn = 0 }
            }
        }
        if start == nil {
            // What was heard already isn't heard again.
            if said + count <= heard { return out }
            from = max(0, heard > said ? heard - said : 0)
            start = said + from
            lean = 0; turn = 0; gain = 1; fadeIn = Self.fade
            past = [Float](repeating: 0, count: 2 * Self.around)
            hole = false
        }
        let rises = hole ? min(Self.rising, count - from) : 0
        if hole { hole = false; if !quietEnd { fadeOut() } }
        // A piece that arrived damaged can say anything.
        let first = raw.count
        for i in (2 * from)..<(2 * count) { let v = p[i]; raw.append(v > 4 ? 4 : v < -4 ? -4 : v == v ? v : 0) }
        for i in 0..<rises { let g = Float(i) / Float(rises); raw[first + 2 * i] *= g; raw[first + 2 * i + 1] *= g }
        remember(raw[first...])
        move()
        while ready.count / 2 >= Self.whole + Self.step { out.append(hand(Self.whole)) }
        return out
    }

    /// All that's still held, fading out: nothing follows it.
    mutating func finish() -> [Stretch] {
        guard start != nil else { return [] }
        lineUp(raw.count / 2)
        let n = ready.count / 2, f = min(Self.fade, n)
        for i in 0..<f { let g = Float(f - 1 - i) / Float(f); ready[2 * (n - f + i)] *= g; ready[2 * (n - f + i) + 1] *= g }
        let out = n > 0 ? [hand(n)] : []
        start = nil; raw = []; ready = []
        return out
    }

    // MARK: holes

    /// So much of the last that was put on the line is kept.
    private mutating func remember(_ s: ArraySlice<Float>) {
        recent.append(contentsOf: s)
        if recent.count > 2 * Self.dying { recent.removeFirst(recent.count - 2 * Self.dying) }
        quietEnd = false
    }

    /// Fills `n` samples with what was heard last, played backwards so that it begins where that ended, and dying away.
    private mutating func fill(_ n: Int) {
        let have = recent.count / 2, m = min(n, Self.dying), l = have > 0 ? recent[2 * have - 2] : 0, r = have > 0 ? recent[2 * have - 1] : 0
        raw.reserveCapacity(raw.count + 2 * n)
        for i in 0..<n {
            guard i < m, i + 1 < have else { raw.append(0); raw.append(0); continue }
            let c = Float(cos(Double.pi / 2 * Double(i) / Double(m))), g = c * c, k = 2 * (have - 2 - i)
            // For the first moment it goes on the way it was going, so that there's no corner.
            let t = i < 96 ? 1 - Float(i) / 96 : 0, on = 2 * t * t
            raw.append((recent[k] + on * (l - recent[k])) * g); raw.append((recent[k + 1] + on * (r - recent[k + 1])) * g)
        }
        filled += 1
        quietEnd = true
        // The next hole isn't filled with this one's filling.
        recent = []
    }
    /// The line ends in silence just now.
    private var quietEnd = false

    /// Nothing is missing by the times, but what comes next doesn't belong to what was before: that dies away first.
    private mutating func fadeOut() {
        let n = min(Self.fade, raw.count / 2)
        if n > 0 { for i in 0..<n { let g = Float(n - 1 - i) / Float(n), k = 2 * (raw.count / 2 - n + i); raw[k] *= g; raw[k + 1] *= g }; return }
        let r = min(Self.fade, ready.count / 2)
        for i in 0..<r { let g = Float(r - 1 - i) / Float(r), k = 2 * (ready.count / 2 - r + i); ready[k] *= g; ready[k + 1] *= g }
    }

    // MARK: onto the line

    private mutating func move() {
        let unit = Self.unit
        if turn == 0 { return lineUp(raw.count / 2) }
        while raw.count / 2 >= unit + 1 + Self.around {
            // 481 become 480, or 479 do. Between the samples it's worked out from the sixteen around that place.
            let taken = unit + turn
            var all = past; all.append(contentsOf: raw[0..<(2 * (taken + Self.around))])
            let table = turn > 0 ? Self.fewer : Self.more
            ready.reserveCapacity(ready.count + 2 * unit)
            all.withUnsafeBufferPointer { a in
                table.withUnsafeBufferPointer { t in
                    for i in 0..<unit {
                        let at = i * taken / unit
                        var l: Float = 0, r: Float = 0
                        for k in 0..<(2 * Self.around) { let w = t[i * 2 * Self.around + k]; l += w * a[2 * (at + k + 1)]; r += w * a[2 * (at + k + 1) + 1] }
                        ready.append(l); ready.append(r)
                    }
                }
            }
            keepPast(taken)
            raw.removeFirst(2 * taken)
            nudges += 1
        }
    }

    /// As it is, which is how it nearly always goes.
    private mutating func lineUp(_ n: Int) {
        guard n > 0 else { return }
        ready.append(contentsOf: raw[0..<(2 * n)])
        keepPast(n)
        raw.removeFirst(2 * n)
    }

    private mutating func keepPast(_ n: Int) {
        let k = 2 * Self.around
        if 2 * n >= k { past = Array(raw[(2 * n - k)..<(2 * n)]) } else { past = Array((past + raw[0..<(2 * n)]).suffix(k)) }
    }

    private static let fewer = weights(481), more = weights(479)
    /// For each of the 480: how much the sixteen samples around its place count (a sinc in a Kaiser window).
    private static func weights(_ taken: Int) -> [Float] {
        func bessel(_ x: Double) -> Double { var s = 1.0, t = 1.0; for k in 1..<30 { t *= (x / 2 / Double(k)) * (x / 2 / Double(k)); s += t }; return s }
        let a = Double(around), top = bessel(8)
        var out: [Float] = []
        for i in 0..<unit {
            let place = Double(i * taken) / Double(unit), part = place - Double(i * taken / unit)
            var w = (0..<(2 * around)).map { k -> Double in
                let d = Double(k + 1 - around) - part
                let s = abs(d) < 1e-9 ? 1 : sin(.pi * d) / (.pi * d)
                return abs(d) >= a ? 0 : s * bessel(8 * (1 - (d / a) * (d / a)).squareRoot()) / top
            }
            let sum = w.reduce(0, +); w = w.map { $0 / sum }
            out += w.map { Float($0) }
        }
        return out
    }

    // MARK: handing on

    /// The first `n` of what's ready, no louder than there's room for.
    private mutating func hand(_ n: Int) -> Stretch {
        let from = start ?? 0
        for i in 0..<min(fadeIn, n) { let g = Float(Self.fade - fadeIn + i) / Float(Self.fade); ready[2 * i] *= g; ready[2 * i + 1] *= g }
        fadeIn -= min(fadeIn, n)
        let have = ready.count / 2
        ready.withUnsafeMutableBufferPointer { a in
            func peak(_ i: Int) -> Float {
                var top: Float = 0
                for k in (2 * i)..<(2 * min(i + Self.step, have)) { top = max(top, abs(a[k])) }
                return top
            }
            func room(_ top: Float) -> Float { top > Self.ceiling ? Self.ceiling / top : 1 }
            var i = 0, here = peak(0)
            gain = min(gain, room(here * loud))
            while i < n {
                let k = min(Self.step, n - i), next = i + k < have ? peak(i + k) : 0
                let louder = evener?.listen(UnsafePointer(a.baseAddress! + 2 * i), frames: k) ?? 1
                // It's down before the loud part begins, and comes back slowly.
                let to = min(1, gain * Self.back, room(max(here, next) * max(loud, louder)))
                if gain != 1 || to != 1 || loud != 1 || louder != 1 {
                    for j in 0..<k {
                        let p = Float(j) / Float(k), g = (gain + (to - gain) * p) * (loud + (louder - loud) * p)
                        a[2 * (i + j)] = max(-1, min(1, a[2 * (i + j)] * g)); a[2 * (i + j) + 1] = max(-1, min(1, a[2 * (i + j) + 1] * g))
                    }
                }
                gain = to; loud = louder; here = next; i += k
            }
        }
        let s = Stretch(start: from, samples: Array(ready[0..<(2 * n)]))
        ready.removeFirst(2 * n)
        start = from + n
        heard = from + n
        return s
    }
}
