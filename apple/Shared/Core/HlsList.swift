import Foundation

/// HLS is a list of pieces that are fetched one after another, or a list of such lists: the same channel in several qualities, sometimes
/// with its sound beside it. FFmpeg would fetch every quality there is, all at the same time. So one is chosen here, and FFmpeg gets to
/// see a list with nothing else in it.
struct HlsList {
    struct Quality: Equatable {
        /// Bits a second at the most, as the list says.
        var bits = 0, width = 0, height = 0, codecs = "", sound = "", words = ""
        fileprivate(set) var line = "", address = ""
        /// Only newer phones can play it, and some of them not in time.
        var strange: Bool { let c = codecs.lowercased(); return ["av01", "vp09", "vp9", "dvh1", "dvhe", "dav1", "vvc1", "vvi1"].contains(where: c.contains) }
        var hasPicture: Bool { height > 0 || codecs.isEmpty || !codecs.split(separator: ",").allSatisfy { let c = $0.trimmingCharacters(in: .whitespaces).lowercased(); return ["mp4a", "ac-3", "ec-3", "ac-4", "opus", "flac", "mp3"].contains(where: c.hasPrefix) } }
    }
    /// Sound or subtitles in a list of their own.
    fileprivate struct Side { var kind: String, group: String, language: String, usual: Bool, line: String }

    private(set) var qualities: [Quality] = []
    private var sides: [Side] = [], version = ""

    /// Nothing when it's no list, or one of pieces. `base` is where it came from.
    init?(_ text: String, from base: String) {
        var waiting: Quality?
        for raw in text.split(whereSeparator: \.isNewline) {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.isEmpty { continue }
            if l.hasPrefix("#EXTINF") || l.hasPrefix("#EXT-X-TARGETDURATION") { return nil }
            if l.hasPrefix("#EXT-X-VERSION") { version = l; continue }
            if l.hasPrefix("#EXT-X-STREAM-INF:") {
                let a = Self.attributes(l), size = (a["RESOLUTION"] ?? "").lowercased().split(separator: "x").compactMap { Int($0) }
                waiting = Quality(bits: Int(a["BANDWIDTH"] ?? "") ?? Int(a["AVERAGE-BANDWIDTH"] ?? "") ?? 0, width: size.first ?? 0, height: size.count == 2 ? size[1] : 0,
                                  codecs: a["CODECS"] ?? "", sound: a["AUDIO"] ?? "", words: a["SUBTITLES"] ?? "", line: l)
            } else if l.hasPrefix("#EXT-X-MEDIA:") {
                let a = Self.attributes(l)
                var line = l
                if let u = a["URI"] { line = l.replacingOccurrences(of: "URI=\"\(u)\"", with: "URI=\"\(Self.join(base, u))\"") }
                sides.append(Side(kind: a["TYPE"] ?? "", group: a["GROUP-ID"] ?? "", language: Languages.short(a["LANGUAGE"] ?? ""), usual: a["DEFAULT"] == "YES", line: line))
            } else if !l.hasPrefix("#"), var q = waiting {
                q.address = Self.join(base, l); qualities.append(q); waiting = nil
            }
        }
        // The same one may be there twice, on two servers. The first will do.
        var seen: [Quality] = []
        for q in qualities where !seen.contains(where: { $0.line == q.line }) { seen.append(q) }
        qualities = seen
        if qualities.isEmpty { return nil }
    }

    /// The best one that's likely to come in fast enough. `most`: only so many bits a second came in before; `careful`: it's paid for by the byte.
    func best(most: Int? = nil, careful: Bool = false) -> Quality {
        let seen = qualities.filter(\.hasPicture), shown = seen.isEmpty ? qualities : seen
        let plain = shown.filter { !$0.strange }, all = plain.isEmpty ? shown : plain
        let known = all.allSatisfy { $0.height > 0 }
        let up = all.sorted { known && $0.height != $1.height ? $0.height < $1.height : $0.bits < $1.bits }
        let limit = min(most ?? .max, careful ? 4_000_000 : 9_000_000), tall = careful ? 720 : 1080
        return up.last { $0.bits <= limit && $0.height <= tall } ?? all.min { $0.bits < $1.bits }!
    }
    /// One that needs less than that is there.
    func isLighter(than q: Quality, most: Int) -> Bool { let b = best(most: most); return b.bits < q.bits }

    /// A list with only this one in it, and the sound that belongs to it: the usual one, the one in the language that's wanted, and one more.
    func only(_ q: Quality, live: Bool, speaks: String = "") -> String {
        var out = ["#EXTM3U"] + (version.isEmpty ? [] : [version])
        let sounds = sides.filter { $0.kind == "AUDIO" && $0.group == q.sound && !q.sound.isEmpty }
        let first = sounds.enumerated().sorted { a, b in
            func rank(_ s: Side) -> Int { (!speaks.isEmpty && s.language == speaks ? 0 : 2) + (s.usual ? 0 : 1) }
            return (rank(a.element), a.offset) < (rank(b.element), b.offset)
        }.prefix(3).map(\.offset).sorted()
        out += first.map { sounds[$0].line }
        if !live { out += sides.filter { $0.kind == "SUBTITLES" && $0.group == q.words && !q.words.isEmpty }.prefix(6).map(\.line) }
        return (out + [q.line, q.address]).joined(separator: "\n") + "\n"
    }

    /// KEY=value,KEY="a value, with a comma"
    static func attributes(_ line: String) -> [String: String] {
        var out: [String: String] = [:], key = "", value = "", inKey = true, quoted = false
        func put() { let k = key.trimmingCharacters(in: .whitespaces); if !k.isEmpty { out[k] = value }; key = ""; value = ""; inKey = true }
        for c in line.drop(while: { $0 != ":" }).dropFirst() {
            if c == "\"" { quoted.toggle() } else if c == "," && !quoted { put() } else if c == "=" && inKey { inKey = false } else if inKey { key.append(c) } else { value.append(c) }
        }
        put()
        return out
    }

    /// Where an address in a list leads to.
    static func join(_ base: String, _ to: String) -> String {
        let to = to.trimmingCharacters(in: .whitespaces)
        if let r = to.range(of: "://"), !to[..<r.lowerBound].contains(where: { "/?#".contains($0) }) { return to }
        guard let s = base.range(of: "://") else { return to }
        let scheme = base[..<s.lowerBound], rest = base[s.upperBound...], host = rest.prefix { !"/?#".contains($0) }
        if to.hasPrefix("//") { return scheme + ":" + to }
        if to.hasPrefix("/") { return scheme + "://" + host + to }
        let path = rest.dropFirst(host.count).prefix { $0 != "?" && $0 != "#" }
        if to.hasPrefix("?") { return scheme + "://" + host + path + to }
        // Up a folder for each "..".
        var folders = path.split(separator: "/", omittingEmptySubsequences: false).dropLast().map(String.init)
        if folders.isEmpty { folders = [""] }
        let end = to.firstIndex { $0 == "?" || $0 == "#" } ?? to.endIndex
        var parts = to[..<end].split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        while let f = parts.first, f == "." || f == ".." { parts.removeFirst(); if f == "..", folders.count > 1 { folders.removeLast() } }
        return scheme + "://" + host + (folders + parts).joined(separator: "/") + to[end...]
    }
}
