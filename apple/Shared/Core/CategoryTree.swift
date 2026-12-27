import Foundation

/// A playlist's categories gathered by country, when it has many countries. VIP packages stand together in front of them.
/// One that a country has ("UK| SPORT ⱽᴵᴾ") is found with its country too: people look for it in either place.
struct CategoryTree {
    static let vip = "VIP"
    struct Branch: Identifiable, Equatable {
        let place: String
        let groups: [String]
        var id: String { place }
    }
    let branches: [Branch]
    /// Without countries to speak of, it stays one plain list.
    let flat: Bool
    /// What each category is called: in the plain list, and below each branch.
    private var titles: [String: [String: String]] = [:]
    private static let alone = "\u{0}"

    /// What a category is called in the list, or below a branch when that is open.
    func title(_ g: String, in b: Branch? = nil) -> String { titles[b?.place ?? Self.alone]?[g] ?? g }

    init(_ groups: [String], _ parts: (String) -> NameParts = Names.category) {
        var known: [String: NameParts] = [:]
        for g in groups where known[g] == nil { known[g] = parts(g) }
        func of(_ g: String) -> NameParts { known[g] ?? NameParts(title: g) }

        var order: [String] = [], found: [String: [String]] = [:]
        let sold = groups.filter { Names.isVip(of($0)) }
        // When nearly everything is called VIP, that says nothing, and the countries do.
        let everywhere = sold.count > 12 && sold.count * 2 > groups.count
        for g in groups {
            let n = of(g), p = everywhere && n.place == Self.vip ? n.land : n.place
            if found[p] == nil { order.append(p) }
            found[p, default: []].append(g)
        }
        let places = order.filter { !$0.isEmpty }
        let placed = groups.count - (found[""]?.count ?? 0)
        flat = groups.count < 10 || places.count < 2 || placed * 2 < groups.count
        branches = (everywhere || sold.isEmpty ? [] : [Branch(place: Self.vip, groups: sold)])
            + places.filter { $0 != Self.vip }.map { Branch(place: $0, groups: found[$0] ?? []) }
            + (found[""].map { [Branch(place: "", groups: $0)] } ?? [])

        for (place, list) in flat ? [(Self.alone, groups)] : branches.map({ ($0.place, $0.groups) }) {
            // The VIP packages needn't say so again below "VIP", and there one of a country's own says whose it is.
            func below(_ g: String) -> String {
                let p = of(g)
                if place != Self.vip { return p.title }
                return p.place != Self.vip ? Names.withoutVip(p) : p.title.hasPrefix("VIP ") ? String(p.title.dropFirst(4)) : p.title
            }
            var named: [String: String] = [:]
            for (title, same) in Dictionary(grouping: list, by: below) {
                if same.count == 1 { named[same[0]] = title; continue }
                // Two that are called the same are told apart by their kind of picture, or else by the provider's own name.
                let pictures = same.map { ([title] + of($0).tags).joined(separator: " ") }
                // "UK Sport" is a VIP package and "UK Sport VIP" one of the UK's.
                let whole = same.map { g -> String in
                    let p = of(g)
                    if place != Self.vip || p.place == Self.vip { return title }
                    return p.title.split(separator: " ").contains(Substring(p.place)) ? p.title : p.place + " " + p.title
                }
                let clear = [pictures, whole].first { Set($0).count == same.count }
                for (i, g) in same.enumerated() { named[g] = clear?[i] ?? Names.calm(Names.letters(g)) }
            }
            titles[place] = named
        }
    }

    static func title(_ place: String, short: Bool) -> String {
        if place.isEmpty { return "Other" }
        return short ? place : Names.country(place)
    }
}
