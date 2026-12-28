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
                defDays = (a["catchup-days"] ?? a["timeshift"] ?? "").whole ?? 0
                defSource = a["catchup-source"] ?? ""
            } else if line.hasPrefixCI("#EXTINF") {
                let sep = separatorIndex(line)
                let head = sep.map { String(line[..<$0]) } ?? line
                let title = sep.map { String(line[line.index(after: $0)...]).trimmed } ?? ""
                let a = attributes(head)
                let tvgName = a["tvg-name"] ?? ""
                let cType = (a["catchup"] ?? a["catchup-type"] ?? "").ifBlank(defType)
                var cDays = (a["catchup-days"] ?? a["timeshift"] ?? a["tvg-rec"] ?? "").whole ?? defDays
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

    // Asked for every film of a list, or every line of a playlist: they go through the letters by hand, because an expression
    // for each of a hundred thousand names takes longer than reading the list.

    /// The "2024" of "A Film (2024)".
    static func yearOf(_ name: String) -> String {
        var name = name
        return name.withUTF8 { b in
            var i = 0
            while i + 5 < b.count {
                if b[i] == 40, b[i + 5] == 41, (b[i + 1] == 49 && b[i + 2] == 57) || (b[i + 1] == 50 && b[i + 2] == 48), b[i + 3] &- 48 < 10, b[i + 4] &- 48 < 10 {
                    return String(decoding: b[(i + 1)..<(i + 5)], as: UTF8.self)
                }
                i += 1
            }
            return ""
        }
    }

    struct EpisodeName: Equatable { var series: String, season: Int, number: Int, rest: String }

    /// "Show Name S02E05 - The Trip", also as "s2 e5" or "S02.E05".
    static func episode(_ name: String) -> EpisodeName? {
        var name = name
        return name.withUTF8 { b -> EpisodeName? in
            func digits(_ at: Int) -> Int { var k = at; while k < b.count, b[k] &- 48 < 10 { k += 1 }; return k - at }
            func between(_ c: UInt8) -> Bool { c == 32 || c == 46 || c == 95 || c == 45 || (9...13).contains(c) }
            func value(_ from: Int, _ n: Int) -> Int { var v = 0; for k in from..<(from + n) { v = v * 10 + Int(b[k] - 48) }; return v }
            for i in 0..<b.count where b[i] | 32 == 115 {
                let s = digits(i + 1)
                guard (1...2).contains(s) else { continue }
                var k = i + 1 + s
                while k < b.count, between(b[k]) { k += 1 }
                guard k < b.count, b[k] | 32 == 101 else { continue }
                let e = digits(k + 1), end = k + 1 + e
                guard (1...3).contains(e) else { continue }
                // "S01E05é" would be some other word.
                if end < b.count, b[end] == 95 || (97...122).contains(b[end] | 32) || (b[end] >= 128 && String(decoding: b[end..<min(b.count, end + 4)], as: UTF8.self).unicodeScalars.first?.properties.isAlphabetic == true) { continue }
                var a = i
                while a > 0, between(b[a - 1]) || b[a - 1] == 124 || b[a - 1] == 58 { a -= 1 }
                return EpisodeName(series: String(decoding: b[0..<a], as: UTF8.self), season: value(i + 1, s), number: value(k + 1, e), rest: String(decoding: b[end...], as: UTF8.self))
            }
            return nil
        }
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
                let m = episode(e.name)
                var seriesName = (m?.series ?? "").trimmed.trimEnd("-|:.").trimmed
                if seriesName.isEmpty { seriesName = e.group.ifBlank("Series") }
                let season = m?.season ?? 1
                if seriesMap[seriesName] == nil { seriesMap[seriesName] = [:]; seriesOrder.append(seriesName) }
                let count = seriesMap[seriesName]?[season]?.count ?? 0
                let epNum = m?.number ?? (count + 1)
                let rest = (m?.rest ?? "").trimmed.trimStart("-:|.").trimmed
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
