import Foundation

/// Lenient read-only view over parsed JSON. Xtream panels mix strings and numbers freely, so every
/// accessor converts where it sensibly can and falls back to a default instead of failing.
struct J {
    let raw: Any?
    /// The same as Swift's own object, when that's known already: finding that out for every field takes long.
    private let object: [String: Any]?
    init(_ raw: Any?) { self.raw = raw; object = nil }
    init(object: [String: Any]) { raw = object; self.object = object }

    static func parse(_ data: Data) throws -> J {
        do {
            return J(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
        } catch {
            throw UserFacingError("The server sent a reply that couldn't be read.")
        }
    }

    static func parse(_ text: String) throws -> J { try parse(Data(text.utf8)) }

    subscript(_ key: String) -> J { J((object ?? raw as? [String: Any])?[key]) }

    subscript(_ i: Int) -> J {
        guard let a = raw as? [Any], i >= 0, i < a.count else { return J(nil) }
        return J(a[i])
    }

    var isObject: Bool { object != nil || raw is [String: Any] }
    var isArray: Bool { raw is [Any] }
    /// Each object in it is made Swift's own once. Otherwise every field that's read makes it again, all of it.
    var array: [J] { (raw as? [Any])?.map { x in (x as? [String: Any]).map { J(object: $0) } ?? J(x) } ?? [] }
    /// What's in a list, also when its items are numbered, {"0": {…}, "2": {…}}, as some panels do.
    var items: [J] {
        guard let o = raw as? [String: Any] else { return array }
        let all = o.compactMap { k, v in Int(k).map { (at: $0, it: v) } }
        return all.count == o.count ? all.sorted { $0.at < $1.at }.map { J($0.it) } : []
    }
    var fields: [(String, J)] {
        guard let o = raw as? [String: Any] else { return [] }
        return o.map { ($0.key, J($0.value)) }
    }

    var str: String {
        switch raw {
        case let s as String: return s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            let d = n.doubleValue
            if d.isFinite, d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
            return n.stringValue
        default: return ""
        }
    }

    func double(_ def: Double = 0) -> Double {
        switch raw {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmed) ?? def
        default: return def
        }
    }

    func int(_ def: Int = 0) -> Int {
        switch raw {
        case let n as NSNumber:
            let d = n.doubleValue
            return d.isFinite && abs(d) < 1e15 ? Int(d) : def
        case let s as String:
            let t = s.trimmed
            if let i = t.whole { return i }
            if let d = Double(t), d.isFinite, abs(d) < 1e15 { return Int(d) }
            return def
        default: return def
        }
    }
}

/// Builds a compact JSON string from a dictionary (used for relay messages and saved identity).
func jsonString(_ dict: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
}
