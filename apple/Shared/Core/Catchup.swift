import Foundation

/// Catch-up (timeshift) rules and URL building for Xtream Codes and M3U playlists.
enum Catchup {
    static let dayMs = 86_400_000
    /// The provider says how many days it keeps. This is only there for nonsense.
    static let mostDays = 90

    /// A day the provider has recordings of but no programmes for, in hours. `from` is when the day begins; only what is
    /// kept and has been is in it, the last first.
    static func hours(channelId: String, from: Int, days: Int, now: Int) -> [Programme] {
        let hour = 3_600_000, oldest = now - days * dayMs
        return (0..<24).reversed().map { from + $0 * hour }.filter { $0 + hour <= now && $0 >= oldest }
            .map { Programme(channelId: channelId, start: $0, stop: $0 + hour, title: "Recording") }
    }

    private static let xtreamLiveRx = Rx("^(https?://[^/]+(?:/[^/]+)*?)/(?:live/)?([^/]+)/([^/]+)/(\\d+)(?:\\.\\w+)?(\\?.*)?$")
    private static let placeholderRx = Rx("\\$?\\{([A-Za-z]+)(?::(\\d+))?\\}")

    /// Whether something is written like the pattern: digits for its noughts, a space or a T for its space.
    private static func written(_ t: [UInt8], as pattern: String) -> Bool {
        guard t.count == pattern.utf8.count else { return false }
        for (a, c) in zip(t, pattern.utf8) {
            switch c {
            case 48: if a < 48 || a > 57 { return false }
            case 32: if a != 32 && a != 84 { return false }
            default: if a != c { return false }
            }
        }
        return true
    }
    private static func written(_ s: String, as pattern: String) -> Bool { written(Array(s.utf8), as: pattern) }

    /// "2024-01-01 20:00:00" (provider clock) -> "2024-01-01:20-00". Returns "" if unrecognised.
    static func xtreamStartFromServer(_ s: String) -> String {
        let t = Array(s.trimmed.utf8.prefix(16))
        guard written(t, as: "0000-00-00 00:00") else { return "" }
        func part(_ r: Range<Int>) -> String { String(decoding: t[r], as: UTF8.self) }
        return "\(part(0..<10)):\(part(11..<13))-\(part(14..<16))"
    }

    private static func format(_ ms: Int, _ pattern: String, _ tz: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = pattern
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    /// Formats a time for an Xtream timeshift URL in the provider's time zone (device zone if unknown).
    static func xtreamStart(for ms: Int, timeZoneId: String) -> String {
        let tz = timeZoneId.isBlank ? TimeZone.current : (TimeZone(identifier: timeZoneId) ?? TimeZone.current)
        return format(ms, "yyyy-MM-dd:HH-mm", tz)
    }

    static func durationMinutes(_ p: Programme) -> Int { max(1, (p.stop - p.start + 59_999) / 60_000) }

    // MARK: skipping inside a recording
    // Providers send recordings without byte positions, so skipping asks for the recording again from a
    // later minute. A recording's id is "<stream>|<start>|<minutes>[|<start in the provider's zone>]" for
    // Xtream, and "<stream>|<start ms>|<stop ms>" for M3U playlists.

    /// Length of the recording a catch-up id stands for, in ms (0 = unknown).
    static func lengthMs(id: String, m3u: Bool) -> Int {
        let parts = id.components(separatedBy: "|")
        if m3u {
            guard parts.count >= 3, let a = parts[parts.count - 2].whole, let b = parts[parts.count - 1].whole, b > a else { return 0 }
            return b - a
        }
        return parts.count >= 3 ? max(0, min(parts[2].whole ?? 0, 100_000)) * 60_000 : 0
    }

    /// Those of a recording's addresses that it can be downloaded from: they send it as one piece, and it ends when it's over. (A list of
    /// little parts can't be saved like that, and some servers go on with what's on now.)
    static func whole(_ urls: [String]) -> [String] {
        let all = urls.filter { XtreamUrls.hasScheme($0) && !$0.lowercased().contains(".m3u8") }
        return all.filter { $0.contains("/timeshift/") } + all.filter { $0.lowercased().contains("/timeshift.php") }
    }

    /// "2024-01-01:20-00" moved on by some minutes (the provider's own clock, so no time zones).
    static func moveStart(_ s: String, minutes: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd:HH-mm"
        guard written(s, as: "0000-00-00:00-00"), let d = f.date(from: s) else { return s }
        return f.string(from: d.addingTimeInterval(Double(minutes) * 60))
    }

    /// The Xtream id for the same recording from `minutes` later.
    static func later(id: String, minutes: Int) -> String {
        var parts = id.components(separatedBy: "|")
        guard minutes > 0, parts.count >= 3, let total = parts[2].whole else { return id }
        parts[1] = moveStart(parts[1], minutes: minutes)
        parts[2] = String(max(1, total - minutes))
        if parts.count > 3 { parts[3] = moveStart(parts[3], minutes: minutes) }
        return parts.joined(separator: "|")
    }

    /// Whether `p` can be watched on a channel keeping `days` of catch-up.
    static func isWatchable(_ p: Programme, days: Int, now: Int, trustArchiveFlag: Bool) -> Bool {
        if days <= 0 || p.start > now { return false }
        if p.start < now - days * dayMs { return false }
        if trustArchiveFlag && p.stop <= now { return p.hasArchive }
        return true
    }

    /// Builds an M3U catch-up URL from the channel URL and its catchup / catchup-source attributes.
    static func m3uUrl(channelUrl: String, type: String, source: String, start: Int, stop: Int, now: Int) -> String {
        let t = type.trimmed.lowercased()
        let startSec = start / 1000, stopSec = stop / 1000, nowSec = now / 1000
        let durSec = max(60, stopSec - startSec)
        let utc = TimeZone(identifier: "UTC")!

        func fill(_ template: String) -> String {
            placeholderRx.replace(template) { g in
                let div = max(1, g[2].whole ?? 1)
                switch g[1] {
                case "utc", "start": return String(startSec)
                case "utcend", "end": return String(stopSec)
                case "lutc", "now", "timestamp": return String(nowSec)
                case "duration": return String(durSec / div)
                case "offset": return String((nowSec - startSec) / div)
                case "Y": return format(start, "yyyy", utc)
                case "m": return format(start, "MM", utc)
                case "d": return format(start, "dd", utc)
                case "H": return format(start, "HH", utc)
                case "M": return format(start, "mm", utc)
                case "S": return format(start, "ss", utc)
                default: return g[0]
                }
            }
        }

        if t == "xc", let m = xtreamLiveRx.first(channelUrl) {
            let startStr = format(start, "yyyy-MM-dd:HH-mm", utc)
            return "\(m[1])/timeshift/\(m[2])/\(m[3])/\((durSec + 59) / 60)/\(startStr)/\(m[4]).ts"
        }
        if ["flussonic", "flussonic-hls", "flussonic-ts", "fs"].contains(t) {
            let base = channelUrl.before("?")
            let q = channelUrl.after("?", missing: "")
            let query = q.isEmpty ? "" : "?\(q)"
            let dir = base.beforeLast("/")
            let file = base.afterLast("/")
            if file.hasSuffix(".m3u8") {
                let stem = String(file.dropLast(5)).ifBlank("index")
                return "\(dir)/\(stem)-\(startSec)-\(durSec).m3u8\(query)"
            }
            return "\(dir)/timeshift_abs-\(startSec).ts\(query)"
        }
        if !source.isBlank {
            let filled = fill(source)
            return (t == "append" || !XtreamUrls.hasScheme(filled)) ? channelUrl + filled : filled
        }
        let sep = channelUrl.contains("?") ? "&" : "?"
        return "\(channelUrl)\(sep)utc=\(startSec)&lutc=\(nowSec)"
    }
}

/// Xtream sends programme titles and descriptions base64-encoded; some panels send plain text.
enum Base64Text {
    static func decodeIfEncoded(_ s: String) -> String {
        if s.isBlank || s.trimmed.contains(" ") { return s }
        guard let data = Base64Url.decode(s), let text = String(data: data, encoding: .utf8), !text.isEmpty else { return s }
        if text.unicodeScalars.contains(where: { $0.value < 32 && $0 != "\n" && $0 != "\r" && $0 != "\t" }) { return s }
        return text
    }
}
