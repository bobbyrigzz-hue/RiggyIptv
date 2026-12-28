import Foundation

/// A problem the user can act on, with a message that is safe to show (never contains credentials).
struct UserFacingError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func nowMs() -> Int { Int(Date().timeIntervalSince1970 * 1000) }

extension String {
    var trimmed: String {
        // Most text has nothing around it, and its two ends say so.
        if let a = utf8.first, let b = utf8.last, 33...126 ~= a, 33...126 ~= b { return self }
        return trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var isBlank: Bool { trimmed.isEmpty }
    /// A name or a title is one line, with one space at a time and none around it.
    var oneLine: String {
        let s = trimmed
        var before: UInt8 = 0
        for c in s.utf8 {
            if c < 32 || c == 32 && before == 32 { return s.split(whereSeparator: { $0 == " " || $0.isNewline || $0 == "\t" }).joined(separator: " ") }
            before = c
        }
        return s
    }
    func ifBlank(_ other: @autoclosure () -> String) -> String { isBlank ? other() : self }
    func ifEmpty(_ other: @autoclosure () -> String) -> String { isEmpty ? other() : self }

    /// Whether it begins with some plain letters, whatever their case. Only the beginning is looked at.
    func hasPrefixCI(_ p: String) -> Bool {
        var mine = utf8.makeIterator()
        for x in p.utf8 {
            guard let y = mine.next() else { return false }
            if x != y && !((x ^ y) == 0x20 && (97...122).contains(x | 0x20)) { return false }
        }
        return true
    }

    /// Kotlin-style substring helpers: when the delimiter is missing, `missing` (default: the whole string) is returned.
    func before(_ d: String, missing: String? = nil) -> String {
        guard let r = spot(d) else { return missing ?? self }
        return String(self[..<r.lowerBound])
    }
    func after(_ d: String, missing: String? = nil) -> String {
        guard let r = spot(d) else { return missing ?? self }
        return String(self[r.upperBound...])
    }
    func beforeLast(_ d: String, missing: String? = nil) -> String {
        guard let r = spot(d, last: true) else { return missing ?? self }
        return String(self[..<r.lowerBound])
    }
    func afterLast(_ d: String, missing: String? = nil) -> String {
        guard let r = spot(d, last: true) else { return missing ?? self }
        return String(self[r.upperBound...])
    }
    /// Where a sign is. By the byte, because a playlist's lines are asked for a great many of them.
    private func spot(_ d: String, last: Bool = false) -> Range<String.Index>? {
        guard d.utf8.count == 1, let c = d.utf8.first else { return range(of: d, options: last ? .backwards : []) }
        guard let i = last ? utf8.lastIndex(of: c) : utf8.firstIndex(of: c) else { return nil }
        return i..<utf8.index(after: i)
    }
    func trimEnd(_ chars: String) -> String {
        var s = Substring(self)
        while let c = s.last, chars.contains(c) { s = s.dropLast() }
        return String(s)
    }
    func trimStart(_ chars: String) -> String {
        var s = Substring(self)
        while let c = s.first, chars.contains(c) { s = s.dropFirst() }
        return String(s)
    }
    func trimBoth(_ chars: String) -> String { trimStart(chars).trimEnd(chars) }
    func take(_ n: Int) -> String { String(prefix(n)) }
}

extension StringProtocol {
    /// The whole number that's written there, as long as it's one that can be reckoned with. A sum that's too large stops an app,
    /// and there are providers with "9223372036854775807" for something that has no end.
    var whole: Int? { Int(self).flatMap { $0.magnitude < 1_000_000_000_000_000 ? $0 : nil } }
}

/// Small regex helper on top of NSRegularExpression. Unmatched groups come back as "".
struct Rx {
    let re: NSRegularExpression
    init(_ pattern: String, caseInsensitive: Bool = false) {
        re = try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private func groups(_ m: NSTextCheckingResult, in s: String) -> [String] {
        (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: s) else { return "" }
            return String(s[rr])
        }
    }

    func first(_ s: String) -> [String]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return groups(m, in: s)
    }

    func all(_ s: String) -> [[String]] {
        re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { groups($0, in: s) }
    }

    func replace(_ s: String, with template: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// Replaces each match using a closure that receives the match groups.
    func replace(_ s: String, _ transform: ([String]) -> String) -> String {
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += transform(groups(m, in: s))
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}

/// Encodes like Java's URLEncoder (spaces as '+'), which Xtream panels expect in query strings and paths.
func formEncode(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._*")
    let ascii = CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127))
    allowed = allowed.intersection(ascii)
    let pct = s.addingPercentEncoding(withAllowedCharacters: allowed.union(CharacterSet(charactersIn: " "))) ?? s
    return pct.replacingOccurrences(of: " ", with: "+")
}

func formDecode(_ s: String) -> String {
    s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? s
}

/// Groups in first-seen order, which matches the provider's own ordering.
func orderedGroups<S: Sequence>(_ groups: S) -> [String] where S.Element == String {
    var seen = Set<String>()
    var out: [String] = []
    for g in groups where seen.insert(g).inserted { out.append(g) }
    return out
}

/// Some panels list a thing once for every category that it's in: that's one thing, in all of them. The first of them
/// keeps its place in the list.
func once<T: Shelved>(_ items: [T]) -> [T] {
    var at: [String: Int] = [:], out: [T] = []
    at.reserveCapacity(items.count); out.reserveCapacity(items.count)
    for x in items {
        guard let i = at[x.ref.id] else { at[x.ref.id] = out.count; out.append(x); continue }
        let more = x.groups.filter { !out[i].isIn($0) }
        if !more.isEmpty { out[i].also += more }
    }
    return out
}

/// The categories that have something in them, in the provider's order; then any that it didn't list itself.
func filled<T: Shelved>(_ cats: [XtreamCategory], _ items: [T]) -> [String] {
    var used = Set<String>()
    for x in items { used.insert(x.group); for g in x.also { used.insert(g) } }
    return orderedGroups(cats.map(\.name).filter(used.contains) + items.map(\.group))
}

extension Array {
    func distinctBy<K: Hashable>(_ key: (Element) -> K) -> [Element] {
        var seen = Set<K>()
        return filter { seen.insert(key($0)).inserted }
    }
}

extension Data {
    var hex: String {
        func digit(_ n: UInt8) -> UInt8 { n < 10 ? 48 + n : 87 + n }
        var out: [UInt8] = []
        out.reserveCapacity(count * 2)
        for x in self { out.append(digit(x >> 4)); out.append(digit(x & 15)) }
        return String(decoding: out, as: UTF8.self)
    }
}

/// URL-safe base64 without padding, and a decoder that accepts both alphabets with or without padding.
enum Base64Url {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ input: String) -> Data? {
        var s = input.trimmed
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        s = s.trimEnd("=")
        if s.isEmpty || s.count % 4 == 1 { return nil }
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}

/// Thread-safe one-way flag, used to stop long parsing work when the user moves on.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}
