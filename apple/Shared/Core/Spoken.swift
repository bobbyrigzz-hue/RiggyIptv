import Foundation

/// Finds the channel that somebody names to Siri. Numbers come as words or figures, and names are said shorter than they're written:
/// "BBC 1" is BBC One, "Sky Sports main event" is "UK | SKY SPORTS MAIN EVENT FHD".
enum Spoken {
    /// A channel as Siri and the Shortcuts app know it. What's hidden or locked isn't among them.
    struct Entry: Codable, Equatable {
        var key: String, name: String, group: String
        /// Its favourites and what was watched last come first: the higher, the sooner.
        var mine = 0
    }

    private static let figures = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12"]
    private static let idle: Set<String> = ["the", "channel", "tv", "on", "in", "please"]
    /// Said to choose between versions of the same channel, not to find it.
    private static let qualities: [String: Set<String>] = ["4k": ["4k", "uhd"], "uhd": ["4k", "uhd"], "fhd": ["fhd"], "hd": ["hd", "fhd"], "sd": ["sd"]]

    /// The words of a name, however it's written: "ITV2" is said "ITV 2", and "BBC One" may come as "BBC 1".
    static func words(_ s: String) -> [String] {
        var out: [String] = [], word = "", digits = false
        for c in Names.fold(s) {
            guard c.isLetter || c.isNumber || c == "+" else { if !word.isEmpty { out.append(word); word = "" }; continue }
            if !word.isEmpty, c.isNumber != digits || c == "+" { out.append(word); word = "" }
            word.append(c); digits = c.isNumber
        }
        if !word.isEmpty { out.append(word) }
        // "4" and "K" belong together, and so do plus one and "+1".
        var i = 0
        while i + 1 < out.count { if out[i] == "4", out[i + 1] == "k" { out[i] = "4k"; out.remove(at: i + 1) }; i += 1 }
        return out.map { $0 == "+" ? "plus" : figures[$0] ?? $0 }
    }

    /// Which of them could be meant, the likeliest first.
    static func find(_ text: String, in all: [Entry], most: Int = 20) -> [Entry] {
        var asked = words(text)
        let wants = asked.compactMap { qualities[$0] }.first
        asked = asked.filter { qualities[$0] == nil }
        if asked.contains(where: { !idle.contains($0) }) { asked = asked.filter { !idle.contains($0) } }
        guard !asked.isEmpty else { return [] }
        let run = asked.joined()
        var hits: [(score: Int, at: Int)] = []
        for (i, e) in all.enumerated() {
            let w = words(e.name), quality = w.first { qualities[$0] != nil }, name = w.filter { qualities[$0] == nil && !idle.contains($0) }
            // Every word is there, or it's the same when it's said in one breath.
            var score = 0
            if name == asked || name.joined() == run { score = 100 }
            else if name.count > asked.count, Array(name.prefix(asked.count)) == asked { score = 70 - min(20, (name.count - asked.count) * 5) }
            else if asked.allSatisfy(name.contains) { score = 45 - min(20, (name.count - asked.count) * 4) }
            else if name.joined().hasPrefix(run), run.count > 2 { score = 40 }
            else if asked.allSatisfy({ a in name.contains { $0.hasPrefix(a) } }) { score = 24 }
            guard score > 0 else { continue }
            if let wants { score += quality.map(wants.contains) == true ? 12 : 0 }
            hits.append((score + min(25, e.mine), i))
        }
        return hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.at < $1.at }.prefix(most).map { all[$0.at] }
    }

    /// For the button and for sentences that name one: the favourites and what was watched last.
    static func mine(_ all: [Entry], most: Int = 40) -> [Entry] { Array(all.filter { $0.mine > 0 }.sorted { $0.mine > $1.mine }.prefix(most)) }

    // A shortcut keeps only what its channel is called by. So that says which channel it is, and its name in case the provider gives it
    // another number.
    static func id(_ e: Entry) -> String { e.key + "\n" + e.name }
    static func entry(_ id: String) -> Entry {
        let p = id.split(separator: "\n", maxSplits: 1).map(String.init)
        return Entry(key: p.first ?? id, name: p.count > 1 ? p[1] : "", group: "")
    }
}
