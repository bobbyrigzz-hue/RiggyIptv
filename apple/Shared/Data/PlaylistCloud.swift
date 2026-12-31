import Foundation
import Security

/// What somebody's devices tell each other, in their own iCloud Keychain: that's where logins are safe, and only their devices can read it
/// (see Elsewhere). It can take a moment to answer, so it's asked away from the screen.
enum PlaylistCloud {
    private enum Shelf: String { case offers = "com.riggyiptv.app.playlists", midway = "com.riggyiptv.app.midway" }

    /// The playlists that are offered. Nothing when the phone doesn't say, as before it's unlocked for the first time.
    static func all() -> [Offer]? { read(.offers)?.compactMap { try? JSONDecoder().decode(Offer.self, from: $0) }.sorted { ($0.id, $0.by) < ($1.id, $1.by) } }
    static func put(_ o: Offer) { if let d = try? JSONEncoder().encode(o) { write(.offers, o.by + "|" + o.id, d) } }
    static func drop(_ o: Offer) { write(.offers, o.by + "|" + o.id, nil) }

    /// What was being watched on each device.
    static func midway() -> [Midway] { (read(.midway) ?? []).compactMap { try? JSONDecoder().decode(Midway.self, from: $0) } }
    static func put(_ m: Midway) { if let d = try? JSONEncoder().encode(m) { write(.midway, m.by, m.all.isEmpty ? nil : d) } }

    // MARK: the keychain

    private static func item(_ shelf: Shelf, _ name: String?) -> [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: shelf.rawValue, kSecAttrSynchronizable: true]
        if let name { q[kSecAttrAccount] = name }
        return q
    }

    private static func read(_ shelf: Shelf) -> [Data]? {
        #if targetEnvironment(simulator)
        if unsigned { return pretended.filter { $0.key.hasPrefix(shelf.rawValue + "/") }.map(\.value) }
        #endif
        var found: CFTypeRef?
        let answer = SecItemCopyMatching(item(shelf, nil).merging([kSecReturnData: true, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll]) { $1 } as CFDictionary, &found)
        if answer == errSecItemNotFound { return [] }
        guard answer == errSecSuccess, let list = found as? [[String: Any]] else { return nil }
        return list.compactMap { $0[kSecValueData as String] as? Data }
    }

    private static func write(_ shelf: Shelf, _ name: String, _ data: Data?) {
        #if targetEnvironment(simulator)
        if unsigned { pretended[shelf.rawValue + "/" + name] = data; return }
        #endif
        guard let data else { SecItemDelete(item(shelf, name) as CFDictionary); return }
        let answer = SecItemUpdate(item(shelf, name) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if answer == errSecItemNotFound { SecItemAdd(item(shelf, name).merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil) }
    }

    #if targetEnvironment(simulator)
    // Unsigned test builds have no Keychain in the simulator (see SecureStore).
    private static let unsigned = SecItemCopyMatching(item(.offers, nil) as CFDictionary, nil) == errSecMissingEntitlement
    private static var pretended: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: "simulator-icloud-others") as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "simulator-icloud-others") }
    }
    #endif
}
