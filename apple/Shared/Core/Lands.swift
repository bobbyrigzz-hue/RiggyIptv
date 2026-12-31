import Foundation

/// The countries of a playlist. The largest ones have channels from all over the world, and most people watch those of one or two:
/// what's from elsewhere can then be left out.
enum Lands {
    /// What isn't from anywhere in particular: "24/7", "PPV", "KIDS", and what's for the whole world.
    static let rest = ""

    /// One name for every spelling of a country or an area: "GB" for "UK" and "ENG", "~AR" for "ARAB".
    /// (Areas have a sign in front: "AR" is Arabic to a provider, and Argentina to everybody else.)
    static func code(_ place: String) -> String {
        if let iso = Names.iso(place) { return iso }
        return areas[place] ?? rest
    }
    /// Where a category is from.
    static func of(_ category: String) -> String { code(Names.pin(Names.category(category))) }

    private static let areas: [String: String] = [
        "EN": "~EN", "AR": "~AR", "ARB": "~AR", "ARAB": "~AR", "MENA": "~AR", "EX-YU": "~EX-YU", "EXYU": "~EX-YU", "YU": "~EX-YU", "LATAM": "~LATAM", "LAT": "~LATAM", "LATINO": "~LATAM",
        "AFR": "~AFR", "ASIA": "~ASIA", "SCAN": "~NORDIC", "NORDIC": "~NORDIC", "KU": "~KU", "KURD": "~KU", "CAR": "~CAR",
    ]
    private static let called: [String: String] = [
        "~EN": "English", "~AR": "Arabic", "~EX-YU": "Ex-Yugoslavia", "~LATAM": "Latin America", "~AFR": "Africa", "~ASIA": "Asia", "~NORDIC": "Nordic countries", "~KU": "Kurdish", "~CAR": "Caribbean",
    ]
    static func name(_ code: String) -> String { code == rest ? "Everything else" : called[code] ?? Names.country(place(code)) }
    /// What's in front of a category from there: "UK", "AR", "ARG".
    static func place(_ code: String) -> String { code.hasPrefix("~") ? String(code.dropFirst()) : code == "AR" ? "ARG" : code }

    /// The countries of an area.
    private static let members: [String: Set<String>] = [
        "~EN": ["GB", "US", "IE", "CA", "AU", "NZ"],
        "~AR": ["SA", "AE", "QA", "KW", "BH", "OM", "YE", "EG", "LY", "TN", "DZ", "MA", "IQ", "SY", "LB", "JO", "PS"],
        "~EX-YU": ["RS", "HR", "BA", "SI", "ME", "MK", "XK"],
        "~LATAM": ["MX", "CO", "CL", "PE", "VE", "DO", "PR", "CU", "EC", "UY", "PY", "BO", "CR", "PA", "GT", "AR"],
        "~NORDIC": ["SE", "NO", "DK", "FI", "IS"],
        "~AFR": ["SO", "ET", "KE", "NG", "GH", "ZA", "SN", "CM", "CI"],
        "~ASIA": ["IN", "PK", "BD", "LK", "NP", "AF", "CN", "HK", "TW", "JP", "KR", "TH", "VN", "MY", "SG", "PH", "ID"],
        "~CAR": ["DO", "PR", "CU"],
    ]
    /// Which languages people watch films in, besides their country's own: a provider calls them after the language's country, or after an area.
    private static let tongues: [String: Set<String>] = {
        var m: [String: Set<String>] = [:]
        func say(_ t: [String], _ lands: [String]) { for l in lands { m[l, default: []].formUnion(t) } }
        say(["~EN"], ["GB", "US", "IE", "CA", "AU", "NZ", "MT", "ZA", "NG", "GH", "KE", "SG", "PH", "IN", "HK", "MY"])
        say(["DE"], ["AT", "CH", "LU"]); say(["NL"], ["BE"]); say(["FR"], ["BE", "CH", "LU", "CA", "SN", "CM", "CI", "DZ", "MA", "TN"]); say(["IT"], ["CH"])
        say(["ES", "~LATAM"], ["ES"] + (members["~LATAM"] ?? [])); say(["PT"], ["BR"]); say(["BR"], ["PT"])
        say(["GR"], ["CY"]); say(["RO"], ["MD"]); say(["RU"], ["BY", "KZ", "UA", "MD"]); say(["AL"], ["XK"])
        for a in ["~AR", "~EX-YU", "~NORDIC", "~AFR", "~ASIA", "~CAR"] { say([a], Array(members[a] ?? [])) }
        return m
    }()

    /// What there is when only some of them are wanted.
    struct Choice: Sendable, Equatable {
        let wanted: Set<String>
        private let spoken: Set<String>
        init(_ codes: [String]) {
            wanted = Set(codes)
            spoken = wanted.reduce(into: Set<String>()) { $0.formUnion(tongues[$1] ?? []); $0.insert($1) }.subtracting([rest])
        }
        /// `watched`: channels, which are from a country. Films and series are in a language.
        func has(_ code: String, watched: Bool) -> Bool {
            if wanted.contains(code) { return true }
            if code == rest { return false }
            // An area has a place for all its countries, and a country is in its area.
            if let m = members[code], !m.isDisjoint(with: wanted) { return true }
            if wanted.contains(where: { members[$0]?.contains(code) == true }) { return true }
            return !watched && (spoken.contains(code) || !(tongues[code] ?? []).isDisjoint(with: spoken))
        }
        func has(_ code: String, _ kind: CategoryKind) -> Bool { has(code, watched: kind == .live) }
    }

    /// One of them, and how much there is from it.
    struct Land: Identifiable, Equatable, Sendable {
        let code: String
        var channels = 0, films = 0, series = 0
        /// A language that comes along with one of the countries: it isn't chosen by itself.
        var along = false
        var id: String { code }
    }

    /// All that a playlist has something from. `live`, `films`, `series`: its categories and how much is in each.
    static func all(live: [(String, Int)], films: [(String, Int)], series: [(String, Int)]) -> [Land] {
        var known: [String: Land] = [:], order: [String] = []
        func add(_ list: [(String, Int)], _ to: WritableKeyPath<Land, Int>) {
            for (g, n) in list where n > 0 {
                let c = of(g)
                if known[c] == nil { known[c] = Land(code: c); order.append(c) }
                known[c]?[keyPath: to] += n
            }
        }
        add(live, \.channels)
        let homes = order.filter { $0 != rest }
        add(films, \.films); add(series, \.series)
        let whole = Choice(homes)
        return order.compactMap { c in
            var l = known[c]
            l?.along = c != rest && !homes.contains(c) && whole.has(c, watched: false)
            return l
        }
    }

    /// How much there is to see with these.
    static func sum(_ all: [Land], _ choice: Choice) -> Land {
        all.reduce(into: Land(code: rest)) { s, l in
            if choice.has(l.code, watched: true) { s.channels += l.channels }
            if choice.has(l.code, watched: false) { s.films += l.films; s.series += l.series }
        }
    }

    /// Those that come first when somebody chooses: where the phone is at home, what's been watched, and what the phone speaks.
    static func likely(_ all: [Land], region: String, languages: [String], watched: [String]) -> [String] {
        let there = Set(all.filter { !$0.along }.map(\.code)).subtracting([rest])
        var out: [String] = []
        func add(_ c: String) {
            if there.contains(c) { if !out.contains(c) { out.append(c) } }
            else if let a = members.first(where: { $0.value.contains(c) && there.contains($0.key) })?.key, !out.contains(a) { out.append(a) }
        }
        add(region.uppercased())
        for w in watched where w != rest { add(w) }
        for l in languages { if let r = l.split(separator: "-").last, r.count == 2, l.contains("-") { add(r.uppercased()) } }
        return out
    }

    /// "UK and Malta", "UK, Malta and 3 more"
    static func words(_ codes: [String]) -> String {
        let n = codes.filter { $0 != rest }.map(name)
        switch n.count {
        case 0: return codes.isEmpty ? "None" : name(rest)
        case 1: return n[0]
        case 2: return "\(n[0]) and \(n[1])"
        case 3: return "\(n[0]), \(n[1]) and \(n[2])"
        default: return "\(n[0]), \(n[1]) and \(n.count - 2) more"
        }
    }
}

/// What of a list isn't shown: hidden categories, locked ones, and those from countries nobody asked for. It's asked away from the screen,
/// where a list is long.
struct Sieve: Sendable {
    /// What the keys of this list's categories begin with, and those that are hidden and locked.
    var prefix = ""
    var hidden: Set<String> = [], locked: Set<String> = []
    /// Locks are on, and adult categories have one by themselves.
    var locks = false, adult = false
    var lands: Lands.Choice?
    var kind = CategoryKind.live

    /// Nothing is left out by it.
    var isOpen: Bool { !locks && lands == nil && !hidden.contains { $0.hasPrefix(prefix) } }

    func parts(_ groups: [String]) -> (hidden: Set<String>, locked: Set<String>) {
        var h: Set<String> = [], l: Set<String> = []
        for g in groups {
            if hidden.contains(prefix + g) { h.insert(g) } else if let lands, !lands.has(Lands.of(g), kind) { h.insert(g) }
            if locks, locked.contains(prefix + g) || adult && Names.isForAdults(g) { l.insert(g) }
        }
        return (h, l)
    }
}
