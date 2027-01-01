import Foundation

/// When Apple's own question for stars may be asked. Only right after something was watched for a while without a hitch, by someone who has
/// done that on several days by now; once for a version at the most, and never soon after the last time.
struct Praise: Codable, Equatable {
    /// The last few days on which all went well (counted since 1970).
    var days: [Int] = []
    /// For how many minutes that was, all together.
    var minutes = 0
    /// The version it was asked for last, and when.
    var asked = "", at = 0

    init() {}
    init(_ kept: Data) { self = (try? JSONDecoder().decode(Praise.self, from: kept)) ?? Praise() }
    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// Something was watched, and closed. False if this isn't the moment: it was short, or it didn't go well. Then it begins anew with the days.
    mutating func watched(minutes m: Int, stops: Int, failed: Bool, day: Int) -> Bool {
        if failed || stops > max(1, m / 15) { days = []; minutes = 0; return false }
        guard m >= 5 else { return false }
        if days.last != day { days = (days + [day]).suffix(5) }
        minutes += m
        return true
    }

    /// `version`: what comes after the second point doesn't count.
    func mayAsk(version: String, now: Int) -> Bool {
        days.count >= 3 && minutes >= 45 && asked != Self.short(version) && (at == 0 || now - at > 120 * 86_400_000)
    }
    mutating func ask(version: String, now: Int) { asked = Self.short(version); at = now }

    static func short(_ v: String) -> String { v.split(separator: ".").prefix(2).joined(separator: ".") }
}
