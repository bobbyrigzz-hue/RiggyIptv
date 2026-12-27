import Foundation

/// What a provider's message says, however it's written: "Host: http://tv.example:8080, User: maria, Pass: 1234", or a link
/// that has all of it.
struct ProviderText: Equatable {
    var server = ""
    var username = ""
    var password = ""
    /// A playlist's link, when there's no login.
    var link = ""

    static func read(_ text: String) -> ProviderText? {
        var found = ProviderText()
        let links = all(#"https?://[^\s<>"'|,;()\[\]]+"#, in: text).map { $0[0].trimmingCharacters(in: CharacterSet(charactersIn: ".*_")) }
        for l in links {
            if let x = XtreamUrls.parseGetPhpLink(l.replacingOccurrences(of: "/player_api.php", with: "/get.php").replacingOccurrences(of: "/xmltv.php", with: "/get.php")) {
                return ProviderText(server: x.server, username: x.username, password: x.password)
            }
        }
        // A name for it, a colon or an equals sign, and the thing itself.
        func said(_ names: String) -> String {
            for m in all(#"(?:^|[^\p{L}\p{N}])(?:"# + names + #")\s*[^\p{L}\p{N}\s:=]*\s*[:=]+[\s*_]*([^\s|,;]+)"#, in: text) {
                let v = m[1].trimmingCharacters(in: CharacterSet(charactersIn: "*_`\"'<>"))
                if !v.isEmpty { return v }
            }
            return ""
        }
        found.username = said("user\\s*name|user|login|usr|benutzer(?:name)?|utilisateur|usuario|usuário|gebruikersnaam|όνομα χρήστη|χρήστης")
        found.password = said("pass\\s*word|pass|pwd|pw|passwort|mot de passe|contraseña|clave|senha|wachtwoord|κωδικός")
        let host = said("server\\s*(?:url|address|adres)?|host\\s*(?:name|url)?|dns|portal\\s*(?:url)?|url|address|domain|serveur|servidor|διεύθυνση")
        if !found.username.isEmpty, !found.password.isEmpty {
            found.server = host.contains(".") ? host : links.first ?? ""
            // Only the address itself.
            if let r = found.server.range(of: "://"), let slash = found.server[r.upperBound...].firstIndex(of: "/") { found.server = String(found.server[..<slash]) }
            return found.server.isEmpty ? nil : found
        }
        if let l = links.first(where: { $0.lowercased().contains(".m3u") }) ?? (links.count == 1 && text.trimmed == links[0] && links[0].contains("/") && links[0].split(separator: "/").count > 2 ? links[0] : nil) { return ProviderText(link: l) }
        return nil
    }

    private static func all(_ pattern: String, in text: String) -> [[String]] {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines]) else { return [] }
        let t = text as NSString
        return r.matches(in: text, range: NSRange(location: 0, length: t.length)).map { m in (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : t.substring(with: m.range(at: $0)) } }
    }
}
