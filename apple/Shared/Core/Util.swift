import Foundation

/// A problem the user can act on, with a message that is safe to show (never contains credentials).
struct UserFacingError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func nowMs() -> Int { Int(Date().timeIntervalSince1970 * 1000) }

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
    func ifBlank(_ other: @autoclosure () -> String) -> String { isBlank ? other() : self }
    func ifEmpty(_ other: @autoclosure () -> String) -> String { isEmpty ? other() : self }

    func hasPrefixCI(_ p: String) -> Bool { lowercased().hasPrefix(p.lowercased()) }

    /// Kotlin-style substring helpers: when the delimiter is missing, `missing` (default: the whole string) is returned.
    func before(_ d: String, missing: String? = nil) -> String {
        guard let r = range(of: d) else { return missing ?? self }
        return String(self[..<r.lowerBound])
    }
    func after(_ d: String, missing: String? = nil) -> String {
        guard let r = range(of: d) else { return missing ?? self }
        return String(self[r.upperBound...])
    }
    func beforeLast(_ d: String, missing: String? = nil) -> String {
        guard let r = range(of: d, options: .backwards) else { return missing ?? self }
        return String(self[..<r.lowerBound])
    }
    func afterLast(_ d: String, missing: String? = nil) -> String {
        guard let r = range(of: d, options: .backwards) else { return missing ?? self }
        return String(self[r.upperBound...])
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
    var hex: String { map { String(format: "%02x", $0) }.joined() }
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
