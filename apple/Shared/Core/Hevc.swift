import Foundation

/// A picture in HEVC, as nearly every channel in 4K has them, taken apart, so that it can be given to the phone's own decoder:
/// that wants each part with its length before it, and what describes all of them (the parameter sets) by itself.
enum Hevc {
    /// Where each part is. `lengthSize`: how many bytes before a part say how long it is; 0 where 0 0 1 comes before each, as in channels.
    static func parts(_ p: UnsafePointer<UInt8>, _ count: Int, lengthSize: Int) -> [Range<Int>] {
        var out: [Range<Int>] = []
        if lengthSize > 0 {
            var at = 0
            while at + lengthSize < count {
                var n = 0
                for i in 0..<lengthSize { n = n << 8 | Int(p[at + i]) }
                at += lengthSize
                guard n <= count - at else { break }
                if n > 2 { out.append(at..<at + n) }
                at += n
            }
            return out
        }
        var i = 0, from = -1
        func end(_ to: Int) {
            guard from >= 0 else { return }
            var to = to
            while to > from, p[to - 1] == 0 { to -= 1 }
            if to - from > 2 { out.append(from..<to) }
        }
        while i + 2 < count {
            if p[i + 2] > 1 { i += 3 } else if p[i + 2] == 1, p[i] == 0, p[i + 1] == 0 { end(i); from = i + 3; i += 3 } else { i += 1 }
        }
        end(count)
        return out
    }

    /// What a picture is, by its first part.
    struct Look: Equatable {
        /// Its parts, and how much room they take with four bytes before each.
        var parts: [Range<Int>] = [], size = 0
        var kind: UInt8 = 63
        /// Its first part is there.
        var begins = false
        /// Descriptions that came along with it, and notes.
        var sets: [Range<Int>] = [], notes: [Range<Int>] = []
        /// What came before has ended, or it all ends with this one: what comes then stands by itself.
        var fresh = false, ends = false

        /// A whole picture: a decoder can begin with it.
        var isKey: Bool { (16...21).contains(kind) }
        /// No other picture needs it.
        var isSpare: Bool { kind < 16 && kind % 2 == 0 }
        /// It's shown before the key picture that it comes after, and only others like it need it. Most of them lean on what was before that.
        var isAside: Bool { (6...9).contains(kind) }
        /// A key picture where two pieces were put together: those beside it can't be made.
        var isCut: Bool { (16...18).contains(kind) || fresh && isKey }
    }
    static func look(_ p: UnsafePointer<UInt8>, _ all: [Range<Int>]) -> Look {
        var l = Look()
        for r in all {
            // Another layer (for 3D): the decoder makes the first.
            guard p[r.lowerBound] & 1 == 0, p[r.lowerBound + 1] >> 3 == 0 else { continue }
            let kind = p[r.lowerBound] >> 1 & 63
            switch kind {
            case 0..<32:
                if l.parts.isEmpty { l.kind = kind; l.begins = p[r.lowerBound + 2] & 0x80 != 0 }
                l.parts.append(r); l.size += r.count + 4
            case 32...34: l.sets.append(r)
            case 39: l.notes.append(r)
            case 36, 37: if l.parts.isEmpty { l.fresh = true } else { l.ends = true }
            default: break
            }
        }
        return l
    }

    /// What a channel says in its notes about the light: that it's in HDR after all (in Europe that's often only said there), and what
    /// the brightest of it is. The last two go to the screen the way they come.
    struct Light: Equatable {
        /// 18 is HLG, 16 is PQ.
        var curve: UInt8?, screen: [UInt8]?, level: [UInt8]?
        var isEmpty: Bool { curve == nil && screen == nil && level == nil }

        mutating func read(_ note: [UInt8]) {
            let d = plain(note, most: 6_000)
            var at = 0
            func number() -> Int? { var n = 0; while at < d.count { let x = Int(d[at]); at += 1; n += x; if x < 255 { return n } }; return nil }
            // The last byte only says that it ends there.
            while at + 2 < d.count, let kind = number(), let size = number(), at + size <= d.count {
                let what = Array(d[at..<at + size]); at += size
                switch kind {
                case 137 where size == 24: screen = what
                case 144 where size == 4: level = what
                case 147 where size == 1: curve = what[0]
                default: break
                }
            }
        }
    }

    /// A part without its head and without the 3 that's put in after two zeros, where it could be taken for the beginning of another.
    private static func plain(_ part: [UInt8], most: Int) -> [UInt8] {
        var out: [UInt8] = [], zeros = 0
        for x in part.dropFirst(2).prefix(most) {
            if zeros >= 2, x == 3 { zeros = 0; continue }
            zeros = x == 0 ? zeros + 1 : 0; out.append(x)
        }
        return out
    }

    /// What describes the pictures, in three kinds; there can be a few of each, told apart by a number.
    struct Sets: Equatable {
        private(set) var all: [[UInt8: [UInt8]]] = [[:], [:], [:]]
        var isComplete: Bool { !all.contains { $0.isEmpty } }
        /// The way the decoder wants them.
        var inOrder: [[UInt8]] { all.flatMap { a in a.sorted { $0.key < $1.key }.map(\.value) } }

        /// True if it's a new one, or another than before.
        @discardableResult mutating func take(_ part: [UInt8]) -> Bool {
            guard part.count > 4, let kind = part.first.map({ Int($0 >> 1 & 63) - 32 }), (0...2).contains(kind) else { return false }
            let number: UInt8
            switch kind {
            case 0: number = part[2] >> 4
            case 1: guard let s = Shape(part) else { return false }; number = s.number
            default: var b = Bits(part); number = UInt8(clamping: b.number())
            }
            guard number < 64, all[kind][number] != part else { return false }
            all[kind][number] = part
            return true
        }
        /// From what a film or a channel says at its beginning, and how long the lengths in it are (0: 0 0 1 comes before each part).
        static func from(_ d: [UInt8]) -> (sets: Sets, lengthSize: Int) {
            var s = Sets()
            guard d.count > 23, d[0] == 1 || !(d[0] == 0 && d[1] == 0 && d[2] <= 1) else {
                d.withUnsafeBufferPointer { b in if let p = b.baseAddress { for r in parts(p, d.count, lengthSize: 0) { s.take(Array(d[r])) } } }
                return (s, 0)
            }
            var at = 23
            for _ in 0..<Int(d[22]) {
                guard at + 3 <= d.count else { break }
                let n = Int(d[at + 1]) << 8 | Int(d[at + 2]); at += 3
                for _ in 0..<n {
                    guard at + 2 <= d.count else { break }
                    let size = Int(d[at]) << 8 | Int(d[at + 1]); at += 2
                    guard at + size <= d.count else { break }
                    s.take(Array(d[at..<at + size])); at += size
                }
            }
            return (s, Int(d[21] & 3) + 1)
        }
        /// How the pictures are, by the first of those that say so.
        var shape: Shape? { all[1].min { $0.key < $1.key }.flatMap { Shape($0.value) } }
    }

    /// How large the pictures are, how fine their colours, and how many may have to wait because one that's shown earlier comes later.
    struct Shape: Equatable {
        var number: UInt8 = 0, width = 0, height = 0, bits = 8, chroma = 1, waiting = 0
        /// Its colours use all of the numbers there are.
        var full = false

        init?(_ sps: [UInt8]) {
            var b = Bits(sps)
            _ = b.take(4); let layers = Int(b.take(3)); _ = b.take(1)
            b.skip(88 + 8)
            if layers > 0 {
                var has: [(Bool, Bool)] = []
                for i in 0..<8 { let a = b.take(1), c = b.take(1); if i < layers { has.append((a != 0, c != 0)) } }
                for h in has { b.skip((h.0 ? 88 : 0) + (h.1 ? 8 : 0)) }
            }
            number = UInt8(clamping: b.number())
            chroma = b.number()
            if chroma == 3 { _ = b.take(1) }
            width = b.number(); height = b.number()
            if b.take(1) != 0 {
                let x = chroma == 1 || chroma == 2 ? 2 : 1, y = chroma == 1 ? 2 : 1
                width -= x * (b.number() + b.number()); height -= y * (b.number() + b.number())
            }
            bits = 8 + b.number(); _ = b.number(); _ = b.number()
            let each = b.take(1) != 0
            for _ in (each ? 0 : layers)...layers { _ = b.number(); waiting = b.number(); _ = b.number() }
            guard !b.ranOut, number < 16, width > 0, height > 0, width <= 16384, height <= 16384, bits <= 16, chroma <= 3, waiting <= 16 else { return nil }
        }
    }

    /// Reads numbers of a few bits.
    private struct Bits {
        private let d: [UInt8]
        private var at = 0, ranOutAt = false
        var ranOut: Bool { ranOutAt }
        init(_ part: [UInt8]) { d = plain(part, most: 400) }
        mutating func take(_ n: Int) -> UInt32 {
            var v: UInt32 = 0
            for _ in 0..<n {
                guard at >> 3 < d.count else { ranOutAt = true; return v }
                v = v << 1 | UInt32(d[at >> 3] >> (7 - UInt8(at & 7)) & 1); at += 1
            }
            return v
        }
        mutating func skip(_ n: Int) { at += n; if at > d.count * 8 { ranOutAt = true } }
        mutating func number() -> Int {
            var zeros = 0
            while take(1) == 0 { zeros += 1; if ranOutAt || zeros > 31 { ranOutAt = true; return 0 } }
            return (1 << zeros) - 1 + Int(take(zeros))
        }
    }
}

/// Whether it's to be believed when a channel says of a picture that a part of it is missing. Some say so all the time.
struct Rumour {
    private var often = 0.0, doubted = false
    mutating func holds(_ said: Bool) -> Bool {
        often += ((said ? 1 : 0) - often) * 0.04
        if often > 0.5 { doubted = true } else if often < 0.15 { doubted = false }
        return said && !doubted
    }
}

/// Pictures come in the order in which they can be made, and that's often another than the one they're shown in.
struct Order<P> {
    private var held: [(at: Double, what: P)] = [], last = -Double.infinity
    /// So many more have to wait than the channel says.
    private(set) var more = 0
    var count: Int { held.count }
    /// One that was made. What can be shown now is returned: `waiting` of them may have to wait for one that comes later.
    mutating func add(_ what: P, at: Double, waiting: Int) -> [(at: Double, what: P)] {
        // It should have been shown already.
        if at < last { more = min(more + 1, 6) }
        held.insert((at, what), at: held.firstIndex { $0.at > at } ?? held.count)
        guard held.count > waiting + more else { return [] }
        let out = Array(held.prefix(held.count - waiting - more)); held.removeFirst(out.count)
        last = max(last, out.last?.at ?? last); return out
    }
    /// Nothing comes that would have to be shown before any of them.
    mutating func rest() -> [(at: Double, what: P)] { defer { last = max(last, held.last?.at ?? last); held = [] }; return held }
    /// It goes on at another place.
    mutating func begin() { held = []; last = -.infinity }
}
