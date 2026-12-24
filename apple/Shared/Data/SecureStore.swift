import Foundation
import CryptoKit
import Security

/// Encrypted on-device storage. A random AES-256 key lives in the Keychain (this device only); data is
/// sealed with AES-GCM before it is written. Nothing leaves the device.
final class SecureStore {
    private let defaults = UserDefaults.standard
    private let prefix = "rgy.v1."
    private let service = "com.riggyiptv.app.store"
    private let account = "data-key"
    private lazy var key: SymmetricKey = loadOrCreateKey()

    func read(_ name: String) -> String? {
        guard let b64 = defaults.string(forKey: prefix + name), let data = Data(base64Encoded: b64),
              let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return String(decoding: plain, as: UTF8.self)
    }

    func write(_ name: String, _ value: String) {
        guard let sealed = try? AES.GCM.seal(Data(value.utf8), using: key), let combined = sealed.combined else { return }
        defaults.set(combined.base64EncodedString(), forKey: prefix + name)
    }

    /// The same protection for bigger things kept in files (the saved channel and film lists).
    func seal(_ data: Data) -> Data? { try? AES.GCM.seal(data, using: key).combined }
    func unseal(_ data: Data) -> Data? {
        guard let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    func delete(_ name: String) { defaults.removeObject(forKey: prefix + name) }

    /// Erases every stored value and the key itself.
    func wipe() {
        for k in defaults.dictionaryRepresentation().keys where k.hasPrefix(prefix) { defaults.removeObject(forKey: k) }
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account] as CFDictionary)
        key = loadOrCreateKey()
    }

    private func loadOrCreateKey() -> SymmetricKey {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
            kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let d = item as? Data, d.count == 32 {
            return SymmetricKey(data: d)
        }
        #if targetEnvironment(simulator)
        // Unsigned test builds have no Keychain in the simulator; keep a throwaway key so saved things can be tested.
        if let d = defaults.data(forKey: "simulator-key") { return SymmetricKey(data: d) }
        #endif
        let newKey = SymmetricKey(size: .bits256)
        let raw = newKey.withUnsafeBytes { Data($0) }
        #if targetEnvironment(simulator)
        defaults.set(raw, forKey: "simulator-key")
        #endif
        let add: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
            kSecValueData: raw, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account] as CFDictionary)
        SecItemAdd(add as CFDictionary, nil)
        return newKey
    }
}
