import Foundation
import CryptoKit
import Security

/// Encrypted storage on the phone: what's saved is sealed with AES-GCM before it's written, with a random AES-256 key that the Keychain
/// keeps. It gets to somebody's next phone with their own backup, and the key with their iCloud Keychain (see KeyRing).
final class SecureStore {
    static let shared = SecureStore()
    private let defaults = UserDefaults.standard
    private let prefix = KeyRing.kept
    private let lock = NSLock()
    private var known: SymmetricKey?
    /// There's none as long as the phone doesn't give it, as after a restart until it's unlocked for the first time. Nothing is read or
    /// written then: a new key in its place would make everything that's there unreadable for good.
    private var key: SymmetricKey? {
        lock.lock(); defer { lock.unlock() }
        if known == nil { known = ring.key().map(SymmetricKey.init(data:)) }
        return known
    }
    private lazy var ring = KeyRing(
        chest: Self.chest,
        shelf: .init(names: { [defaults] in Array(defaults.dictionaryRepresentation().keys) }, read: { [defaults] in defaults.string(forKey: $0) },
                     write: { [defaults] in if let v = $1 { defaults.set(v, forKey: $0) } else { defaults.removeObject(forKey: $0) } }),
        called: { SHA256.hash(data: $0).prefix(8).map { String(format: "%02x", $0) }.joined() },
        fresh: { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } })

    /// What was saved on the phone before this one is there, and only its key hasn't come yet.
    var waits: Bool { lock.lock(); defer { lock.unlock() }; return ring.waits }
    /// Takes that back if the key has come by now, in place of everything here.
    func comeBack() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let k = ring.comeBack() else { return false }
        known = SymmetricKey(data: k)
        return true
    }

    func read(_ name: String) -> String? {
        guard let b64 = defaults.string(forKey: prefix + name), let data = Data(base64Encoded: b64),
              let box = try? AES.GCM.SealedBox(combined: data), let key,
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return String(decoding: plain, as: UTF8.self)
    }

    func write(_ name: String, _ value: String) {
        guard let key, let sealed = try? AES.GCM.seal(Data(value.utf8), using: key), let combined = sealed.combined else { return }
        defaults.set(combined.base64EncodedString(), forKey: prefix + name)
    }

    /// The same protection for bigger things kept in files (the saved channel and film lists).
    func seal(_ data: Data) -> Data? { key.flatMap { try? AES.GCM.seal(data, using: $0).combined } }
    func unseal(_ data: Data) -> Data? {
        guard let box = try? AES.GCM.SealedBox(combined: data), let key else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    func delete(_ name: String) { defaults.removeObject(forKey: prefix + name) }

    /// Erases every stored value and the key itself.
    func wipe() {
        lock.lock(); defer { lock.unlock() }
        ring.forget()
        known = nil
    }

    // MARK: the Keychain

    private static let chest: KeyRing.Chest = {
        #if targetEnvironment(simulator)
        // Unsigned test builds have no Keychain in the simulator: the keys are kept with everything else there, so that saved things can be
        // tested all the same.
        if SecItemCopyMatching(item(KeyRing.local, false) as CFDictionary, nil) == errSecMissingEntitlement {
            let d = UserDefaults.standard
            func at(_ name: String, _ across: Bool) -> String { across ? "simulator-icloud-" + name : "simulator-key" }
            return .init(read: { hides && $1 ? .none : d.data(forKey: at($0, $1)).map { .key($0) } ?? .none }, put: { d.set($2, forKey: at($0, $1)); return true }, loosen: { _ in }, remove: { d.removeObject(forKey: at($0, $1)) })
        }
        #endif
        return .init(
            read: { name, across in
                if hides && across { return .none }
                var found: CFTypeRef?
                let answer = SecItemCopyMatching(item(name, across).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
                if answer == errSecSuccess, let d = found as? Data, d.count == 32 { return .key(d) }
                // Only when there's really none: not when the phone can't say.
                return answer == errSecItemNotFound || answer == errSecSuccess ? .none : .shut
            },
            put: { name, across, key in
                // Not only for this phone: with one held next to the other, or a backup on a computer, it goes along to the next.
                SecItemDelete(item(name, across) as CFDictionary)
                return SecItemAdd(item(name, across).merging([kSecValueData: key, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil) == errSecSuccess
            },
            loosen: { name in _ = SecItemUpdate(item(name, false) as CFDictionary, [kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock] as CFDictionary) },
            remove: { name, across in SecItemDelete(item(name, across) as CFDictionary) })
    }()
    private static func item(_ name: String, _ across: Bool) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.riggyiptv.app.store", kSecAttrAccount: name, kSecAttrSynchronizable: across]
    }

    #if DEBUG
    /// For the tests: iCloud hasn't brought the key yet.
    nonisolated(unsafe) static var hides = false
    /// This is somebody's next phone from now on: what was saved is there, and the key that was only in the phone before isn't.
    static func pretendNext(late: Bool) { chest.remove(KeyRing.local, false); hides = late }
    /// How the key is kept: here, and in iCloud.
    static func report() -> String {
        func at(_ name: String, _ across: Bool) -> String {
            var a: CFTypeRef?
            guard SecItemCopyMatching(item(name, across).merging([kSecReturnAttributes: true]) { $1 } as CFDictionary, &a) == errSecSuccess, let d = a as? [String: Any] else { return "none" }
            return (d[kSecAttrAccessible as String] as? String) == (kSecAttrAccessibleAfterFirstUnlock as String) ? "comes along" : "stays here"
        }
        let id = UserDefaults.standard.string(forKey: KeyRing.note) ?? ""
        return "the phone's own \(at(KeyRing.local, false)), iCloud's \(at(KeyRing.local + "-" + id, true))"
    }
    #else
    private static let hides = false
    #endif
}
