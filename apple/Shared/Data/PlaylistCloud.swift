import Foundation
import Security

/// Playlists in somebody's own iCloud Keychain, where their logins are safe and only their devices can read them (see Elsewhere).
/// It can take a moment to answer, so it's asked away from the screen.
enum PlaylistCloud {
    private static let service = "com.riggyiptv.app.playlists"
    private static func item(_ name: String?) -> [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrSynchronizable: true]
        if let name { q[kSecAttrAccount] = name }
        return q
    }
    private static func name(_ o: Offer) -> String { o.by + "|" + o.id }

    /// Nothing when the phone doesn't say, as before it's unlocked for the first time.
    static func all() -> [Offer]? {
        #if targetEnvironment(simulator)
        if unsigned { return pretended.compactMap { try? JSONDecoder().decode(Offer.self, from: $0.value) }.sorted { $0.id < $1.id } }
        #endif
        var found: CFTypeRef?
        let answer = SecItemCopyMatching(item(nil).merging([kSecReturnData: true, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll]) { $1 } as CFDictionary, &found)
        if answer == errSecItemNotFound { return [] }
        guard answer == errSecSuccess, let list = found as? [[String: Any]] else { return nil }
        return list.compactMap { ($0[kSecValueData as String] as? Data).flatMap { try? JSONDecoder().decode(Offer.self, from: $0) } }.sorted { $0.id < $1.id }
    }

    static func put(_ o: Offer) {
        guard let data = try? JSONEncoder().encode(o) else { return }
        #if targetEnvironment(simulator)
        if unsigned { pretended[name(o)] = data; return }
        #endif
        let answer = SecItemUpdate(item(name(o)) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if answer == errSecItemNotFound { SecItemAdd(item(name(o)).merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil) }
    }

    static func drop(_ o: Offer) {
        #if targetEnvironment(simulator)
        if unsigned { pretended[name(o)] = nil; return }
        #endif
        SecItemDelete(item(name(o)) as CFDictionary)
    }

    #if targetEnvironment(simulator)
    // Unsigned test builds have no Keychain in the simulator (see SecureStore).
    private static let unsigned = SecItemCopyMatching(item(nil) as CFDictionary, nil) == errSecMissingEntitlement
    private static var pretended: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: "simulator-icloud-playlists") as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "simulator-icloud-playlists") }
    }
    #endif
}
