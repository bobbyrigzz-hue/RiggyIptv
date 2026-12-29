import Foundation

/// How large subtitles are.
enum WordSize: String, Codable, CaseIterable {
    case small, normal, large, largest
    var label: String { self == .largest ? "Very large" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var times: Double { switch self { case .small: return 0.8; case .normal: return 1; case .large: return 1.3; case .largest: return 1.6 } }
}

/// Subtitles that were turned on: their language ("en"; nothing when it isn't said) and what they're called besides.
struct SubtitleChoice: Equatable {
    var language = ""
    var name = ""

    init(language: String = "", name: String = "") { self.language = language; self.name = name }
    init(saved: String) {
        let parts = saved.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        language = String(parts[0]); name = parts.count > 1 ? String(parts[1]) : ""
    }
    var saved: String { language + "|" + name }

    /// Those of another film or episode that are most like them: the same ones, or others in that language.
    func best(of all: [(id: Int, language: String, name: String)]) -> Int? {
        if let same = all.first(where: { $0.language == language && $0.name == name }) { return same.id }
        if language.isEmpty { return all.count == 1 ? all[0].id : nil }
        return all.first { $0.language == language }?.id
    }
}

enum Languages {
    /// "eng", "en-GB" and "EN" are all "en". Films and channels name their languages with three letters, some of them in two ways.
    static func short(_ code: String) -> String {
        let c = code.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        if c.count == 2 { return c }
        return c.count == 3 ? known[c] ?? (["und", "mul", "zxx", "mis", "qaa"].contains(c) ? "" : c) : ""
    }

    /// "el" is "Greek".
    static func name(_ code: String) -> String {
        guard let n = Locale(identifier: "en").localizedString(forLanguageCode: code), !n.isEmpty else { return code.uppercased() }
        return n
    }

    private static let known: [String: String] = {
        var out: [String: String] = [:]
        let all = "eng en ell el gre el deu de ger de fra fr fre fr ita it spa es por pt rus ru tur tr ara ar nld nl dut nl pol pl ron ro rum ro bul bg hun hu ces cs cze cs slk sk slo sk slv sl hrv hr srp sr bos bs mkd mk mac mk sqi sq alb sq swe sv nor no nob nb nno nn dan da fin fi isl is ice is est et lav lv lit lt ukr uk bel be heb he fas fa per fa urd ur hin hi ben bn pan pa tam ta tel te mal ml kan kn mar mr guj gu zho zh chi zh jpn ja kor ko vie vi tha th ind id msa ms may ms fil tl tgl tl kat ka geo ka hye hy arm hy aze az kaz kk uzb uz kur ku cat ca eus eu baq eu glg gl gle ga cym cy wel cy afr af swa sw amh am som so"
        let words = all.split(separator: " ").map(String.init)
        for i in stride(from: 0, to: words.count - 1, by: 2) { out[words[i]] = words[i + 1] }
        return out
    }()
}
