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
    /// Where a VIP package is from; its place is "VIP".
    var land = ""

    /// The one small sign beside a name: "4K", and what a package is sold as stays with it: "VIP 4K".
    var mark: String? {
        guard let a = tags.first else { return nil }
        guard Names.sold(a), let b = tags.first(where: { !Names.sold($0) }) else { return a }
        return a + " " + b
    }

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
        add("ᶦᶫᶰᶸ", "ILNU")
        return m
    }()

    /// What a letter in fancy dress stands for: "🆅", "Ⓥ", "𝗩", "Ｖ".
    private static func dressed(_ c: UInt32) -> UnicodeScalar? {
        switch c {
        case 0xFF01...0xFF5E: return UnicodeScalar(c - 0xFEE0)
        case 0x24B6...0x24CF: return UnicodeScalar(c - 0x24B6 + 65)
        case 0x24D0...0x24E9: return UnicodeScalar(c - 0x24D0 + 97)
        case 0x1F130...0x1F149: return UnicodeScalar(c - 0x1F130 + 65)
        case 0x1F150...0x1F169: return UnicodeScalar(c - 0x1F150 + 65)
        case 0x1F170...0x1F189: return UnicodeScalar(c - 0x1F170 + 65)
        case 0x1D400...0x1D6A3:
            let i = (c - 0x1D400) % 52
            return UnicodeScalar(i < 26 ? 65 + i : 71 + i)
        case 0x1D7CE...0x1D7FF: return UnicodeScalar(48 + (c - 0x1D7CE) % 10)
        case 0x2102...0x2134: return older[c]
        default: return nil
        }
    }
    /// Those that were there before the rest of their alphabets.
    private static let older: [UInt32: UnicodeScalar] = {
        var m: [UInt32: UnicodeScalar] = [:]
        for (a, b) in zip("ℂℊℋℌℍℎℐℑℒℕℙℚℛℜℝℤℨℬℭℯℰℱℳℴ".unicodeScalars, "CgHHHhIILNPQRRRZZBCeEFMo".unicodeScalars) { m[a.value] = b }
        return m
    }()
    private static let flags: ClosedRange<UInt32> = 0x1F1E6...0x1F1FF

    /// A name with ordinary letters where a provider dressed them up: "🆅🅸🅿 | 𝗦𝗣𝗢𝗥𝗧" is "VIP | SPORT".
    static func letters(_ s: String) -> String {
        // Nearly every name is without them, and the first byte of each says so.
        if s.utf8.allSatisfy({ $0 < 0xE2 || (0xE3..<0xEF).contains($0) }) { return s }
        let u = Array(s.unicodeScalars)
        var out = String.UnicodeScalarView(), i = 0
        while i < u.count {
            if flags.contains(u[i].value) {
                // Two of them are a flag. One or three spell something: "🇻🇮🇵".
                var j = i
                while j < u.count, flags.contains(u[j].value) { j += 1 }
                for x in u[i..<j] { out.append((j - i) % 2 == 0 ? x : UnicodeScalar(x.value - 0x1F1E6 + 65) ?? x) }
                i = j
                continue
            }
            if let d = dressed(u[i].value) {
                out.append(d)
                if i + 1 < u.count, u[i + 1].value == 0xFE0F { i += 1 }
            } else { out.append(u[i]) }
            i += 1
        }
        return String(out)
    }

    private static let grownUp = Rx("adult|xxx|porn|\\b18\\s*\\+|\\+\\s*18\\b", caseInsensitive: true)

    /// A category that isn't for everyone who may be looking: what's in it is only shown to those who open it.
    static func isForAdults(_ group: String) -> Bool { grownUp.first(simple(group)) != nil }

    /// Ordinary letters for raised ones too, for searching: "ⱽᴵᴾ" is found by "vip".
    static func simple(_ s: String) -> String { plain(Substring(letters(s))).text }

    /// Lower-case and ordinary letters, accents removed, for search.
    static func fold(_ s: String) -> String { simple(s).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased() }

    /// What a name is sorted by: like `fold`, and with numbers in the order people count them, so SPORT 2 comes before SPORT 10.
    static func inLine(_ s: String) -> String {
        let f = fold(s).drop { !$0.isLetter && !$0.isNumber }
        guard f.utf8.contains(where: { $0 >= 48 && $0 <= 57 }) else { return String(f) }
        var out = "", digits = ""
        func number() { if !digits.isEmpty { out += String(repeating: "0", count: max(0, 6 - digits.count)) + digits; digits = "" } }
        for c in f { if c.isASCII, c.isNumber { digits.append(c) } else { number(); out.append(c) } }
        number()
        return out
    }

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

    /// What packages are sold as. These words are never left out, wherever a provider puts them.
    private static let packages: Set<String> = ["VIP", "PPV", "24/7"]
    static func sold(_ tag: String) -> Bool { packages.contains(tag) }

    /// Codes that can stand in front of a category without any sign after them, because they aren't words: "UK SPORT".
    private static let sure: Set<String> = ["UK", "US", "USA", "CA", "AU", "NZ", "IE", "DE", "FR", "ES", "PT", "NL", "GR", "CY", "TR", "PL", "RO", "BG", "HU", "CZ", "SK", "RS", "HR", "DK", "FI", "PK", "BD", "BR", "MX", "AE", "UAE", "KSA",
                                            "GER", "FRA", "ITA", "ESP", "POR", "POL", "TUR", "SWE", "NOR", "DEN", "FIN", "NED", "BEL", "SUI", "AUT", "GRE", "GRC", "ROM", "BUL", "HUN", "CZE", "SRB", "CRO", "ALB", "RUS", "UKR", "IRL", "CAN", "AUS", "IND", "PAK", "BRA", "MEX", "ARG"]

    /// The country a code stands for: "GB" for "UK". Nothing for regions and languages.
    static func iso(_ place: String) -> String? { places[place].flatMap { $0.count == 2 ? $0 : nil } }

    /// The flag for a code, or nothing for regions and languages.
    static func flag(_ place: String) -> String? {
        guard let iso = places[place], iso.count == 2 else { return nil }
        return String(String.UnicodeScalarView(iso.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }))
    }

    /// Which language the films of a category are in, as far as a code in its name says so: "VOD | DE - ACTION" is "DE", and so is the
    /// "DE" in front of a film. English is "EN" wherever it's spoken.
    static func tongue(_ codes: String) -> String {
        for w in codes.split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
            let c = String(w).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            guard c.count >= 2, c == c.uppercased(), let iso = places[c], !packages.contains(c) else { continue }
            return ["GB", "US", "CA", "AU", "NZ", "IE"].contains(iso) ? "EN" : iso.isEmpty ? c : iso
        }
        return ""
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
        var sold = Sold()
        var p = channel(letters(name), &sold)
        let said = sold.all
        // A name that is nothing but signs already has them as its title.
        if !said.isEmpty, !Set(said).isSubset(of: p.title.split(separator: " ").map(String.init)) { p.tags = said + p.tags }
        return p
    }

    /// VIP and the like, as they were found around a name.
    private struct Sold {
        var front: [String] = [], behind: [String] = []
        /// VIP came before any country: "VIP| UK: SPORT".
        var leads = false
        /// There was no name, only signs.
        var alone = false
        var all: [String] { front + behind.filter { !front.contains($0) } }
    }

    private static func channel(_ name: String, _ sold: inout Sold) -> NameParts {
        var s = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let heading = isHeading(s)
        if heading { s = s.trimmingCharacters(in: CharacterSet(charactersIn: String(Array(rules)) + " ")) }
        var p = take(s, dashes: false, &sold)
        p.isHeading = heading
        if heading { p.wholeAgain() }
        if p.title.isEmpty {
            sold.alone = true
            let said = sold.all.joined(separator: " ")
            if p.tags.first == "4K" { p.title = said.isEmpty ? "4K Ultra HD" : said + " 4K Ultra HD" }
            else if p.tags.isEmpty { p.title = !said.isEmpty ? said : heading ? "Channels" : name }
            else { p.title = (sold.all + p.tags).joined(separator: " ") }
            if !heading { p.tags = [] }
        }
        return p
    }

    /// "VIP", and those that go one better: "VIP+", "VVIP".
    private static func vip(_ word: String) -> Bool {
        let w = word.trimmingCharacters(in: CharacterSet(charactersIn: "()[]+")).uppercased()
        return w == "VIP" || w == "VVIP"
    }

    /// Whether a category is sold as VIP, however that's written.
    static func isVip(_ category: String) -> Bool { isVip(self.category(category)) }
    static func isVip(_ p: NameParts) -> Bool { p.place == "VIP" || p.title.split(separator: " ").contains { vip(String($0)) } }

    /// "UK Sport" for the UK's "Sport VIP".
    static func withoutVip(_ p: NameParts) -> String {
        let words = p.title.split(separator: " ").map(String.init).filter { !vip($0) }
        let title = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–"))
        if title.isEmpty { return country(p.place) }
        return p.place.isEmpty || words.contains(p.place) ? title : p.place + " " + title
    }

    /// Categories shout less than channels do: "ENTERTAINMENT" becomes "Entertainment".
    static func category(_ original: String) -> NameParts {
        // "V.I.P", "V I P" and "Vip" are all VIP.
        let plain = letters(original)
        // Asking for a pattern takes long, and only a few have these letters.
        let name = !plain.utf8.contains(where: { $0 | 0x20 == 118 }) || !plain.utf8.contains(where: { $0 | 0x20 == 112 }) ? plain : plain.replacingOccurrences(of: #"(?<![\p{L}\p{N}])[Vv][. _-]?[Ii][. _-]?[Pp](?![\p{L}\p{N}])\.?"#, with: "VIP", options: .regularExpression)
        var sold = Sold()
        let flagged = flagInFront(name.trimmingCharacters(in: .whitespacesAndNewlines))
        let bare = withoutOrnaments(flagged?.rest ?? name)
        var p = channel(bare.isEmpty ? name : bare, &sold)
        if let flagged, flag(p.place) == nil { p.place = flagged.place }
        p.title = calm(p.title)
        // "Sport (Live Events)" may stand beside "Sport".
        p.wholeAgain()
        return packaged(p, sold)
    }

    /// "🇬🇧 SPORT": the flag's country and what follows it.
    private static func flagInFront(_ s: String) -> (place: String, rest: String)? {
        guard let u = s.first?.unicodeScalars, u.count == 2, u.allSatisfy({ (0x1F1E6...0x1F1FF).contains($0.value) }) else { return nil }
        let iso = String(String.UnicodeScalarView(u.compactMap { UnicodeScalar($0.value - 0x1F1E6 + 65) }))
        // AR is Arabic.
        let code = iso == "GB" ? "UK" : iso == "AR" ? "ARG" : iso
        let rest = s.dropFirst().drop { $0 == " " || $0 == "-" || $0 == ":" || bars.contains($0) }
        return flag(code) == nil || rest.isEmpty ? nil : (code, String(rest))
    }

    /// Stars, crowns and other little pictures around a category's name.
    private static func withoutOrnaments(_ s: String) -> String {
        func ornament(_ c: Character) -> Bool {
            c == " " || c == "#" || c == "*" || c == "_" || c == "•"
                || c.unicodeScalars.allSatisfy { ($0.properties.generalCategory == .otherSymbol && !(0x1F1E6...0x1F1FF).contains($0.value)) || $0.value == 0xFE0F || $0.value == 0x200D }
        }
        let t = s.drop(while: ornament)
        return String(t.prefix(t.count - t.reversed().prefix(while: ornament).count))
    }

    /// Keeps what a package is sold as in its name. "VIP| UK: SPORT" and "VIP UK SPORT" are VIP packages, with a flag;
    /// "UK| SPORT ⱽᴵᴾ" is one of the UK's, called Sport VIP.
    private static func packaged(_ whole: NameParts, _ sold: Sold) -> NameParts {
        var p = whole
        let words = p.title.split(separator: " ").map(String.init)
        // In front without any sign after it, and not after a country: "VIP UK SPORT".
        let plain = !sold.leads && p.place.isEmpty && words.first.map(vip) == true
        if sold.leads || plain {
            let head = plain ? words[0].uppercased() : "VIP"
            var rest = words
            if plain || (sold.alone && rest.first == "VIP") { rest.removeFirst() }
            while let f = rest.first, f == "-" || f == "–" { rest.removeFirst() }
            var land = p.place
            if land.isEmpty, let f = rest.first, sure.contains(f) { land = f }
            let also = sold.all.filter { $0 != "VIP" && !rest.contains($0) }
            // The country's code goes in front, unless the name already says where it's from.
            let from = !land.isEmpty && !rest.isEmpty && !rest.contains(land) ? [land] : []
            p.title = ([head] + from + also + rest).joined(separator: " ")
            p.place = "VIP"; p.land = land
            return p
        }
        if sold.alone { return p }
        let front = sold.front.filter { !words.contains($0) }
        // With nothing else in front, it's the kind of package that it is: "PPV| EVENTS".
        if p.place.isEmpty && front.count == 1 && sold.behind.isEmpty { p.place = front[0]; return p }
        p.title = (front + [p.title] + sold.behind.filter { !words.contains($0) && !front.contains($0) }).joined(separator: " ")
        // "SUPER VIP" and "SPORT ⱽᴵᴾ" are VIP packages too, when no country has them.
        if p.place.isEmpty && p.title.split(separator: " ").contains(where: { vip(String($0)) }) { p.place = "VIP" }
        return p
    }

    /// Whose flag a category flies.
    static func pin(_ p: NameParts) -> String { p.land.isEmpty ? p.place : p.land }

    static func film(_ original: String) -> NameParts {
        let name = letters(original)
        var s = Substring(name.trimmingCharacters(in: .whitespacesAndNewlines)), year = ""
        // "(2024)" goes to its own place, wherever it stands after the title.
        if let r = s.range(of: #"\s*[\(\[]((19|20)\d\d)[\)\]]"#, options: [.regularExpression, .backwards]), r.lowerBound > s.startIndex {
            year = String(s[r].filter(\.isNumber))
            s = Substring(String(s[..<r.lowerBound]) + String(s[r.upperBound...]))
        }
        var sold = Sold()
        var p = take(String(s), dashes: true, &sold)
        p.year = year
        if p.title.isEmpty { p.title = name; p.tags = []; p.place = "" } else { p.tags = sold.all + p.tags }
        return p
    }

    private static func take(_ text: String, dashes: Bool, _ sold: inout Sold) -> NameParts {
        var rest = Substring(text), place = "", tags: [String] = []
        func note(_ q: String) { if !q.isEmpty && !tags.contains(q) { tags.append(q) } }
        var behind: [String] = []
        /// A kind of picture, or a word like VIP after the name.
        func after(_ q: String) { if !packages.contains(q) { note(q) } else if !behind.contains(q) { behind.append(q) } }

        // Up to two codes in front: "4K-UK| …", "VIP| NL: …".
        for _ in 0..<2 {
            guard let (codes, name) = front(rest, dashes: dashes), !name.isEmpty else { break }
            for c in codes {
                if let q = quality[c] { note(q) }
                else if packages.contains(c) { if c == "VIP" && place.isEmpty { sold.leads = true }; if !sold.front.contains(c) { sold.front.append(c) } }
                else if place.isEmpty || (places[place] == "" && places[c]?.isEmpty == false) { place = c == "EXYU" ? "EX-YU" : c }
            }
            rest = name
        }

        var words = rest.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" || $0 == "\t" })
        // Raised letters are decoration wherever they stand; ordinary ones only at the end.
        var kept: [Substring] = []
        for w in words {
            let (t, raised) = plain(w)
            if raised {
                let bare = t.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[]|-"))
                if let q = quality[bare] ?? quality[bare.trimmingCharacters(in: CharacterSet(charactersIn: "+"))] { note(q); continue }
                if packages.contains(bare) {
                    // "ⱽᴵᴾ UK SPORT": in front of everything.
                    if bare == "VIP" && kept.isEmpty && place.isEmpty { sold.leads = true; if !sold.front.contains(bare) { sold.front.append(bare) } } else { after(bare) }
                    continue
                }
                if let l = several(bare) { l.forEach(after); continue }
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
                l.forEach(after); words.removeLast()
            }
        }
        ending()
        var remark = ""
        if !dashes { remark = Self.remark(&words); if !remark.isEmpty { ending() } }
        sold.behind = behind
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
        let l = w.split(separator: "/").map { quality[String($0)] ?? ($0 == "VIP" || $0 == "PPV" ? String($0) : nil) }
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
