import Foundation
import CFNetwork

/// A message waiting for this device on the relay (ciphertext only).
struct RelayMessage { var id: String; var time: Int; var text: String }

/// Reads messages for this device from the public ntfy.sh relay. Messages are end-to-end encrypted by the
/// phone page; the relay only ever sees ciphertext. ntfy keeps messages for about 12 hours.
enum PairingRelay {
    static func poll(topic: String, since: String) async throws -> [RelayMessage] {
        let text = try await Http.text("https://ntfy.sh/\(topic)/json?poll=1&since=\(since.ifBlank("12h"))", timeout: 20)
        return text.split(separator: "\n").compactMap { line in
            guard let j = try? J.parse(String(line)), j["event"].str == "message", !j["message"].str.isBlank else { return nil }
            return RelayMessage(id: j["id"].str, time: j["time"].int(0), text: j["message"].str)
        }
    }
}

extension PairingRelay {
    /// Leaves an encrypted playlist where that TV looks for it.
    static func send(_ message: String, to topic: String) async throws {
        guard let u = URL(string: "https://ntfy.sh/\(topic)") else { return }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"; r.timeoutInterval = 25; r.httpBody = Data(message.utf8)
        let code: Int
        do { code = (try await Http.session.data(for: r).1 as? HTTPURLResponse)?.statusCode ?? 0 } catch { throw Http.friendly(error) }
        if code == 429 { throw UserFacingError("Too many tries. Wait a minute, then try again.") }
        if !(200..<300).contains(code) { throw UserFacingError("It couldn't be sent (\(code)). Try again in a minute.") }
    }
}

enum VpnState {
    case active, none, unknown

    var label: String {
        switch self {
        case .active: return "VPN on"
        case .none: return "No VPN"
        case .unknown: return "VPN unknown"
        }
    }
}

/// What the system will tell an app: whether traffic is going through a VPN tunnel interface.
/// Apple doesn't let apps see which VPN app, server or country is in use.
enum VpnMonitor {
    static func current() -> VpnState {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return .unknown }
        guard let scoped = settings["__SCOPED__"] as? [String: Any] else { return .none }
        let tunnels = ["tap", "tun", "ppp", "ipsec", "utun"]
        let active = scoped.keys.contains { key in tunnels.contains { key.lowercased().hasPrefix($0) } }
        return active ? .active : .none
    }
}

/// VPN services with apps in Apple's App Store (iPhone, and most also on Apple TV).
struct VpnApp: Identifiable {
    var name: String
    var note: String
    var featured: Bool
    var id: String { name }
    /// Opens App Store search for this app on iPhone/iPad.
    var searchUrl: URL? {
        URL(string: "itms-apps://search.itunes.apple.com/WebObjects/MZSearch.woa/wa/search?media=software&term=\(formEncode(name))")
    }
}

enum VpnApps {
    static let known: [VpnApp] = [
        VpnApp(name: "Surfshark", note: "Low-cost; one plan covers unlimited devices.", featured: true),
        VpnApp(name: "Proton VPN", note: "Has a free plan; paid plans unlock more countries.", featured: true),
        VpnApp(name: "Private Internet Access", note: "Low-cost long-term plans.", featured: true),
        VpnApp(name: "NordVPN", note: "Fast servers in many countries.", featured: true),
        VpnApp(name: "ExpressVPN", note: "Premium-priced; simple apps.", featured: false),
    ]
}
