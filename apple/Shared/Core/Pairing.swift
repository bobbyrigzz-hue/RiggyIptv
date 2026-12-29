import Foundation
import CryptoKit
import Security

/// "Add from phone": each TV has its own identity. The QR link carries a private relay topic and the
/// TV's public key (in the URL fragment, which browsers never send to servers). The phone page encrypts
/// the playlist for that key (ECDH P-256 + HKDF-SHA256 + AES-256-GCM); only this device can decrypt it.
/// Same scheme as the Android app and docs/add/pair.js.
struct PairingIdentity: Equatable {
    var topic: String
    var deviceCode: String
    var privateKeyRaw: Data
    /// Uncompressed P-256 point: 0x04 || X || Y (65 bytes).
    var publicKeyRaw: Data
}

struct RemotePlaylist {
    var type: String
    var name: String
    var server = ""
    var username = ""
    var password = ""
    var url = ""
    var epgUrl = ""
    /// The ids of what's a favourite on the phone it comes from.
    var favourites: [ContentKind: [String]] = [:]
    /// The channels among them were put in this order there.
    var ownOrder = false
}

enum Pairing {
    static let info = "riggyiptv-pairing-v1"
    private static let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")

    static func generate() -> PairingIdentity {
        let key = P256.KeyAgreement.PrivateKey()
        var topicBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, topicBytes.count, &topicBytes)
        let topic = "rgy" + Data(topicBytes).hex
        return PairingIdentity(topic: topic, deviceCode: deviceCode(for: topic),
                               privateKeyRaw: key.rawRepresentation, publicKeyRaw: key.publicKey.x963Representation)
    }

    static func deviceCode(for topic: String) -> String {
        let h = Array(SHA256.hash(data: Data(topic.utf8)))
        let chars = String((0..<8).map { alphabet[Int(h[$0]) % alphabet.count] })
        return "RIG-\(chars.prefix(4))-\(chars.suffix(4))"
    }

    /// Link for the QR code. Everything after '#' stays on the phone.
    static func link(pageUrl: String, _ id: PairingIdentity) -> String {
        "\(pageUrl)#t=\(id.topic)&k=\(Base64Url.encode(id.publicKeyRaw))&d=\(id.deviceCode)"
    }

    /// The TV that a link is for: "riggyiptv://tv#t=…&k=…&d=…", from the page that its QR code opens, or that page's own address.
    struct Television: Identifiable, Equatable { var topic: String; var publicKey: Data; var code: String; var id: String { topic } }
    static func television(_ link: String) -> Television? {
        guard let from = link.firstIndex(where: { $0 == "#" || $0 == "?" }) else { return nil }
        var v: [String: String] = [:]
        for part in link[link.index(after: from)...].split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { v[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
        }
        guard let topic = v["t"], topic.count == 35, topic.hasPrefix("rgy"), topic.dropFirst(3).allSatisfy({ "0123456789abcdef".contains($0) }),
              let key = v["k"].flatMap(Base64Url.decode), key.count == 65, key.first == 4, (try? P256.KeyAgreement.PublicKey(x963Representation: key)) != nil else { return nil }
        // What's shown is worked out from where it goes, whatever the link says.
        return Television(topic: topic, publicKey: key, code: deviceCode(for: topic))
    }

    /// What's sent to it: a playlist as the phone page sends it, and the ids of its favourites, as many as there's room for.
    /// One that was added from a file is only on this device.
    static func message(_ p: Playlist, for tv: Television, favourites: [Favourite] = []) throws -> String {
        var o: [String: Any] = ["name": p.name, "epg": p.epgUrl], along = favourites.filter { $0.ref.playlistId == p.id }
        switch p.type {
        case .xtream: o["type"] = "xtream"; o["server"] = p.source; o["username"] = p.username; o["password"] = p.password
        case .m3uUrl: o["type"] = "m3u"; o["url"] = p.source
        case .m3uFile: throw UserFacingError("This playlist was added from a file, so it can't be sent. Add its link on the TV instead.")
        }
        while true {
            func ids(_ k: ContentKind) -> String { along.filter { $0.ref.kind == k && !$0.ref.id.contains(",") }.map(\.ref.id).joined(separator: ",") }
            if !along.isEmpty { o["fav"] = ["live": ids(.live), "movie": ids(.movie), "series": ids(.series)]; o["order"] = true } else { o["fav"] = nil; o["order"] = nil }
            let m = try encrypt(for: tv.publicKey, plaintext: jsonString(o))
            if m.count <= 4000 { return m }
            if along.isEmpty { throw UserFacingError("This playlist's link is too long to send.") }
            along.removeLast(max(1, along.count / 6))
        }
    }

    private static func symmetricKey(_ secret: SharedSecret) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(count: 32), sharedInfo: Data(info.utf8), outputByteCount: 32)
    }

    /// Decrypts a relay message {"v":1,"epk":..,"iv":..,"ct":..} into the playlist JSON text.
    static func decrypt(_ id: PairingIdentity, message: String) throws -> String {
        let m = try J.parse(message)
        guard m["v"].int(0) == 1 else { throw UserFacingError("Unsupported message version.") }
        guard let epk = Base64Url.decode(m["epk"].str), let iv = Base64Url.decode(m["iv"].str),
              let ct = Base64Url.decode(m["ct"].str), ct.count > 16 else { throw UserFacingError("Invalid message.") }
        do {
            let priv = try P256.KeyAgreement.PrivateKey(rawRepresentation: id.privateKeyRaw)
            let pub = try P256.KeyAgreement.PublicKey(x963Representation: epk)
            let key = symmetricKey(try priv.sharedSecretFromKeyAgreement(with: pub))
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: ct.dropLast(16), tag: ct.suffix(16))
            let plain = try AES.GCM.open(box, using: key)
            return String(decoding: plain, as: UTF8.self)
        } catch {
            throw UserFacingError("A message for this device couldn't be decrypted.")
        }
    }

    /// Same scheme as the phone page; used for self-checks.
    static func encrypt(for publicKeyRaw: Data, plaintext: String) throws -> String {
        let eph = P256.KeyAgreement.PrivateKey()
        let tv = try P256.KeyAgreement.PublicKey(x963Representation: publicKeyRaw)
        let key = symmetricKey(try eph.sharedSecretFromKeyAgreement(with: tv))
        let sealed = try AES.GCM.seal(Data(plaintext.utf8), using: key)
        return jsonString([
            "v": 1,
            "epk": Base64Url.encode(eph.publicKey.x963Representation),
            "iv": Base64Url.encode(Data(sealed.nonce)),
            "ct": Base64Url.encode(sealed.ciphertext + sealed.tag),
        ])
    }

    static func parsePlaylist(_ json: String) throws -> RemotePlaylist {
        let o = try J.parse(json)
        let type = o["type"].str.lowercased()
        guard type == "xtream" || type == "m3u" else { throw UserFacingError("The phone sent an unknown playlist type.") }
        var r = RemotePlaylist(type: type, name: o["name"].str.trimmed.take(60), server: o["server"].str.trimmed,
                               username: o["username"].str.trimmed, password: o["password"].str,
                               url: o["url"].str.trimmed, epgUrl: o["epg"].str.trimmed)
        if type == "xtream" && (r.server.isBlank || r.username.isBlank || r.password.isBlank) {
            throw UserFacingError("The phone sent an Xtream playlist without a server, username or password.")
        }
        if type == "m3u" && !XtreamUrls.hasScheme(r.url) { throw UserFacingError("The phone sent an invalid playlist link.") }
        for (name, kind) in [("live", ContentKind.live), ("movie", .movie), ("series", .series)] {
            var seen = Set<String>()
            let ids = o["fav"][name].str.components(separatedBy: ",").map(\.trimmed).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(2_000)
            if !ids.isEmpty { r.favourites[kind] = Array(ids) }
        }
        r.ownOrder = o["order"].str == "true"
        return r
    }

    static func identityToJson(_ id: PairingIdentity, since: String) -> String {
        jsonString(["topic": id.topic, "code": id.deviceCode, "priv": Base64Url.encode(id.privateKeyRaw),
                    "pub": Base64Url.encode(id.publicKeyRaw), "since": since])
    }

    static func identityFromJson(_ text: String) -> (PairingIdentity, String)? {
        guard let o = try? J.parse(text), let priv = Base64Url.decode(o["priv"].str),
              let pub = Base64Url.decode(o["pub"].str), !o["topic"].str.isBlank else { return nil }
        let topic = o["topic"].str
        let id = PairingIdentity(topic: topic, deviceCode: o["code"].str.ifBlank(deviceCode(for: topic)),
                                 privateKeyRaw: priv, publicKeyRaw: pub)
        return (id, o["since"].str)
    }
}
