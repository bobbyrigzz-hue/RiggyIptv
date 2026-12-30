import Foundation

/// A channel that's there more than once: "SPORT ONE" in 4K, in Full HD and in HD, each with a number of its own in the provider's list.
struct ChannelVersion: Identifiable, Equatable {
    var channel: Channel
    /// "4K", "Full HD HEVC", "HD, backup". No two of them are the same.
    var called: String
    /// "4K", "Full HD HEVC". Empty where the name doesn't say.
    var picture: String
    /// About how many megabits a second such a picture takes, and how many lines it has.
    var weight: Double
    var lines: Int

    var id: String { channel.ref.key }
}

/// A film that's there with more than one kind of picture. A smaller one is downloaded sooner.
struct FilmVersion: Identifiable, Equatable {
    var movie: Movie
    /// "4K", "Full HD", or "Normal" where the name doesn't say.
    var called: String
    var weight: Double
    var id: String { movie.id }
}

enum Versions {
    /// The same for all the versions of a channel: its name without the signs, and where it's from.
    static func same(_ name: String, _ group: String) -> String {
        let p = Names.channel(name), t = plain(p.title)
        return (t.isEmpty ? name : t) + "|" + land(p, group)
    }

    /// All of them, this one included, the best picture first. Empty when it's there only once.
    static func of(_ c: Channel, in all: [Channel]) -> [ChannelVersion] {
        let mine = Names.channel(c.name), key = plain(mine.title), words = parts(mine.title)
        guard !mine.isHeading, !words.isEmpty, all.count > 1 else { return [] }
        var found: [(c: Channel, p: NameParts, land: String)] = []
        for x in all {
            // A list has tens of thousands: nearly all of them don't have these words in their names.
            guard has(x.name, words) else { continue }
            let p = Names.channel(x.name)
            if !p.isHeading, plain(p.title) == key { found.append((x, p, land(p, x.group))) }
            if found.count > 60 { break }
        }
        // Germany's SPORT 1 isn't the UK's. Where one doesn't say whose it is, it's only believed when there's no choice.
        let here = land(mine, c.group), lands = Set(found.map(\.land)).subtracting([""])
        found = found.filter { $0.c.ref.key == c.ref.key || $0.land == here || (lands.count == 1 && ($0.land.isEmpty || here.isEmpty)) }
        guard found.count > 1 else { return [] }
        let heavy = found.map { x in (x, weight(x.p.tags)) }.enumerated().sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }.map(\.element)
        // What each is called; two of a kind also say which category they're from, or are counted.
        let names = heavy.map { called($0.0.p) }, twice = Dictionary(grouping: names) { $0 }.filter { $0.value.count > 1 }
        var used: [String: Int] = [:]
        return zip(heavy, names).map { x, w in
            var name = w
            if twice[w] != nil { let g = Names.category(x.0.c.group).title; if !g.isEmpty { name += ", " + g } }
            let n = (used[name] ?? 0) + 1; used[name] = n
            return ChannelVersion(channel: x.0.c, called: n > 1 ? "\(name) \(n)" : name, picture: picture(x.0.p), weight: x.1, lines: lines(x.0.p.tags))
        }
    }

    /// The best of those that need less than this one does. `comes`: how many bits a second there are to be had, if that's known.
    /// `lines`: how high the picture is that's on, for a name that doesn't say it.
    static func lighter(than c: Channel, comes: Double? = nil, lines: Int = 0, in all: [ChannelVersion]) -> ChannelVersion? {
        let mine = needs(c, lines), less = all.filter { $0.channel.ref.key != c.ref.key && $0.weight < mine * 0.8 }
        // (Full HD in HEVC is a better picture than HD, though it takes less.)
        func best(_ a: [ChannelVersion]) -> ChannelVersion? { a.max { ($0.lines, $0.weight) < ($1.lines, $1.weight) } }
        guard let comes else { return best(less) }
        return best(less.filter { $0.weight * 1.15 < comes / 1e6 }) ?? less.min { $0.weight < $1.weight }
    }
    /// For one that doesn't play at all: the next best, or whichever there is.
    static func instead(of c: Channel, in all: [ChannelVersion]) -> ChannelVersion? {
        lighter(than: c, in: all) ?? all.filter { $0.channel.ref.key != c.ref.key }.min { $0.weight < $1.weight }
    }

    private static func needs(_ c: Channel, _ lines: Int) -> Double {
        let tags = Names.channel(c.name).tags
        if lines > 0, !tags.contains(where: { sizes[$0] != nil }) { return weight(tags + [lines > 3000 ? "8K" : lines > 1600 ? "4K" : lines > 1200 ? "QHD" : lines > 900 ? "FHD" : lines > 650 ? "HD" : "SD"]) }
        return weight(tags)
    }

    private static func lines(_ tags: [String]) -> Int { ["8K": 4320, "4K": 2160, "QHD": 1440, "FHD": 1080, "HD": 720, "SD": 576][tags.first { sizes[$0] != nil } ?? ""] ?? 700 }
    private static let sizes: [String: Double] = ["8K": 60, "4K": 24, "QHD": 14, "FHD": 8, "HD": 5, "SD": 2.5]
    private static func weight(_ tags: [String]) -> Double {
        let size = tags.lazy.compactMap { sizes[$0] }.first
        var w = size ?? 6
        if tags.contains("RAW") { w *= 1.8 }
        // (4K is always in HEVC.)
        if tags.contains("HEVC"), w < 20 { w *= 0.6 }
        return w
    }
    private static func picture(_ p: NameParts) -> String { p.tags.filter { !Names.sold($0) }.map { $0 == "FHD" ? "Full HD" : $0 }.joined(separator: " ") }
    private static func called(_ p: NameParts) -> String {
        let t = picture(p)
        return (t.isEmpty ? "Normal" : t) + (p.note.isEmpty ? "" : ", " + p.note.lowercased())
    }

    /// The country in front of its name, or else of its category.
    private static func land(_ p: NameParts, _ group: String) -> String {
        func known(_ s: String) -> String? { s.isEmpty || Names.sold(s) ? nil : Names.flag(s) ?? s }
        if let l = known(p.place) { return l }
        let g = Names.category(group)
        return known(g.land) ?? known(g.place) ?? ""
    }

    /// Only letters and digits, and the plus of "+1".
    private static func plain(_ title: String) -> String {
        Names.simple(title).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber || $0 == "+" }
    }
    /// The words and numbers of a name, the longest first, in small letters where they're ours. "SPORT1" is two of them, like "SPORT 1".
    private static func parts(_ title: String) -> [[UInt8]] {
        var all: [String] = [], word = ""
        for c in title {
            if !(c.isLetter || c.isNumber) || (word.last.map { $0.isNumber != c.isNumber } ?? false) { if !word.isEmpty { all.append(word); word = "" } }
            if c.isLetter || c.isNumber { word.append(c) }
        }
        if !word.isEmpty { all.append(word) }
        return Set(all).map { w in w.utf8.allSatisfy { $0 < 0x80 } ? w.utf8.map(small) : Array(w.utf8) }.sorted { $0.count > $1.count }
    }
    @inline(__always) private static func small(_ b: UInt8) -> UInt8 { b >= 65 && b <= 90 ? b | 0x20 : b }
    /// Whether a name has all these words in it. Those in fancy letters might: they're looked at closely.
    private static func has(_ name: String, _ words: [[UInt8]]) -> Bool {
        var name = name
        return name.withUTF8 { s in
            func within(_ word: [UInt8]) -> Bool {
                let last = s.count - word.count
                guard last >= 0 else { return false }
                for i in 0...last where small(s[i]) == word[0] {
                    var k = 1
                    while k < word.count, small(s[i + k]) == word[k] { k += 1 }
                    if k == word.count { return true }
                }
                return false
            }
            return words.allSatisfy(within) || s.contains { $0 == 0xF0 || $0 == 0xEF }
        }
    }

    // MARK: films

    /// The kinds of picture that a film is there in, the best first; empty when there's only one. The same film often stands in several
    /// categories: one of each kind is enough, and of its own kind that's the one that was asked for.
    static func of(_ m: Movie, in all: [Movie]) -> [FilmVersion] {
        let mine = Names.film(m.name), key = plain(mine.title), words = parts(mine.title)
        guard !words.isEmpty, all.count > 1 else { return [] }
        func made(_ x: Movie, _ p: NameParts) -> Int { Int(p.year.isEmpty ? x.year : p.year) ?? 0 }
        func said(_ x: Movie, _ p: NameParts) -> String { let t = Names.tongue(p.place); return t.isEmpty ? Names.tongue(x.group) : t }
        let year = made(m, mine)
        var found = [(m: m, p: mine, tongue: said(m, mine))]
        for x in all where x.ref.key != m.ref.key && has(x.name, words) {
            let p = Names.film(x.name), y = made(x, p)
            // Films are made again under the same name, but not within a year.
            guard plain(p.title) == key, (y == 0) == (year == 0), abs(y - year) <= 1 else { continue }
            found.append((x, p, said(x, p)))
            if found.count > 60 { break }
        }
        // Where nothing says it, it's mostly English.
        let here = found[0].tongue, tongues = Set(found.map(\.tongue)).subtracting([""])
        func english(_ t: String) -> Bool { t.isEmpty || t == "EN" }
        found = found.filter { $0.tongue == here || (english($0.tongue) && english(here)) || (tongues.count == 1 && ($0.tongue.isEmpty || here.isEmpty)) }
        var kinds = Set<String>()
        let one = found.map { x in FilmVersion(movie: x.m, called: picture(x.p).isEmpty ? "Normal" : picture(x.p), weight: weight(x.p.tags)) }.filter { kinds.insert($0.called).inserted }
        return one.count < 2 ? [] : one.enumerated().sorted { ($1.element.weight, $0.offset) < ($0.element.weight, $1.offset) }.map(\.element)
    }
}
