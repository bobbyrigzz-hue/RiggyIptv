import Foundation

/// A provider's name for a channel, category or film, taken apart for showing.
/// "UK| SPORT ONE ᵁᴴᴰ ³⁸⁴⁰ᴾ" is SPORT ONE from the UK in 4K. Only what's on the screen changes: nothing is renamed.
struct NameParts: Equatable {
    var title: String
    /// What stood in front: "UK", "NL", "EX-YU".
    var place = ""
    /// "4K", "HEVC": the best picture first.
    var tags: [String] = []
    var year = ""
    /// "##### SPORT #####" is a title between channels.
    var isHeading = false
    /// "(LIVE-EVENT)" after a channel's name says something about it: "Live Event".
    var note = ""

    fileprivate mutating func wholeAgain() { if !note.isEmpty { title += " (\(note))"; note = "" } }
}

enum Names {
    // MARK: letters

    /// Raised and small capitals, which providers use as decoration, as ordinary letters.
    private static let ordinary: [Character: Character] = {
        var m: [Character: Character] = [:]
        func add(_ a: String, _ b: String) { for (x, y) in zip(a, b) { m[x] = y } }
        add("ᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵀᵁⱽᵂ", "ABDEGHIJKLMNOPRTUVW")
        add("ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ", "ABCDEFGHIJKLMNOPRSTUVWXYZ")
        add("ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘʀꜱᴛᴜᴠᴡʏᴢ", "ABCDEFGHIJKLMNOPRSTUVWYZ")
        add("⁰¹²³⁴⁵⁶⁷⁸⁹₀₁₂₃₄₅₆₇₈₉⁺⁻", "01234567890123456789+-")
        return m
    }()

    private static func plain(_ s: Substring) -> (text: String, raised: Bool) {
        // Almost every name is plain, and that is quick to see.
        if s.utf8.allSatisfy({ $0 < 0x80 }) { return (String(s), false) }
        var out = "", raised = false
        for c in s { if let o = ordinary[c] { out.append(o); raised = true } else { out.append(c) } }
        return (out, raised)
    }

    // MARK: picture quality

    /// What each spelling means; "" is left out altogether.
    private static let quality: [String: String] = [
        "8K": "8K", "4320P": "8K", "4K": "4K", "UHD": "4K", "3840P": "4K", "2160P": "4K", "4KUHD": "4K", "UHD4K": "4K", "4K+": "4K", "UHD+": "4K",
        "QHD": "QHD", "1440P": "QHD", "FHD": "FHD", "1080P": "FHD", "1080I": "FHD", "1080": "FHD", "FULLHD": "FHD", "FHD+": "FHD",
        "HD": "HD", "720P": "HD", "720": "HD", "HD+": "HD", "SD": "SD", "576P": "SD", "480P": "SD", "LQ": "SD",
        "HEVC": "HEVC", "H265": "HEVC", "H.265": "HEVC", "X265": "HEVC", "H264": "", "H.264": "", "X264": "",
        "HDR": "HDR", "HDR10": "HDR", "HDR10+": "HDR", "RAW": "RAW", "60FPS": "60 fps", "50FPS": "50 fps", "FPS": "",
    ]
    private static let rank: [String: Int] = ["8K": 0, "4K": 1, "QHD": 2, "FHD": 3, "HD": 4, "SD": 5, "HDR": 6, "HEVC": 7, "RAW": 8]

    // MARK: places

    /// Codes in front of names, with the country whose flag they fly.
    private static let places: [String: String] = {
        var m: [String: String] = [:]
        for c in ["US", "CA", "IE", "AU", "NZ", "DE", "AT", "CH", "FR", "BE", "NL", "LU", "ES", "PT", "IT", "GR", "CY", "TR", "PL", "RO", "BG", "HU", "CZ", "SK", "SI", "HR", "RS", "BA",
                  "MK", "ME", "AL", "XK", "RU", "UA", "BY", "LT", "LV", "EE", "FI", "SE", "NO", "DK", "IS", "IN", "PK", "BD", "LK", "NP", "AF", "IR", "IQ", "SY", "LB", "JO", "IL", "PS",
                  "SA", "AE", "QA", "KW", "BH", "OM", "YE", "EG", "LY", "TN", "DZ", "MA", "SO", "ET", "KE", "NG", "GH", "ZA", "BR", "MX", "CO", "CL", "PE", "VE", "CN", "HK", "TW", "JP",
                  "KR", "TH", "VN", "MY", "SG", "PH", "ID", "AZ", "AM", "GE", "KZ", "UZ", "MT", "GB", "DO", "PR", "CU", "EC", "UY", "PY", "BO", "CR", "PA", "GT", "SN", "CM", "CI", "MD"] { m[c] = c }
        for (a, b) in ["UK": "GB", "ENG": "GB", "USA": "US", "GER": "DE", "DEU": "DE", "FRA": "FR", "ITA": "IT", "ESP": "ES", "SPA": "ES", "POR": "PT", "POL": "PL", "TUR": "TR", "SWE": "SE", "NOR": "NO",
                       "DEN": "DK", "DNK": "DK", "FIN": "FI", "NED": "NL", "NLD": "NL", "BEL": "BE", "SUI": "CH", "SWI": "CH", "AUT": "AT", "GRE": "GR", "GRC": "GR", "ROM": "RO", "ROU": "RO", "BUL": "BG",
                       "HUN": "HU", "CZE": "CZ", "SRB": "RS", "CRO": "HR", "HRV": "HR", "ALB": "AL", "RUS": "RU", "UKR": "UA", "IRL": "IE", "CAN": "CA", "AUS": "AU", "IND": "IN", "PAK": "PK", "BRA": "BR",
                       "MEX": "MX", "ARG": "AR", "UAE": "AE", "KSA": "SA", "EGY": "EG", "CYP": "CY", "ISR": "IL", "AFG": "AF", "SOM": "SO", "BAN": "BD", "PHI": "PH", "SVK": "SK", "SLO": "SI", "MKD": "MK", "BIH": "BA"] { m[a] = b }
        // Regions and languages without one flag.
        for c in ["EX-YU", "EXYU", "YU", "LATAM", "LAT", "LATINO", "AR", "ARB", "ARAB", "AFR", "ASIA", "SCAN", "NORDIC", "EU", "INT", "WORLD", "KU", "KURD", "CAR", "MENA", "EN", "MULTI", "VIP", "PPV", "24/7"] { m[c] = "" }
        return m
    }()

    /// The flag for a code, or nothing for regions and languages.
    static func flag(_ place: String) -> String? {
        guard let iso = places[place], iso.count == 2 else { return nil }
        return String(String.UnicodeScalarView(iso.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }))
    }

    /// "United Kingdom" for "UK", in the phone's language.
    static func country(_ place: String) -> String {
        guard let iso = places[place], iso.count == 2 else { return place }
        return Locale.current.localizedString(forRegionCode: iso) ?? place
    }

    // MARK: taking a name apart

    private static let bars: Set<Character> = ["|", "┃", "│", "｜", "▎", "▏", "❘", "➤", "►", "▸", "»", "⎹"]
    private static let rules: Set<Character> = ["#", "*", "=", "-", "–", "—", "_", "•", "●", "◉", "○", "▬", "━", "═", "─", "■", "□", "▪", "★", "☆", "✦", "✪", "►", "◄", "▶", "◀", "~", "+", ">", "<", "⚽", "🔴"]

    /// A title made of signs with words between them.
    static func isHeading(_ s: String) -> Bool {
        // Nearly every name starts with a letter or a digit: those are out at once (a list asks for sixty thousand).
        guard let byte = s.utf8.first, !(48...57).contains(byte), !(65...90).contains(byte), !(97...122).contains(byte) else { return false }
        guard let first = s.first, rules.contains(first) else { return false }
        let t = s.trimmingCharacters(in: .whitespaces)
        var a = 0, b = 0
        for c in t { if rules.contains(c) { a += 1 } else { break } }
        for c in t.reversed() { if rules.contains(c) { b += 1 } else { break } }
        return a >= 2 && b >= 2 && a + b < t.count + 1
    }

    static func channel(_ name: String) -> NameParts {
        var s = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let heading = isHeading(s)
        if heading { s = s.trimmingCharacters(in: CharacterSet(charactersIn: String(Array(rules)) + " ")) }
        var p = take(s, dashes: false)
        p.isHeading = heading
        if heading { p.wholeAgain() }
        if p.title.isEmpty { p.title = p.tags.first == "4K" ? "4K Ultra HD" : p.tags.isEmpty ? (heading ? "Channels" : name) : p.tags.joined(separator: " "); if !heading { p.tags = [] } }
        return p
    }

    /// Categories shout less than channels do: "ENTERTAINMENT" becomes "Entertainment".
    static func category(_ name: String) -> NameParts {
        var p = channel(name)
        p.title = calm(p.title)
        // "Sport (Live Events)" may stand beside "Sport".
        p.wholeAgain()
        return p
    }

    static func film(_ name: String) -> NameParts {
        var s = Substring(name.trimmingCharacters(in: .whitespacesAndNewlines)), year = ""
        // "(2024)" goes to its own place, wherever it stands after the title.
        if let r = s.range(of: #"\s*[\(\[]((19|20)\d\d)[\)\]]"#, options: [.regularExpression, .backwards]), r.lowerBound > s.startIndex {
            year = String(s[r].filter(\.isNumber))
            s = Substring(String(s[..<r.lowerBound]) + String(s[r.upperBound...]))
        }
        var p = take(String(s), dashes: true)
        p.year = year
        if p.title.isEmpty { p.title = name; p.tags = []; p.place = "" }
        return p
    }

    private static func take(_ text: String, dashes: Bool) -> NameParts {
        var rest = Substring(text), place = "", tags: [String] = []
        func note(_ q: String) { if !q.isEmpty && !tags.contains(q) { tags.append(q) } }

        // Up to two codes in front: "4K-UK| …", "VIP| NL: …".
        for _ in 0..<2 {
            guard let (codes, after) = front(rest, dashes: dashes), !after.isEmpty else { break }
            for c in codes {
                if let q = quality[c] { note(q) } else if place.isEmpty || (places[place] == "" && places[c]?.isEmpty == false) { place = c == "EXYU" ? "EX-YU" : c }
            }
            rest = after
        }

        var words = rest.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" || $0 == "\t" })
        // Raised letters are decoration wherever they stand; ordinary ones only at the end.
        var kept: [Substring] = []
        for w in words {
            let (t, raised) = plain(w)
            if raised {
                let bare = t.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[]|-"))
                if let q = quality[bare] ?? quality[bare.trimmingCharacters(in: CharacterSet(charactersIn: "+"))] { note(q); continue }
                if let l = several(bare) { l.forEach(note); continue }
                if bare.count <= 6 && w.allSatisfy({ ordinary[$0] != nil }) { note(bare); continue }
                kept.append(Substring(t)); continue
            }
            kept.append(w)
        }
        words = kept
        func ending() {
            while words.count > 0, let last = words.last {
                let bare = last.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[]|"))
                guard let l = quality[bare].map({ [$0] }) ?? several(bare) else { break }
                l.forEach(note); words.removeLast()
            }
        }
        ending()
        var remark = ""
        if !dashes { remark = Self.remark(&words); if !remark.isEmpty { ending() } }
        let title = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " |-–:┃│▎"))
        tags = tags.enumerated().sorted { (rank[$0.element] ?? 20, $0.offset) < (rank[$1.element] ?? 20, $1.offset) }.map(\.element)
        // One word for the picture's size is enough.
        let sizes = tags.filter { (rank[$0] ?? 20) < 6 }
        if sizes.count > 1 { tags.removeAll { sizes.dropFirst().contains($0) } }
        return NameParts(title: title, place: place, tags: tags, note: remark)
    }

    /// "HD/RAW": more than one kind of picture in a word.
    private static func several(_ w: String) -> [String]? {
        guard w.contains("/") else { return nil }
        let l = w.split(separator: "/").map { quality[String($0)] }
        return l.count > 1 && !l.contains(where: { $0 == nil }) ? l.compactMap { $0 } : nil
    }

    private static let remarks = ["LIVE", "EVENT", "BACKUP", "BACK-UP", "MULTI", "ONLY", "PPV", "TEST", "OFFLINE", "AUDIO", "24/7"]
    /// Takes "(LIVE-EVENT)" off the end. "(EAST)" and "(+1)" are part of a name and stay.
    private static func remark(_ words: inout [Substring]) -> String {
        guard let end = words.last?.last, end == ")" || end == "]" else { return "" }
        let start: Character = end == ")" ? "(" : "["
        guard let i = words.lastIndex(where: { $0.first == start }), i > 0 else { return "" }
        let text = String(words[i...].joined(separator: " ").dropFirst().dropLast()), up = text.uppercased()
        guard remarks.contains(where: { up.contains($0) }) else { return "" }
        words.removeSubrange(i...)
        return calm(text.replacingOccurrences(of: "-", with: " "))
    }

    /// The codes at the start of a name and what follows them.
    private static func front(_ s: Substring, dashes: Bool) -> ([String], Substring)? {
        var t = s.drop { $0 == " " }
        guard let c0 = t.first else { return nil }
        // "[UK] …", "(UK) …"
        if c0 == "[" || c0 == "(" {
            guard let end = t.prefix(9).firstIndex(where: { $0 == "]" || $0 == ")" }) else { return nil }
            let codes = split(t[t.index(after: t.startIndex)..<end])
            guard !codes.isEmpty, codes.allSatisfy({ places[$0] != nil || quality[$0] != nil }) else { return nil }
            return (codes, t[t.index(after: end)...].drop { $0 == " " || $0 == "-" })
        }
        // "|UK| …"
        if bars.contains(c0) { t = t.dropFirst().drop { $0 == " " } }
        var i = t.startIndex, n = 0
        while i < t.endIndex, n < 12 {
            let c = t[i]
            if bars.contains(c) || c == ":" {
                let codes = split(t[..<i])
                guard !codes.isEmpty, codes.allSatisfy({ $0.count <= 6 && (c != ":" || places[$0] != nil || quality[$0] != nil) }) else { return nil }
                return (codes, t[t.index(after: i)...].drop { $0 == " " || bars.contains($0) })
            }
            if c == " " {
                // "UK - …": only codes we know, because names have dashes too.
                let after = t[i...].drop { $0 == " " }
                if let d = after.first, d == "-" || d == "–" {
                    let codes = split(t[..<i]), rest = after.dropFirst()
                    guard rest.first == " ", !codes.isEmpty, codes.allSatisfy({ places[$0] != nil || quality[$0] != nil || (dashes && services.contains($0)) }) else { return nil }
                    return (codes, rest.drop { $0 == " " })
                }
                if let d = after.first, bars.contains(d) { i = after.startIndex; continue }
                return nil
            }
            if !(c.isASCII && (c.isUppercase || c.isNumber || c == "-" || c == "/" || c == "+")) && ordinary[c] == nil { return nil }
            i = t.index(after: i); n += 1
        }
        return nil
    }
    private static let services: Set<String> = ["NF", "AMZ", "D+", "DSNY", "HBO", "MAX", "ATVP", "A+", "HULU", "PCOK", "PMTP", "P+", "STARZ", "TOP", "SUB", "DUB", "KIDS"]

    private static func split(_ s: Substring) -> [String] {
        let whole = plain(s).text.trimmingCharacters(in: .whitespaces)
        if whole.isEmpty { return [] }
        if places[whole] != nil || quality[whole] != nil { return [whole] }
        let parts = whole.split(whereSeparator: { $0 == "-" || $0 == "/" }).map(String.init)
        if parts.count > 1, parts.allSatisfy({ places[$0] != nil || quality[$0] != nil }) { return parts }
        return whole.count >= 2 && whole.contains(where: \.isLetter) ? [whole] : []
    }

    // MARK: quieter capitals

    private static let little: Set<String> = ["OF", "IN", "ON", "TO", "BY", "AT", "AND", "THE", "FOR", "OR", "WITH", "FROM"]
    private static let common: Set<String> = ["NEW", "ALL", "TOP", "BOX", "FUN", "WAR", "OLD", "BIG", "ART", "SCI", "FI", "MIX", "DAY", "MAN", "GOLD"]
    private static let shouts: Set<String> = ["ESPN", "DAZN", "UEFA", "FIFA", "NCAA", "WWE", "UFC", "NBA", "NFL", "NHL", "MLB", "HEVC", "XXX", "LGBT", "PPV", "VIP", "USA", "UAE", "VOD", "IPTV", "RAW", "CCTV", "BBC", "ITV", "HBO", "CNN", "MTV", "OSN", "MBC", "BEIN"]
    static func calm(_ s: String) -> String {
        let letters = s.filter(\.isLetter)
        guard letters.count >= 4, letters == letters.uppercased(), letters != letters.lowercased() else { return s }
        var out = "", word = ""
        func close() {
            defer { word = "" }
            if little.contains(word) && !out.isEmpty { out += word.lowercased(); return }
            if (word.count <= 3 && !little.contains(word) && !common.contains(word)) || shouts.contains(word) || word.contains(where: \.isNumber) { out += word; return }
            out += word.prefix(1) + word.dropFirst().lowercased()
        }
        for c in s { if c.isLetter || c.isNumber { word.append(c) } else { close(); out.append(c) } }
        close()
        return out
    }
}
