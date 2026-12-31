import Foundation

struct XtreamAuth {
    var status: String
    var expiresAt: Int
    var maxConnections: Int
    var activeConnections: Int
    var allowedFormats: [String]
    /// The provider's time zone (server_info.timezone), used to build catch-up URLs.
    var serverTimezone: String = ""
}

struct XtreamLink { var server: String; var username: String; var password: String }

struct XtreamAccount {
    let base: String
    let username: String
    let password: String

    init(server: String, username: String, password: String) {
        base = XtreamUrls.normalizeServer(server)
        self.username = username
        self.password = password
    }

    private var u: String { formEncode(username) }
    private var p: String { formEncode(password) }

    func apiUrl(_ action: String? = nil, extra: String = "") -> String {
        "\(base)/player_api.php?username=\(u)&password=\(p)" + (action.map { "&action=\($0)" } ?? "") + extra
    }

    func liveUrl(_ id: String, ext: String) -> String { "\(base)/live/\(u)/\(p)/\(id).\(ext.ifBlank("ts"))" }
    func movieUrl(_ id: String, ext: String) -> String { "\(base)/movie/\(u)/\(p)/\(id).\(ext.ifBlank("mp4"))" }
    func episodeUrl(_ id: String, ext: String) -> String { "\(base)/series/\(u)/\(p)/\(id).\(ext.ifBlank("mp4"))" }
    func xmltvUrl() -> String { "\(base)/xmltv.php?username=\(u)&password=\(p)" }

    /// Catch-up stream: `start` is "yyyy-MM-dd:HH-mm" in the provider's time zone.
    func timeshiftUrl(_ streamId: String, start: String, minutes: Int, ext: String = "ts") -> String {
        "\(base)/timeshift/\(u)/\(p)/\(minutes)/\(start)/\(streamId).\(ext)"
    }

    /// Older panels' catch-up address.
    func timeshiftPhpUrl(_ streamId: String, start: String, minutes: Int) -> String {
        "\(base)/streaming/timeshift.php?username=\(u)&password=\(p)&stream=\(streamId)&start=\(start)&duration=\(minutes)"
    }
}

enum XtreamUrls {
    /// Removes trailing slashes and API paths people often paste by mistake. Keeps the scheme and port.
    static func normalizeServer(_ input: String) -> String {
        var s = input.trimmed
        for suffix in ["/player_api.php", "/get.php", "/xmltv.php", "/panel_api.php"] {
            if let r = s.range(of: suffix, options: .caseInsensitive) { s = String(s[..<r.lowerBound]) }
        }
        return tidyScheme(s.before("?").trimEnd("/"))
    }

    /// "Http://…" (keyboards like a capital first letter) works for web requests, but the players only know "http://…".
    static func tidyScheme(_ url: String) -> String {
        guard let r = url.range(of: "://") else { return url }
        return url[..<r.lowerBound].lowercased() + url[r.lowerBound...]
    }

    static func hasScheme(_ s: String) -> Bool {
        let t = s.trimmed
        return t.hasPrefixCI("http://") || t.hasPrefixCI("https://")
    }

    /// Recognises an Xtream "get.php?username=..&password=.." M3U link so it can be added as Xtream instead.
    static func parseGetPhpLink(_ url: String) -> XtreamLink? {
        let t = url.trimmed
        guard hasScheme(t), let r = t.range(of: "/get.php", options: .caseInsensitive) else { return nil }
        let query = t.after("?", missing: "")
        var params: [String: String] = [:]
        for part in query.split(separator: "&") {
            let p = String(part)
            let k = p.before("=", missing: "")
            if !k.isEmpty { params[k.lowercased()] = formDecode(p.after("=")) }
        }
        let user = params["username"] ?? ""
        let pass = params["password"] ?? ""
        if user.isBlank || pass.isBlank { return nil }
        return XtreamLink(server: String(t[..<r.lowerBound]), username: user, password: pass)
    }

    static func chooseLiveExt(_ setting: LiveFormat, allowed: [String]) -> String {
        switch setting {
        case .ts: return "ts"
        case .hls: return "m3u8"
        case .auto:
            let a = allowed.map { $0.lowercased() }
            if a.isEmpty || a.contains("ts") { return "ts" }
            if a.contains("m3u8") { return "m3u8" }
            return a[0]
        }
    }
}

struct XtreamCategory { let id: String, name: String }

enum XtreamParser {
    static let notXtream = "The server didn't answer like an Xtream Codes server. Check the server address, including the port (for example http://example.com:8080)."

    static func parseAuth(_ v: J, now: Int = nowMs()) throws -> XtreamAuth {
        let info = v["user_info"]
        guard info.isObject else { throw UserFacingError(notXtream) }
        if info["auth"].int(0) != 1 { throw UserFacingError("Login refused. Check the username and password from your provider.") }
        let status = info["status"].str
        let expSecs = info["exp_date"].int(0)
        let expiresAt = expSecs > 0 ? expSecs * 1000 : 0
        if status.caseInsensitiveCompare("Expired") == .orderedSame || (expiresAt > 0 && expiresAt < now) {
            let when = expiresAt > 0 ? " (\(formatDate(expiresAt)))" : ""
            throw UserFacingError("This provider account has expired\(when). Contact your provider to renew it.")
        }
        if ["banned", "disabled"].contains(status.lowercased()) {
            throw UserFacingError("Your provider has disabled this account (\(status)).")
        }
        return XtreamAuth(
            status: status.ifBlank("Active"),
            expiresAt: expiresAt,
            maxConnections: info["max_connections"].int(0),
            activeConnections: info["active_cons"].int(0),
            allowedFormats: info["allowed_output_formats"].array.map { $0.str }.filter { !$0.isBlank },
            serverTimezone: v["server_info"]["timezone"].str
        )
    }

    /// Everything there is, when only one category was asked for: this panel doesn't know the question.
    static func isEverything(_ got: Int, of all: Int) -> Bool { all > 0 && got >= (all > 50 ? all * 8 / 10 : all) }

    /// What to say about when an account runs out; nothing as long as that's more than a week away.
    static func ending(_ expiresAt: Int, now: Int = nowMs(), calendar: Calendar = .current, locale: Locale = .current) -> String? {
        if expiresAt <= 0 || expiresAt - now > 7 * 86_400_000 { return nil }
        let end = Date(timeIntervalSince1970: Double(expiresAt) / 1000), today = Date(timeIntervalSince1970: Double(now) / 1000)
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = locale; f.dateFormat = "d MMMM"
        let day = f.string(from: end)
        if expiresAt <= now { return "Your subscription ended on \(day). Your provider can renew it." }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: end)).day ?? 0
        return "Your subscription ends " + (days == 0 ? "today." : days == 1 ? "tomorrow." : "in \(days) days, on \(day).")
    }

    /// The categories, in the provider's own order.
    static func parseCategories(_ v: J) -> [XtreamCategory] {
        v.items.compactMap { c in
            let id = c["category_id"].str
            return id.isEmpty ? nil : XtreamCategory(id: id, name: c["category_name"].str.ifBlank("Other"))
        }
    }

    /// The categories something is in, its first one first. Panels give one number, a list of them beside it, or a list
    /// where the number should be.
    private static func categoriesOf(_ item: J, _ cats: [String: String], _ fallback: String) -> (String, [String]) {
        let first = cats[item["category_id"].str], more = numbers(item["category_ids"])
        if let first, more.count < 2 { return (first, []) }
        var out: [String] = first.map { [$0] } ?? []
        for id in (first == nil ? numbers(item["category_id"]) : []) + more { if let g = cats[id], !out.contains(g) { out.append(g) } }
        return (out.first ?? fallback, Array(out.dropFirst()))
    }

    /// [12, 340], "[12,340]" or 12.
    private static func numbers(_ v: J) -> [String] {
        if v.isArray { return v.array.map(\.str) }
        if v.isObject { return v.fields.map(\.1.str) }
        return v.str.split(whereSeparator: { "[], \"".contains($0) }).map(String.init)
    }

    /// Everything that's read of a channel, a film or a series in a provider's list.
    static let listed = ["stream_id", "series_id", "num", "name", "category_id", "category_ids", "stream_icon", "cover", "epg_channel_id", "tv_archive", "tv_archive_duration",
                         "container_extension", "rating", "year", "releaseDate", "release_date", "plot", "added", "last_modified"]

    static func parseLive(_ item: J, playlistId: String, cats: [String: String], ext: String) -> Channel? {
        let id = item["stream_id"].str
        if id.isBlank { return nil }
        let archive = item["tv_archive"].int(0) == 1
        let dur = item["tv_archive_duration"].int(0)
        let (group, also) = categoriesOf(item, cats, "Live TV")
        return Channel(
            ref: MediaRef(playlistId: playlistId, kind: .live, id: id, ext: ext),
            name: item["name"].str.oneLine.ifEmpty("Channel \(id)"),
            group: group,
            logo: item["stream_icon"].str,
            epgId: item["epg_channel_id"].str,
            number: item["num"].int(0),
            catchupDays: archive ? (dur <= 0 ? 3 : min(dur, Catchup.mostDays)) : 0,
            catchupType: archive ? "xc" : "",
            also: also
        )
    }

    static func parseMovie(_ item: J, playlistId: String, cats: [String: String]) -> Movie? {
        let id = item["stream_id"].str
        if id.isBlank { return nil }
        let name = item["name"].str.oneLine.ifEmpty("Movie \(id)")
        let (group, also) = categoriesOf(item, cats, "Movies")
        return Movie(
            ref: MediaRef(playlistId: playlistId, kind: .movie, id: id, ext: item["container_extension"].str.ifBlank("mp4")),
            name: name,
            group: group,
            poster: item["stream_icon"].str,
            rating: ratingOf(item["rating"]),
            year: item["year"].str.ifBlank(M3uParser.yearOf(name)),
            plot: item["plot"].str,
            added: item["added"].int(0),
            also: also
        )
    }

    static func parseSeries(_ item: J, playlistId: String, cats: [String: String]) -> Series? {
        let id = item["series_id"].str
        if id.isBlank { return nil }
        let release = item["releaseDate"].str.ifBlank(item["release_date"].str)
        let y = release.take(4)
        let (group, also) = categoriesOf(item, cats, "Series")
        return Series(
            ref: MediaRef(playlistId: playlistId, kind: .series, id: id),
            name: item["name"].str.oneLine.ifEmpty("Series \(id)"),
            group: group,
            poster: item["cover"].str,
            rating: ratingOf(item["rating"]),
            year: (y.count == 4 && y.allSatisfy(\.isNumber)) ? y : "",
            plot: item["plot"].str,
            added: item["last_modified"].int(0),
            also: also
        )
    }

    private static func ratingOf(_ v: J) -> String {
        let d = v.double(0)
        guard d > 0 else { return "" }
        guard d < 1e6 else { return String(format: "%.1f", d) }
        // "7.4", and "7" for a whole one.
        let t = Int((d * 10).rounded())
        return d == d.rounded() ? String(t / 10) : "\(t / 10).\(t % 10)"
    }

    /// Parses get_series_info. Panels return episodes as {"1":[...]}, as [[...],[...]] or as a flat list.
    static func parseSeriesInfo(_ v: J, playlistId: String) -> [Season] {
        var seasonNames: [Int: String] = [:]
        for s in v["seasons"].array {
            let n = s["season_number"].int(-1)
            let name = s["name"].str
            if n >= 0 && !name.isBlank { seasonNames[n] = name }
        }
        var episodes: [Episode] = []
        func add(_ e: J, _ hint: Int) {
            let id = e["id"].str
            if id.isBlank { return }
            let info = e["info"]
            var season = e["season"].int(hint)
            if season <= 0 && hint > 0 { season = hint }
            let num = e["episode_num"].int(0)
            var secs = info["duration_secs"].int(0)
            if secs <= 0 { secs = parseDuration(info["duration"].str) }
            episodes.append(Episode(
                ref: MediaRef(playlistId: playlistId, kind: .episode, id: id, ext: e["container_extension"].str.ifBlank("mp4")),
                title: e["title"].str.oneLine.ifEmpty("Episode \(num)"),
                season: season,
                number: num,
                plot: info["plot"].str,
                image: info["movie_image"].str.ifBlank(info["cover_big"].str),
                durationSecs: secs,
                bytes: Weight.said(info)
            ))
        }
        let eps = v["episodes"]
        if eps.isObject {
            for (k, list) in eps.fields { for e in list.array { add(e, k.whole ?? 0) } }
        } else if eps.isArray {
            for (i, x) in eps.array.enumerated() {
                if x.isArray { for e in x.array { add(e, i + 1) } } else { add(x, 0) }
            }
        }
        let grouped = Dictionary(grouping: episodes.distinctBy { $0.ref.key }, by: { $0.season })
        return grouped.keys.sorted().map { n in
            Season(number: n, name: seasonNames[n] ?? (n == 0 ? "Specials" : "Season \(n)"),
                   episodes: (grouped[n] ?? []).sorted { $0.number < $1.number })
        }
    }

    /// Parses get_simple_data_table: past and future programmes for one channel, with recording flags.
    static func parseEpgTable(_ v: J, channelId: String) -> [Programme] {
        let list: [Programme] = v["epg_listings"].array.compactMap { e in
            let start = e["start_timestamp"].int(0) * 1000
            let stop = e["stop_timestamp"].int(0) * 1000
            if start <= 0 || stop <= start { return nil }
            return Programme(
                channelId: channelId, start: start, stop: stop,
                title: Base64Text.decodeIfEncoded(e["title"].str).oneLine.ifEmpty("Programme"),
                description: Base64Text.decodeIfEncoded(e["description"].str).trimmed,
                hasArchive: e["has_archive"].int(0) == 1,
                serverStart: Catchup.xtreamStartFromServer(e["start"].str)
            )
        }
        return list.distinctBy { $0.start }.sorted { $0.start < $1.start }
    }

    static func parseDuration(_ s: String) -> Int {
        let parts = s.trimmed.split(separator: ":").compactMap { $0.whole.map { max(0, min($0, 1_000_000)) } }
        switch parts.count {
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        case 2: return parts[0] * 60 + parts[1]
        default: return 0
        }
    }

    static func formatDate(_ ms: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
}
