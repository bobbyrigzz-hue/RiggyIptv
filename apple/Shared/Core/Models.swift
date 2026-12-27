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
        case .ts: return "MPEG-TS"
        case .hls: return "HLS"
        }
    }
}

/// How the app is laid out on iPhone and iPad.
enum AppLayout: String, Codable, CaseIterable {
    case modern, classic
    var label: String { self == .modern ? "Modern" : "Classic box" }
}

/// Which video engine plays streams on iPhone and iPad.
enum PlayerEngine: String, Codable, CaseIterable {
    case standard, mpv, riggy
    var label: String {
        switch self {
        case .standard: return "Standard (VLC)"
        case .mpv: return "mpv (beta)"
        case .riggy: return "RiggyIPTV"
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

/// Something that stands in the provider's categories: in one, or in several. A VIP package is often made of channels
/// that have a category of their own too.
protocol Shelved {
    var ref: MediaRef { get }
    var group: String { get set }
    /// The other categories it's in.
    var also: [String] { get set }
}

extension Shelved {
    func isIn(_ g: String) -> Bool { group == g || (!also.isEmpty && also.contains(g)) }
    var groups: [String] { also.isEmpty ? [group] : [group] + also }

    /// Without the categories that are hidden; nothing when there's none left. What's in a locked category isn't shown anywhere.
    func without(_ hidden: Set<String>, _ locked: Set<String>) -> Self? {
        if also.isEmpty { return hidden.contains(group) || locked.contains(group) ? nil : self }
        let all = groups
        if all.contains(where: locked.contains) { return nil }
        let left = all.filter { !hidden.contains($0) }
        guard let first = left.first else { return nil }
        if left.count == all.count { return self }
        var x = self
        x.group = first; x.also = Array(left.dropFirst())
        return x
    }
}

struct Channel: Identifiable, Hashable, Shelved {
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
    var also: [String] = []

    var id: String { ref.key }
    var hasCatchup: Bool { catchupDays > 0 }
}

/// Extra details providers send with a movie or series: used for the richer detail pages.
struct MediaExtras: Hashable {
    var genre = ""
    var cast = ""
    var director = ""
    var runtime = ""
    var country = ""
    var ageRating = ""
    var released = ""
    var backdrop = ""
    /// YouTube video id or full address of a trailer.
    var trailer = ""

    var trailerUrl: URL? {
        let t = trailer.trimmed
        if t.isEmpty { return nil }
        if t.lowercased().hasPrefix("http") { return URL(string: t) }
        return URL(string: "https://www.youtube.com/watch?v=\(t)")
    }

    /// Reads the usual Xtream fields from a get_vod_info / get_series_info "info" block.
    static func from(_ info: J) -> MediaExtras {
        var e = MediaExtras()
        e.genre = info["genre"].str.trimmed
        e.cast = info["cast"].str.ifBlank(info["actors"].str).trimmed
        e.director = info["director"].str.trimmed
        let secs = info["duration_secs"].int(0)
        if secs > 0 {
            e.runtime = secs >= 3600 ? "\(secs / 3600)h \((secs % 3600) / 60)m" : "\(secs / 60) min"
        } else {
            e.runtime = info["duration"].str.trimmed.ifBlank(info["episode_run_time"].str.trimmed.isEmpty ? "" : "\(info["episode_run_time"].str.trimmed) min")
        }
        e.country = info["country"].str.trimmed
        e.ageRating = info["mpaa_rating"].str.ifBlank(info["age"].str).trimmed
        e.released = info["releasedate"].str.ifBlank(info["releaseDate"].str).ifBlank(info["release_date"].str).trimmed
        let bd = info["backdrop_path"]
        e.backdrop = (bd.isArray ? (bd.array.first?.str ?? "") : bd.str).trimmed
        e.trailer = info["youtube_trailer"].str.ifBlank(info["trailer"].str).trimmed
        return e
    }
}

struct Movie: Identifiable, Hashable, Shelved {
    var ref: MediaRef
    var name: String
    var group: String
    var poster: String = ""
    var rating: String = ""
    var year: String = ""
    var plot: String = ""
    var extras = MediaExtras()
    /// When the provider added it (seconds), 0 if unknown.
    var added: Int = 0
    var also: [String] = []
    var id: String { ref.key }
}

struct Series: Identifiable, Hashable, Shelved {
    var ref: MediaRef
    var name: String
    var group: String
    var poster: String = ""
    var rating: String = ""
    var year: String = ""
    var plot: String = ""
    var added: Int = 0
    var also: [String] = []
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
    /// How far through it is, 0...1.
    func progress(at t: Int) -> Double {
        let length = Double(max(1, stop - start))
        return min(1, max(0, Double(t - start) / length))
    }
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
    var playerEngine: PlayerEngine = .riggy
    var layout: AppLayout = .modern
    var use24h: Bool = true
    /// Play the next episode automatically when one ends.
    var autoplayNext: Bool = true
    /// Show channel and category names without the provider's signs and codes.
    var tidyNames: Bool = true
    /// The picture that's playing lights the page around it.
    var roomLight: Bool = true
    /// Categories the user hid, as "playlistId|kind|group".
    var hiddenGroups: [String] = []
    /// Categories behind the parental PIN, as "playlistId|kind|group".
    var lockedGroups: [String] = []
    /// Also lock categories whose names look adult (XXX, 18+, Adult…) once a PIN is set.
    var lockAdult: Bool = true
    /// Salted hash of the parental PIN; empty when no PIN is set.
    var pinHash: String = ""
}

extension AppSettings {
    /// Settings saved by older versions lack the newer fields; fill those with defaults.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activePlaylistId = try c.decodeIfPresent(String.self, forKey: .activePlaylistId) ?? activePlaylistId
        liveFormat = (try? c.decodeIfPresent(LiveFormat.self, forKey: .liveFormat)) ?? liveFormat
        playerEngine = (try? c.decodeIfPresent(PlayerEngine.self, forKey: .playerEngine)) ?? playerEngine
        layout = (try? c.decodeIfPresent(AppLayout.self, forKey: .layout)) ?? layout
        use24h = try c.decodeIfPresent(Bool.self, forKey: .use24h) ?? use24h
        autoplayNext = try c.decodeIfPresent(Bool.self, forKey: .autoplayNext) ?? autoplayNext
        tidyNames = try c.decodeIfPresent(Bool.self, forKey: .tidyNames) ?? tidyNames
        roomLight = try c.decodeIfPresent(Bool.self, forKey: .roomLight) ?? roomLight
        hiddenGroups = try c.decodeIfPresent([String].self, forKey: .hiddenGroups) ?? []
        lockedGroups = try c.decodeIfPresent([String].self, forKey: .lockedGroups) ?? []
        lockAdult = try c.decodeIfPresent(Bool.self, forKey: .lockAdult) ?? lockAdult
        pinHash = try c.decodeIfPresent(String.self, forKey: .pinHash) ?? ""
    }
}

/// Which list a category belongs to.
enum CategoryKind: String, CaseIterable, Identifiable {
    case live, movie, series
    var id: String { rawValue }
    var label: String {
        switch self {
        case .live: return "Live TV"
        case .movie: return "Movies"
        case .series: return "Series"
        }
    }
}

struct LiveLibrary { var channels: [Channel]; var groups: [String] }
struct VodLibrary { var movies: [Movie]; var groups: [String] }
struct SeriesLibrary { var series: [Series]; var groups: [String] }

func stableId(_ text: String) -> String {
    let digest = Insecure.SHA1.hash(data: Data(text.utf8))
    return Data(digest.prefix(10)).hex
}
