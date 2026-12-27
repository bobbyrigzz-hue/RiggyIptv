import Foundation

struct M3uEntry {
    var name: String
    var url: String
    var group: String = ""
    var logo: String = ""
    var tvgId: String = ""
    var tvgName: String = ""
    var userAgent: String = ""
    var referrer: String = ""
    var catchupType: String = ""
    var catchupDays: Int = 0
    var catchupSource: String = ""
}

struct M3uResult { var entries: [M3uEntry]; var epgUrl: String }

/// Everything an M3U playlist contains, split into live channels, movies and series.
struct M3uLibrary {
    var live: LiveLibrary
    var movies: VodLibrary
    var series: SeriesLibrary
    var seasons: [String: [Season]]
    var epgUrl: String
}

enum M3uParser {
    private static let episodeRx = Rx("^(.*?)[\\s._\\-|:]*[Ss](\\d{1,2})[\\s._\\-]*[Ee](\\d{1,3})\\b(.*)$")
    private static let yearRx = Rx("\\((19|20)\\d{2}\\)")
    private static let vodExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "webm", "m4v", "wmv", "flv"]

    static func parse(_ text: String) -> M3uResult {
        var out: [M3uEntry] = []
        var epgUrl = ""
        var pending: M3uEntry?
        var extGroup = "", ua = "", ref = ""
        var defType = "", defDays = 0, defSource = ""
        var first = true

        // By the byte: a playlist can have hundreds of thousands of lines.
        for raw in text.utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            var line = String(Substring(raw))
            if first { line = line.trimStart("\u{FEFF}"); first = false }
            line = line.trimmed
            if line.isEmpty { continue }
            if line.hasPrefixCI("#EXTM3U") {
                let a = attributes(line)
                let tvg = a["url-tvg"] ?? a["x-tvg-url"] ?? a["tvg-url"] ?? ""
                if epgUrl.isEmpty && !tvg.isBlank { epgUrl = tvg.before(",").trimmed }
                defType = a["catchup"] ?? a["catchup-type"] ?? ""
                defDays = Int(a["catchup-days"] ?? a["timeshift"] ?? "") ?? 0
                defSource = a["catchup-source"] ?? ""
            } else if line.hasPrefixCI("#EXTINF") {
                let sep = separatorIndex(line)
                let head = sep.map { String(line[..<$0]) } ?? line
                let title = sep.map { String(line[line.index(after: $0)...]).trimmed } ?? ""
                let a = attributes(head)
                let tvgName = a["tvg-name"] ?? ""
                let cType = (a["catchup"] ?? a["catchup-type"] ?? "").ifBlank(defType)
                var cDays = Int(a["catchup-days"] ?? a["timeshift"] ?? a["tvg-rec"] ?? "") ?? defDays
                if cDays <= 0 && !cType.isBlank { cDays = 7 }
                pending = M3uEntry(
                    name: title.ifBlank(tvgName).ifBlank("Channel"),
                    url: "",
                    group: a["group-title"] ?? "",
                    logo: a["tvg-logo"] ?? a["logo"] ?? "",
                    tvgId: a["tvg-id"] ?? "",
                    tvgName: tvgName,
                    catchupType: cDays > 0 ? cType.ifBlank("shift") : "",
                    catchupDays: max(0, min(cDays, Catchup.mostDays)),
                    catchupSource: (a["catchup-source"] ?? "").ifBlank(defSource)
                )
                extGroup = ""; ua = ""; ref = ""
            } else if line.hasPrefixCI("#EXTGRP:") {
                extGroup = line.after(":").trimmed
            } else if line.hasPrefixCI("#EXTVLCOPT:") {
                let opt = line.after(":")
                let key = opt.before("=").trimmed.lowercased()
                let value = opt.after("=", missing: "").trimmed
                if key == "http-user-agent" { ua = value }
                if key == "http-referrer" || key == "http-referer" { ref = value }
            } else if line.hasPrefix("#") {
                continue
            } else if pending == nil && !isAddress(line) {
                // The lines of a web page, which is what an address gives when a login has run out, are no channels.
                continue
            } else {
                let (url, pipeUa, pipeRef) = splitPipeHeaders(line)
                var e = pending ?? M3uEntry(name: nameFromUrl(url), url: "")
                e.url = url
                e.group = e.group.ifBlank(extGroup)
                e.userAgent = pipeUa.ifBlank(ua)
                e.referrer = pipeRef.ifBlank(ref)
                out.append(e)
                pending = nil; extGroup = ""; ua = ""; ref = ""
            }
        }
        return M3uResult(entries: out, epgUrl: epgUrl)
    }

    /// "http://…", "udp://@…".
    private static func isAddress(_ line: String) -> Bool {
        let b = line.utf8
        guard let i = b.firstIndex(of: UInt8(ascii: ":")), (2...12).contains(b.distance(from: b.startIndex, to: i)), b[i...].starts(with: "://".utf8) else { return false }
        return b[..<i].allSatisfy { (97...122).contains($0 | 0x20) || (48...57).contains($0) || $0 == 43 || $0 == 45 || $0 == 46 }
    }

    /// Index of the comma separating EXTINF attributes from the title, ignoring commas inside quotes.
    static func separatorIndex(_ line: String) -> String.Index? {
        var inQuotes = false
        return line.utf8.firstIndex { c in
            if c == UInt8(ascii: "\"") { inQuotes.toggle() }
            return c == UInt8(ascii: ",") && !inQuotes
        }
    }

    /// Every key="value" in a line.
    static func attributes(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        let u = Array(text.utf8), quote = UInt8(ascii: "\"")
        func ofKey(_ c: UInt8) -> Bool { (97...122).contains(c | 0x20) || (48...57).contains(c) || c == UInt8(ascii: "-") || c == UInt8(ascii: "_") }
        var from = 0, i = 0
        while i + 1 < u.count {
            guard u[i] == UInt8(ascii: "="), u[i + 1] == quote else { i += 1; continue }
            var k = i
            while k > from, ofKey(u[k - 1]) { k -= 1 }
            if k == i { i += 1; continue }
            guard let end = u[(i + 2)...].firstIndex(of: quote) else { break }
            out[String(decoding: u[k..<i], as: UTF8.self).lowercased()] = String(decoding: u[(i + 2)..<end], as: UTF8.self).trimmed
            from = end + 1; i = from
        }
        return out
    }

    /// Kodi-style "url|User-Agent=x&Referer=y" headers.
    private static func splitPipeHeaders(_ line: String) -> (String, String, String) {
        guard line.contains("|") else { return (line, "", "") }
        var ua = "", ref = ""
        for part in line.after("|").split(separator: "&") {
            let p = String(part)
            let k = p.before("=").trimmed.lowercased()
            let v = p.after("=", missing: "").trimmed
            if k == "user-agent" { ua = v }
            if k == "referer" || k == "referrer" { ref = v }
        }
        return (line.before("|"), ua, ref)
    }

    private static func nameFromUrl(_ url: String) -> String {
        url.before("?").trimEnd("/").afterLast("/").ifBlank("Stream")
    }

    static func kindOf(_ url: String) -> ContentKind {
        let lower = url.lowercased().before("?"), parts = lower.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
        // A folder: with a stroke on both sides of it.
        func has(_ folder: String) -> Bool { parts.dropFirst().dropLast().contains { $0.elementsEqual(folder.utf8) } }
        if has("movie") { return .movie }
        if has("series") { return .episode }
        if has("live") { return .live }
        let ext = lower.afterLast("/").afterLast(".", missing: "")
        return vodExtensions.contains(ext) ? .movie : .live
    }

    static func yearOf(_ name: String) -> String {
        name.utf8.contains(UInt8(ascii: "(")) ? (yearRx.first(name)?[0] ?? "").trimBoth("()") : ""
    }

    /// Splits parsed entries into live / movies / series (episodes grouped by "Name S01E02" titles).
    static func toLibrary(playlistId: String, result: M3uResult) -> M3uLibrary {
        var channels: [Channel] = []
        var movies: [Movie] = []
        var seriesOrder: [String] = []
        var seriesMap: [String: [Int: [Episode]]] = [:]
        var seriesMeta: [String: (String, String)] = [:]
        var number = 0
        var seen: [String: Int] = [:]

        for e in result.entries {
            let base = stableId(e.url)
            let n = seen[base, default: 0]
            seen[base] = n + 1
            let id = n == 0 ? base : "\(base)-\(n)"
            let ext = e.url.before("?").afterLast("/").afterLast(".", missing: "")
            switch kindOf(e.url) {
            case .live:
                number += 1
                channels.append(Channel(
                    ref: MediaRef(playlistId: playlistId, kind: .live, id: id, ext: ext, directUrl: e.url, userAgent: e.userAgent, referrer: e.referrer),
                    name: e.name, group: e.group.ifBlank("Uncategorised"), logo: e.logo, epgId: e.tvgId, number: number,
                    catchupDays: e.catchupDays, catchupType: e.catchupType, catchupSource: e.catchupSource))
            case .movie:
                movies.append(Movie(
                    ref: MediaRef(playlistId: playlistId, kind: .movie, id: id, ext: ext, directUrl: e.url, userAgent: e.userAgent, referrer: e.referrer),
                    name: e.name, group: e.group.ifBlank("Movies"), poster: e.logo, year: yearOf(e.name)))
            default:
                let m = episodeRx.first(e.name)
                var seriesName = (m?[1] ?? "").trimmed.trimEnd("-|:.").trimmed
                if seriesName.isEmpty { seriesName = e.group.ifBlank("Series") }
                let season = Int(m?[2] ?? "") ?? 1
                if seriesMap[seriesName] == nil { seriesMap[seriesName] = [:]; seriesOrder.append(seriesName) }
                let count = seriesMap[seriesName]?[season]?.count ?? 0
                let epNum = Int(m?[3] ?? "") ?? (count + 1)
                let rest = (m?[4] ?? "").trimmed.trimStart("-:|.").trimmed
                let ep = Episode(
                    ref: MediaRef(playlistId: playlistId, kind: .episode, id: id, ext: ext, directUrl: e.url, userAgent: e.userAgent, referrer: e.referrer),
                    title: rest.ifBlank("Episode \(epNum)"), season: season, number: epNum, image: e.logo)
                seriesMap[seriesName, default: [:]][season, default: []].append(ep)
                if seriesMeta[seriesName] == nil { seriesMeta[seriesName] = (e.group.ifBlank("Series"), e.logo) }
            }
        }

        var series: [Series] = []
        var seasonsBySeries: [String: [Season]] = [:]
        for name in seriesOrder {
            let sid = stableId("series:\(name)")
            let meta = seriesMeta[name] ?? ("Series", "")
            series.append(Series(ref: MediaRef(playlistId: playlistId, kind: .series, id: sid), name: name, group: meta.0, poster: meta.1))
            let seasons = seriesMap[name] ?? [:]
            seasonsBySeries[sid] = seasons.keys.sorted().map { n in
                Season(number: n, name: "Season \(n)", episodes: (seasons[n] ?? []).sorted { $0.number < $1.number })
            }
        }
        return M3uLibrary(
            live: LiveLibrary(channels: channels, groups: orderedGroups(channels.map(\.group))),
            movies: VodLibrary(movies: movies, groups: orderedGroups(movies.map(\.group))),
            series: SeriesLibrary(series: series, groups: orderedGroups(series.map(\.group))),
            seasons: seasonsBySeries,
            epgUrl: result.epgUrl
        )
    }
}
