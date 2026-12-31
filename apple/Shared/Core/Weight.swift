import Foundation

/// How big a film or an episode is, before any of it is fetched.
enum Weight {
    /// From what the provider says about it: how much of it there is each second, and how long it takes. In bytes, 0 if it doesn't say or
    /// says what can't be.
    static func said(_ info: J) -> Int64 {
        let secs = info["duration_secs"].int(0) > 0 ? info["duration_secs"].int(0) : XtreamParser.parseDuration(info["duration"].str)
        guard secs >= 60, secs < 100_000 else { return 0 }
        // The whole in thousands of bits a second; some panels say it in bits.
        var whole = max(0, info["bitrate"].int(0))
        if whole > 300_000 { whole /= 1000 }
        // The picture and the sound by themselves, as FFmpeg found them.
        let picture = part(info["video"]), sound = part(info["audio"])
        // (There are panels that give the sound's in place of the whole.)
        if picture > 0, whole * 100 < picture * 97 { whole = picture + sound }
        guard whole >= 150, whole <= 200_000 else { return 0 }
        return Int64(whole) * 125 * Int64(secs)
    }

    /// Thousands of bits a second of one stream: said outright, or noted in a Matroska file ("BPS-eng").
    private static func part(_ v: J) -> Int {
        let said = v["bit_rate"].int(0)
        if said > 0 { return min(said, 1_000_000_000) / 1000 }
        let noted = v["tags"].fields.first { $0.0 == "BPS" || $0.0.hasPrefix("BPS-") }?.1.int(0) ?? 0
        return max(0, min(noted, 1_000_000_000)) / 1000
    }

    /// "3.5 GB", "14 GB", "850 MB"; nothing for nothing.
    static func words(_ bytes: Int64) -> String {
        let m = Double(bytes) / 1e6
        if m < 1 { return "" }
        if m < 9.95 { return "\(Int(m.rounded())) MB" }
        if m < 995 { return "\(Int((m / 10).rounded()) * 10) MB" }
        let t = Int((m / 100).rounded())
        return t >= 100 ? "\(Int((m / 1000).rounded())) GB" : t % 10 == 0 ? "\(t / 10) GB" : "\(t / 10).\(t % 10) GB"
    }

    /// Several together. If it isn't known of all of them, the others are taken to be as large as these are on average; 0 if it's known of
    /// less than half.
    static func together(_ all: [Int64]) -> Int64 {
        let known = all.filter { $0 > 0 }
        guard !known.isEmpty, known.count * 2 >= all.count else { return 0 }
        let sum = known.reduce(0, +)
        return known.count == all.count ? sum : sum / Int64(known.count) * Int64(all.count)
    }
}
