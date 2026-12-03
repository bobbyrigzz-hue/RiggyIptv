import Foundation

enum AppInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
    /// The "Add from phone" page (GitHub Pages), set at build time in Info.plist.
    static var pairingPageUrl: String {
        (Bundle.main.object(forInfoDictionaryKey: "RiggyPairingPageURL") as? String)
            .flatMap { $0.isBlank ? nil : $0 } ?? "https://bobbyrigzz-hue.github.io/RiggyIptv/add/"
    }
}

/// Network access. Error messages never contain the address, because Xtream URLs include passwords.
enum Http {
    static let userAgent = "RiggyIPTV/\(AppInfo.version) (Apple)"

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 600
        c.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Encoding": "gzip"]
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    private static func request(_ url: String, timeout: TimeInterval) throws -> URLRequest {
        guard let u = URL(string: url.trimmed), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw UserFacingError("That address isn't valid. It should start with http:// or https://")
        }
        var r = URLRequest(url: u)
        r.timeoutInterval = timeout
        return r
    }

    static func data(_ url: String, timeout: TimeInterval = 45) async throws -> Data {
        do {
            let (data, resp) = try await session.data(for: request(url, timeout: timeout))
            try check(resp)
            return data
        } catch {
            throw friendly(error)
        }
    }

    static func text(_ url: String, timeout: TimeInterval = 45) async throws -> String {
        String(decoding: try await data(url, timeout: timeout), as: UTF8.self)
    }

    /// Downloads to a temporary file owned by the caller (delete it when done).
    static func download(_ url: String, timeout: TimeInterval = 120) async throws -> URL {
        do {
            let (tmp, resp) = try await session.download(for: request(url, timeout: timeout))
            try check(resp)
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: tmp, to: dst)
            return dst
        } catch {
            throw friendly(error)
        }
    }

    private static func check(_ resp: URLResponse) throws {
        guard let h = resp as? HTTPURLResponse else { return }
        let code = h.statusCode
        if (200..<300).contains(code) { return }
        switch code {
        case 401, 403: throw UserFacingError("The server refused access (HTTP \(code)). Check your login details, or that your subscription is active.")
        case 404: throw UserFacingError("The server couldn't find that (HTTP 404). Check the address.")
        case 500...599: throw UserFacingError("The server had a problem (HTTP \(code)). Try again in a moment.")
        default: throw UserFacingError("The server answered with an error (HTTP \(code)).")
        }
    }

    static func friendly(_ error: Error) -> Error {
        if error is UserFacingError || error is CancellationError { return error }
        guard let u = error as? URLError else { return UserFacingError("Connection problem. Try again in a moment.") }
        switch u.code {
        case .cancelled: return CancellationError()
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return UserFacingError("No internet connection. Check the network and try again.")
        case .timedOut: return UserFacingError("The server took too long to answer. Try again in a moment.")
        case .cannotFindHost, .dnsLookupFailed: return UserFacingError("The server address couldn't be found. Check it for typos.")
        case .cannotConnectToHost: return UserFacingError("Couldn't connect to the server. Check the address and port.")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            return UserFacingError("A secure connection to the server failed. If your provider gave an http:// address, use that.")
        case .appTransportSecurityRequiresSecureConnection:
            return UserFacingError("This server only works over a secure (https) connection on iPhone. Ask your provider for an https address.")
        default: return UserFacingError("Connection problem (\(u.code.rawValue)). Try again in a moment.")
        }
    }
}
