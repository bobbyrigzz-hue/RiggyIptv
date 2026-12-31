#if DEBUG
import Foundation
import Security

/// Everything a user would miss. The version that's in the App Store writes it down, the new one is installed over it and writes it down
/// as well, and the two are compared (the set "update" in Tests/engine/run_ios.py). This file is built into both of them.
struct Belongings: Encodable {
    var playlists: [Playlist], history: [WatchEntry], favourites: [Favourite], settings: AppSettings, downloads: [DownloadRecord]
    /// How many more were begun or are waiting.
    var begun: Int
    /// The PIN is the one that was chosen, and phones that were linked still are.
    var pin: Bool, phone: String
    /// The key that everything is locked with is where it is on a real phone.
    var keychain: Bool

    @MainActor init(_ m: AppModel) {
        playlists = m.playlists; history = m.history; favourites = m.favourites; settings = m.settings
        downloads = DownloadManager.shared.records.filter(\.isDone); begun = DownloadManager.shared.records.count - downloads.count
        pin = m.checkPin(Self.code); phone = Pairing.identityToJson(m.pairing, since: "")
        keychain = SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: "com.riggyiptv.app.store", kSecAttrAccount: "data-key", kSecMatchLimit: kSecMatchLimitOne] as CFDictionary, nil) == errSecSuccess
    }
    static let code = "2468"

    func write(_ name: String) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(self).write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name))
    }
}
#endif
