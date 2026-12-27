import Foundation

extension J {
    /// A provider's list, read item by item, with only the fields that are asked for; nil when it isn't one.
    /// JSONSerialization first makes every field of every item, as Apple's kind of objects. That takes many seconds for a
    /// hundred thousand channels and films, and this a fraction of one. It also puts up with what follows the list, and with
    /// letters that aren't UTF-8, which made JSONSerialization refuse all of it.
    static func list(_ data: Data, only wanted: [String]) -> [J]? {
        data.withUnsafeBytes { raw -> [J]? in
            var r = ListReader(raw.bindMemory(to: UInt8.self), wanted)
            return r.all()
        }
    }
}

private struct ListReader {
    private let b: UnsafeBufferPointer<UInt8>
    private let wanted: [(name: String, bytes: [UInt8])]
    private var i = 0
    private var scratch: [UInt8] = []

    init(_ b: UnsafeBufferPointer<UInt8>, _ wanted: [String]) {
        self.b = b
        self.wanted = wanted.map { ($0, Array($0.utf8)) }
    }

    private static let quote = UInt8(ascii: "\""), slash = UInt8(ascii: "\\"), comma = UInt8(ascii: ","), colon = UInt8(ascii: ":")
    private static let opens = UInt8(ascii: "["), closes = UInt8(ascii: "]"), begins = UInt8(ascii: "{"), ends = UInt8(ascii: "}")

    mutating func all() -> [J]? {
        // A mark some panels leave in front.
        if b.count > 2, b[0] == 0xEF, b[1] == 0xBB, b[2] == 0xBF { i = 3 }
        // Some panels number a list's items: {"0": {…}, "2": {…}}.
        let numbered = next() == Self.begins
        guard numbered || next() == Self.opens else { return nil }
        let end = numbered ? Self.ends : Self.closes
        i += 1
        var out: [J] = []
        out.reserveCapacity(b.count / 250)
        if next() == end { return out }
        while true {
            if numbered {
                guard next() == Self.quote, let k = token(), k.to > k.from, b[k.from..<k.to].allSatisfy({ (48...57).contains($0) }), next() == Self.colon else { return nil }
                i += 1
            }
            if next() == Self.begins {
                guard let o = object(everything: false, depth: 0) else { return nil }
                out.append(J(object: o))
            } else { guard skip() else { return nil } }
            switch next() {
            case Self.comma: i += 1
            case end: return out
            default: return nil
            }
        }
    }

    /// The next byte that isn't a space; 0 at the end.
    private mutating func next() -> UInt8 {
        while i < b.count {
            let c = b[i]
            if c != 32 && c != 10 && c != 13 && c != 9 { return c }
            i += 1
        }
        return 0
    }

    private mutating func object(everything: Bool, depth: Int) -> [String: Any]? {
        i += 1
        var out = [String: Any](minimumCapacity: everything ? 4 : wanted.count)
        if next() == Self.ends { i += 1; return out }
        while true {
            guard next() == Self.quote, let k = token() else { return nil }
            guard next() == Self.colon else { return nil }
            i += 1
            if let name = everything ? text(k) : name(k) {
                switch value(depth) {
                case .bad: return nil
                case .nothing: if everything { out[name] = NSNull() }
                case .it(let x): out[name] = x
                }
            } else { guard skip() else { return nil } }
            switch next() {
            case Self.comma: i += 1
            case Self.ends: i += 1; return out
            default: return nil
            }
        }
    }

    private enum Read { case bad, nothing, it(Any) }

    private mutating func value(_ depth: Int) -> Read {
        if depth > 30 { return .bad }
        let c = next()
        switch c {
        case Self.quote:
            return token().map { .it(text($0)) } ?? .bad
        case Self.begins:
            return object(everything: true, depth: depth + 1).map { .it($0) } ?? .bad
        case Self.opens:
            i += 1
            var out: [Any] = []
            if next() == Self.closes { i += 1; return .it(out) }
            while true {
                switch value(depth + 1) {
                case .bad: return .bad
                case .nothing: out.append(NSNull())
                case .it(let x): out.append(x)
                }
                switch next() {
                case Self.comma: i += 1
                case Self.closes: i += 1; return .it(out)
                default: return .bad
                }
            }
        default:
            let from = i
            var whole = true
            while i < b.count {
                let x = b[i]
                if (48...57).contains(x) || x == UInt8(ascii: "-") { i += 1; continue }
                if x == Self.comma || x == Self.ends || x == Self.closes || x <= 32 { break }
                whole = false; i += 1
            }
            let t = String(decoding: UnsafeBufferPointer(rebasing: b[from..<i]), as: UTF8.self)
            // Whole numbers are as good as their digits.
            if whole, !t.isEmpty { return .it(t) }
            switch t {
            case "null": return .nothing
            case "true": return .it(NSNumber(value: true))
            case "false": return .it(NSNumber(value: false))
            default: return Double(t).map { .it(NSNumber(value: $0)) } ?? .bad
            }
        }
    }

    /// Passes over a value.
    private mutating func skip() -> Bool {
        let c = next()
        if c == Self.quote { return token() != nil }
        if c == Self.begins || c == Self.opens {
            var depth = 0
            while i < b.count {
                let x = b[i]
                if x == Self.quote { guard token() != nil else { return false }; continue }
                i += 1
                if x == Self.begins || x == Self.opens { depth += 1 } else if x == Self.ends || x == Self.closes { depth -= 1; if depth == 0 { return true } }
            }
            return false
        }
        let from = i
        while i < b.count, b[i] != Self.comma, b[i] != Self.ends, b[i] != Self.closes, b[i] > 32 { i += 1 }
        return i > from
    }

    /// Where the letters between two quotes are, and whether some are written with a backslash.
    private mutating func token() -> (from: Int, to: Int, escaped: Bool)? {
        i += 1
        let from = i
        var escaped = false
        while i < b.count {
            let c = b[i]
            if c == Self.quote { i += 1; return (from, i - 1, escaped) }
            if c == Self.slash { escaped = true; i += 1 }
            i += 1
        }
        return nil
    }

    /// The field's name, if it's one of those that are asked for.
    private func name(_ k: (from: Int, to: Int, escaped: Bool)) -> String? {
        let n = k.to - k.from
        for w in wanted where w.bytes.count == n {
            var j = 0
            while j < n, w.bytes[j] == b[k.from + j] { j += 1 }
            if j == n { return w.name }
        }
        return nil
    }

    private mutating func text(_ t: (from: Int, to: Int, escaped: Bool)) -> String {
        if !t.escaped { return String(decoding: UnsafeBufferPointer(rebasing: b[t.from..<t.to]), as: UTF8.self) }
        scratch.removeAll(keepingCapacity: true)
        var k = t.from
        func four(_ at: Int) -> UInt32? {
            guard at + 4 <= t.to else { return nil }
            var n: UInt32 = 0
            for x in b[at..<(at + 4)] {
                switch x {
                case 48...57: n = n << 4 | UInt32(x - 48)
                case 65...70: n = n << 4 | UInt32(x - 55)
                case 97...102: n = n << 4 | UInt32(x - 87)
                default: return nil
                }
            }
            return n
        }
        while k < t.to {
            let c = b[k]
            guard c == Self.slash, k + 1 < t.to else { scratch.append(c); k += 1; continue }
            let e = b[k + 1]
            k += 2
            switch e {
            case UInt8(ascii: "n"): scratch.append(10)
            case UInt8(ascii: "t"): scratch.append(9)
            case UInt8(ascii: "r"): scratch.append(13)
            case UInt8(ascii: "b"): scratch.append(8)
            case UInt8(ascii: "f"): scratch.append(12)
            case UInt8(ascii: "u"):
                guard var n = four(k) else { continue }
                k += 4
                // Two of them make one letter beyond the first 65,536.
                if (0xD800..<0xDC00).contains(n), k + 1 < t.to, b[k] == Self.slash, b[k + 1] == UInt8(ascii: "u"), let low = four(k + 2), (0xDC00..<0xE000).contains(low) {
                    n = 0x10000 + (n - 0xD800) << 10 + (low - 0xDC00)
                    k += 6
                }
                scratch.append(contentsOf: Unicode.UTF8.encode(UnicodeScalar(n) ?? "\u{FFFD}")!)
            default: scratch.append(e)
            }
        }
        return String(decoding: scratch, as: UTF8.self)
    }
}
