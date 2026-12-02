import Foundation
import CryptoKit

enum PlaylistType: String, Codable {
    case xtream, m3uUrl, m3uFile

    var label: String {
        switch self {
        case .xtream: return "Xtream Codes"
        case .m3uUrl: return "M3U playlist"
        case .m3uFile: return "M3U file"
        }
    }
}

enum ContentKind: String, Codable { case live, movie, series, episode, catchup }

/// Live stream container to request from Xtream servers. Auto follows the account's allowed formats.
enum LiveFormat: String, Codable, CaseIterable {
    case auto, ts, hls
    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .ts: return "MPEG-TS (.ts)"
        case .hls: return "HLS (.m3u8)"
        }
    }
}

struct Playlist: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var type: PlaylistType
    /// Xtream server address, M3U URL, or (for m3uFile) the private file name inside app storage.
    var source: String
    var username: String = ""
    var password: String = ""
    /// Optional XMLTV address entered by the user. Empty = use the provider's guide if it has one.
    var epgUrl: String = ""
    var addedAt: Int = 0
    /// Account expiry reported by an Xtream server, epoch ms. 0 = unknown / unlimited.
    var expiresAt: Int = 0
    /// Guide address advertised inside an M3U header (url-tvg / x-tvg-url).
    var advertisedEpgUrl: String = ""

    var isInsecureHttp: Bool { type != .m3uFile && source.trimmed.hasPrefixCI("http://") }
}

/// A reference to something playable or browsable. Stream URLs for Xtream items are rebuilt from the
/// playlist credentials when needed, so URLs containing passwords are never stored.
struct MediaRef: Codable, Hashable {
    var playlistId: String
    var kind: ContentKind
    var id: String
    var ext: String = ""
    /// Full stream URL, only for M3U items (the playlist itself contains it).
    var directUrl: String = ""
    var userAgent: String = ""
    var referrer: String = ""

    var key: String { "\(playlistId)|\(kind.rawValue)|\(id)" }
}

struct Channel: Identifiable, Hashable {
    var ref: MediaRef
    var name: String
    var group: String
    var logo: String = ""
    var epgId: String = ""
    var number: Int = 0
    /// Days of catch-up the provider keeps for this channel (0 = none).
    var catchupDays: Int = 0
    /// M3U catch-up mode ("default", "append", "shift", "flussonic", "xc"); Xtream channels use "xc".
    var catchupType: String = ""
    /// M3U catch-up URL template (catchup-source).
    var catchupSource: String = ""

    var id: String { ref.key }
    var hasCatchup: Bool { catchupDays > 0 }
}

struct Movie: Identifiable, Hashable {
    var ref: MediaRef
    var name: String
    var group: String
    var poster: String = ""
    var rating: String = ""
    var year: String = ""
    var plot: String = ""
    var id: String { ref.key }
}

struct Series: Identifiable, Hashable {
    var ref: MediaRef
    var name: String
    var group: String
    var poster: String = ""
    var rating: String = ""
    var year: String = ""
    var plot: String = ""
    var id: String { ref.key }
}

struct Episode: Identifiable, Hashable {
    var ref: MediaRef
    var title: String
    var season: Int
    var number: Int
    var plot: String = ""
    var image: String = ""
    var durationSecs: Int = 0
    var id: String { ref.key }
}

struct Season: Identifiable, Hashable {
    var number: Int
    var name: String
    var episodes: [Episode]
    var id: Int { number }
}

struct Programme: Identifiable, Hashable {
    var channelId: String
    var start: Int
    var stop: Int
    var title: String
    var description: String = ""
    /// Provider says a recording exists (Xtream get_simple_data_table "has_archive").
    var hasArchive: Bool = false
    /// Start time in the provider's own clock, "yyyy-MM-dd:HH-mm", for Xtream timeshift URLs.
    var serverStart: String = ""

    var id: String { "\(channelId)|\(start)" }
    func isOn(at t: Int) -> Bool { t >= start && t < stop }
}

/// Something the user watched; position is used to resume movies and episodes.
struct WatchEntry: Codable, Identifiable, Equatable {
    var ref: MediaRef
    var title: String
    var subtitle: String = ""
    var image: String = ""
    var positionMs: Int = 0
    var durationMs: Int = 0
    var updatedAt: Int = 0
    /// For episodes: the parent series id, so "continue watching" can open the series.
    var parentId: String = ""

    var id: String { ref.key }
    var progress: Double { durationMs > 0 ? min(1, max(0, Double(positionMs) / Double(durationMs))) : 0 }
}

struct Favourite: Codable, Identifiable, Equatable {
    var ref: MediaRef
    var title: String
    var image: String = ""
    var group: String = ""
    var addedAt: Int = 0
    var id: String { ref.key }
}

struct AppSettings: Codable, Equatable {
    var activePlaylistId: String = ""
    var liveFormat: LiveFormat = .auto
    var use24h: Bool = true
}

struct LiveLibrary { var channels: [Channel]; var groups: [String] }
struct VodLibrary { var movies: [Movie]; var groups: [String] }
struct SeriesLibrary { var series: [Series]; var groups: [String] }

func stableId(_ text: String) -> String {
    let digest = Insecure.SHA1.hash(data: Data(text.utf8))
    return Data(digest.prefix(10)).hex
}
