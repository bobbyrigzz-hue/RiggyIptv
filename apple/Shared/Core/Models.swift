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
    case modern, classic, list
    var label: String {
        switch self {
        case .modern: return "Modern"
        case .classic: return "Classic box"
        case .list: return "Simple list"
        }
    }
    /// What's special about it, for whoever chooses.
    var about: String {
        switch self {
        case .modern: return "The menu and the categories stand at the side."
        case .classic: return "One row of big pictures, and channels with numbers you can type."
        case .list: return "What you watch stays on top. Under it there's one list at a time, across the whole screen."
        }
    }
}

/// In which order the "Simple list" shows the categories.
enum GroupOrder: String, Codable, CaseIterable {
    case sent, name, country
    var label: String {
        switch self {
        case .sent: return "As your provider has them"
        case .name: return "A to Z"
        case .country: return "By country"
        }
    }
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
    /// So many minutes later than the provider's guide says is when programmes really are; less than 0 for earlier.
    var guideMinutes: Int?
    var guideShift: Int { min(720, max(-720, guideMinutes ?? 0)) }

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
    /// About how big its file is, 0 if the provider doesn't say (see Weight). Each version of a film has its own.
    var bytes: Int64 = 0

    var trailerUrl: URL? {
        let t = trailer.trimmed
        if t.isEmpty { return nil }
        if t.lowercased().hasPrefix("http") { return URL(string: t) }
        return URL(string: "https://www.youtube.com/watch?v=\(t)")
    }

    /// What isn't said here, as it's said about the other: two versions of the same film.
    func or(_ o: MediaExtras) -> MediaExtras {
        var e = self
        for k in [\MediaExtras.genre, \.cast, \.director, \.runtime, \.country, \.ageRating, \.released, \.backdrop, \.trailer] where e[keyPath: k].isBlank { e[keyPath: k] = o[keyPath: k] }
        return e
    }

    /// Reads the usual Xtream fields from a get_vod_info / get_series_info "info" block.
    static func from(_ info: J) -> MediaExtras {
        var e = MediaExtras()
        e.genre = said(info["genre"].str)
        e.cast = said(info["cast"].str).ifBlank(said(info["actors"].str))
        e.director = said(info["director"].str)
        let secs = info["duration_secs"].int(0)
        e.runtime = secs >= 60 ? length(secs / 60) : length(said: info["duration"].str).ifBlank(length(said: info["episode_run_time"].str))
        e.country = said(info["country"].str)
        e.ageRating = said(info["mpaa_rating"].str).ifBlank(said(info["age"].str))
        if e.ageRating.count > 8 || e.ageRating.uppercased() == "NR" { e.ageRating = "" }
        e.released = said(info["releasedate"].str).ifBlank(said(info["releaseDate"].str)).ifBlank(said(info["release_date"].str))
        let bd = info["backdrop_path"]
        let wide = (bd.isArray ? bd.array.map(\.str) : [bd.str]).map(\.trimmed).first { $0.count > 5 } ?? ""
        // Some give only what comes after the film database's address.
        e.backdrop = wide.hasPrefix("/") && !wide.dropFirst().contains("/") ? "https://image.tmdb.org/t/p/w1280\(wide)" : wide.contains("://") ? wide : ""
        e.trailer = said(info["youtube_trailer"].str).ifBlank(said(info["trailer"].str))
        e.bytes = Weight.said(info)
        return e
    }

    /// What's only there for want of something better is left out.
    private static func said(_ s: String) -> String {
        let t = s.trimmed
        return ["", "n/a", "null", "none", "unknown", "-", "0"].contains(t.lowercased()) ? "" : t
    }

    private static func length(_ minutes: Int) -> String { minutes >= 60 ? "\(minutes / 60)h" + (minutes % 60 > 0 ? " \(minutes % 60)m" : "") : "\(minutes) min" }

    /// "02:04:11", "1:45", "48:00", "124", "124 min", "7440" (seconds)
    private static func length(said s: String) -> String {
        let t = s.trimmed, parts = t.split(separator: ":").map(String.init)
        if parts.count == 2 || parts.count == 3, let a = parts[0].whole, let b = parts[1].whole {
            let m = parts.count == 2 && a > 4 ? a : a * 60 + b
            return m > 0 ? length(m) : ""
        }
        let digits = t.prefix { $0.isNumber }
        let unit = t.dropFirst(digits.count).trimmingCharacters(in: CharacterSet(charactersIn: " .")).lowercased()
        if let n = Int(digits), digits.count < 6, ["", "m", "min", "mins", "minutes"].contains(unit) {
            let m = n >= 1000 ? n / 60 : n
            return m > 0 ? length(m) : ""
        }
        return t.count <= 9 && t.contains(where: \.isNumber) ? t : ""
    }
}

/// Most posters come from one film database, which has every picture in several sizes. Providers often link to a large one or to
/// the original, which can be several megabytes; one that's as large as it's shown is there much sooner, and just as sharp.
enum PosterSize {
    /// The address of the right size, or nothing if that's the one that's linked to, or there's no choice.
    static func fit(_ url: String, width: Double) -> String? {
        guard width > 0, let at = url.range(of: "image.tmdb.org/t/p/"), let end = url[at.upperBound...].firstIndex(of: "/") else { return nil }
        let have = url[at.upperBound..<end]
        guard have == "original" || (have.first == "w" && have.dropFirst().first?.isNumber == true) else { return nil }
        // Larger than the largest: the original stays, if that's what it is.
        guard let want = [92, 154, 185, 342, 500, 780, 1280].first(where: { Double($0) >= width * 0.9 }) ?? (have == "original" ? nil : 1280), have != "w\(want)" else { return nil }
        return String(url[..<at.upperBound]) + "w\(want)" + String(url[end...])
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
    /// About how big its file is, 0 if the provider doesn't say.
    var bytes: Int64 = 0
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
    /// The same programme so many minutes later, by the provider's own clock too, which recordings are asked for with.
    func moved(_ minutes: Int) -> Programme {
        if minutes == 0 { return self }
        var p = self
        p.start += minutes * 60_000; p.stop += minutes * 60_000
        if !serverStart.isEmpty { p.serverStart = Catchup.moveStart(serverStart, minutes: minutes) }
        return p
    }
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
    /// It was taken away from "Continue watching". Watching it again, or another episode of the same series, brings it back.
    var aside: Bool? = nil
    /// It's in a locked category, for when its list isn't there to be asked.
    var locked: Bool? = nil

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

extension Array where Element == Favourite {
    /// Those with these keys one after the other in that order, in the places they had together. All others stay where they are.
    func inOrder(_ keys: [String]) -> [Favourite] {
        let here = Dictionary(map { ($0.ref.key, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        let those = keys.filter { here[$0] != nil && seen.insert($0).inserted }
        var next = those.makeIterator()
        return map { seen.contains($0.ref.key) ? next.next().flatMap { here[$0] } ?? $0 : $0 }
    }
}

/// The shape of the picture, for channels that are sent in the wrong one: everybody is too fat, or too thin.
enum PictureShape: String, Codable, CaseIterable, Sendable {
    case sent, wide, old, screen
    var label: String { switch self { case .sent: return "As it's sent"; case .wide: return "16:9"; case .old: return "4:3"; case .screen: return "Stretched to the screen" } }
    /// Width by height, nil if it stays as it is, 0 for the screen's own.
    var ratio: Double? { switch self { case .sent: return nil; case .wide: return 16.0 / 9; case .old: return 4.0 / 3; case .screen: return 0 } }
    /// Where the picture goes in a place of this size. `fills`: over its edges rather than leaving room.
    func place(width w: Double, height h: Double, fills: Bool) -> (x: Double, y: Double, width: Double, height: Double) {
        guard let r = ratio, r > 0, w > 0, h > 0 else { return (0, 0, w, h) }
        let wide = w / h > r, full = wide != fills ? (h * r, h) : (w, w / r)
        return ((w - full.0) / 2, (h - full.1) / 2, full.0, full.1)
    }
}

struct AppSettings: Codable, Equatable {
    var activePlaylistId: String = ""
    var liveFormat: LiveFormat = .auto
    var playerEngine: PlayerEngine = .riggy
    var layout: AppLayout = .modern
    /// The "Simple list": the order of the categories, and channels from A to Z instead of the provider's order.
    var groupOrder: GroupOrder = .sent
    var channelsByName: Bool = false
    var use24h: Bool = true
    /// Play the next episode automatically when one ends.
    var autoplayNext: Bool = true
    /// Show channel and category names without the provider's signs and codes.
    var tidyNames: Bool = true
    /// The picture that's playing lights the page around it.
    var roomLight: Bool = true
    /// With the phone's screen on a television, what's watched fills it (see Television).
    var fillsTv: Bool = true
    /// The iPhone's own search finds the favourites and downloads.
    var inPhoneSearch: Bool = true
    /// Loud and quiet channels are played equally loud (see Evener).
    var evenSound: Bool = false
    /// The app opens with the channel that was on last.
    var openLast: Bool = false
    /// The sound goes on when the phone is locked.
    var listens: Bool = true
    /// How many connections fetch a download at the same time; 0 is as many as the subscription has to spare.
    var lanes: Int = 0
    /// Films are saved over mobile data as well, not only over Wi-Fi.
    var savesOnMobile: Bool = true
    /// A day after a download was watched to the end it's deleted.
    var clearsWatched: Bool = false
    /// When a downloaded episode was watched, so many of the next ones are downloaded.
    var keepsNext: Int = 0
    /// By how many milliseconds the sound is later than the picture, for everything and for some channels and films besides.
    var lips: Int = 0
    var lipsOf: [String: Int] = [:]
    /// The language the sound was put to last ("en"), and which subtitles are on for which films and series ("en|Forced").
    var soundIn: String = ""
    var subtitlesOf: [String: String] = [:]
    /// Channels and films whose picture isn't to be shown in the shape it's sent in.
    var shapeOf: [String: PictureShape] = [:]
    var words: WordSize = .normal
    /// Subtitles have a dark box behind them, not only a black line around them.
    var wordsBoxed: Bool = false
    /// Categories the user hid, as "playlistId|kind|group".
    var hiddenGroups: [String] = []
    /// Categories behind the parental PIN, as "playlistId|kind|group".
    var lockedGroups: [String] = []
    /// Also lock categories whose names look adult (XXX, 18+, Adult…) once a PIN is set.
    var lockAdult: Bool = true
    /// The countries somebody wants to see of a playlist, by its id (see Lands). All of them when there's nothing here.
    var landsOf: [String: [String]] = [:]
    /// Playlists for which nobody has to be asked about that any more.
    var landsAsked: [String] = []
    /// Playlists are offered on the person's other devices, and theirs here (see Elsewhere). And those that aren't wanted on this one.
    var withOthers = true
    var offersNot: [String] = []
    /// When what was watched was cleared away (ms): what other devices had before that doesn't come back.
    var historyCleared = 0
    /// What was taken out of it, one at a time, and when: another device doesn't bring that back either.
    var historyWithout: [String: Int] = [:]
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
        // Before 2.0 there was reason to choose another player than ours. Now it plays everything, and most of what's new needs it.
        if !c.contains(.tidyNames) { playerEngine = .riggy }
        layout = (try? c.decodeIfPresent(AppLayout.self, forKey: .layout)) ?? layout
        groupOrder = (try? c.decodeIfPresent(GroupOrder.self, forKey: .groupOrder)) ?? groupOrder
        channelsByName = try c.decodeIfPresent(Bool.self, forKey: .channelsByName) ?? channelsByName
        use24h = try c.decodeIfPresent(Bool.self, forKey: .use24h) ?? use24h
        autoplayNext = try c.decodeIfPresent(Bool.self, forKey: .autoplayNext) ?? autoplayNext
        tidyNames = try c.decodeIfPresent(Bool.self, forKey: .tidyNames) ?? tidyNames
        roomLight = try c.decodeIfPresent(Bool.self, forKey: .roomLight) ?? roomLight
        fillsTv = try c.decodeIfPresent(Bool.self, forKey: .fillsTv) ?? fillsTv
        inPhoneSearch = try c.decodeIfPresent(Bool.self, forKey: .inPhoneSearch) ?? inPhoneSearch
        evenSound = try c.decodeIfPresent(Bool.self, forKey: .evenSound) ?? evenSound
        openLast = try c.decodeIfPresent(Bool.self, forKey: .openLast) ?? openLast
        listens = try c.decodeIfPresent(Bool.self, forKey: .listens) ?? listens
        lanes = min(Lanes.most, max(0, try c.decodeIfPresent(Int.self, forKey: .lanes) ?? 0))
        savesOnMobile = try c.decodeIfPresent(Bool.self, forKey: .savesOnMobile) ?? savesOnMobile
        clearsWatched = try c.decodeIfPresent(Bool.self, forKey: .clearsWatched) ?? clearsWatched
        keepsNext = min(5, max(0, try c.decodeIfPresent(Int.self, forKey: .keepsNext) ?? 0))
        lips = try c.decodeIfPresent(Int.self, forKey: .lips) ?? 0
        lipsOf = try c.decodeIfPresent([String: Int].self, forKey: .lipsOf) ?? [:]
        soundIn = try c.decodeIfPresent(String.self, forKey: .soundIn) ?? ""
        subtitlesOf = try c.decodeIfPresent([String: String].self, forKey: .subtitlesOf) ?? [:]
        shapeOf = (try? c.decodeIfPresent([String: PictureShape].self, forKey: .shapeOf)) ?? [:]
        words = (try? c.decodeIfPresent(WordSize.self, forKey: .words)) ?? words
        wordsBoxed = try c.decodeIfPresent(Bool.self, forKey: .wordsBoxed) ?? wordsBoxed
        hiddenGroups = try c.decodeIfPresent([String].self, forKey: .hiddenGroups) ?? []
        lockedGroups = try c.decodeIfPresent([String].self, forKey: .lockedGroups) ?? []
        lockAdult = try c.decodeIfPresent(Bool.self, forKey: .lockAdult) ?? lockAdult
        landsOf = (try? c.decodeIfPresent([String: [String]].self, forKey: .landsOf)) ?? [:]
        landsAsked = (try? c.decodeIfPresent([String].self, forKey: .landsAsked)) ?? []
        withOthers = (try? c.decodeIfPresent(Bool.self, forKey: .withOthers)) ?? withOthers
        offersNot = (try? c.decodeIfPresent([String].self, forKey: .offersNot)) ?? []
        historyCleared = (try? c.decodeIfPresent(Int.self, forKey: .historyCleared)) ?? 0
        historyWithout = (try? c.decodeIfPresent([String: Int].self, forKey: .historyWithout)) ?? [:]
        pinHash = try c.decodeIfPresent(String.self, forKey: .pinHash) ?? ""
    }
}

extension AppSettings {
    /// All in all for one channel or film.
    func lips(of key: String) -> Int { lips + (lipsOf[key] ?? 0) }
    /// Moves the sound of one channel or film, or of everything when there's no key.
    mutating func moveLips(_ key: String?, by ms: Int) {
        func kept(_ v: Int) -> Int { min(3_000, max(-3_000, v)) }
        guard let key else { lips = kept(lips + ms); return }
        let to = kept((lipsOf[key] ?? 0) + ms)
        if lipsOf[key] == nil, lipsOf.count >= 300, let one = lipsOf.keys.first { lipsOf[one] = nil }
        lipsOf[key] = to == 0 ? nil : to
    }
    /// Which subtitles are on for a film or a series; nil when none are.
    func subtitles(of key: String) -> SubtitleChoice? { subtitlesOf[key].map(SubtitleChoice.init(saved:)) }
    mutating func setSubtitles(_ key: String, _ to: SubtitleChoice?) {
        if subtitlesOf[key] == nil, subtitlesOf.count >= 300, let one = subtitlesOf.keys.first { subtitlesOf[one] = nil }
        subtitlesOf[key] = to?.saved
    }
    /// "150 ms later"
    static func lipsText(_ ms: Int) -> String { ms == 0 ? "as it comes" : "\(abs(ms)) ms " + (ms > 0 ? "later" : "sooner") }
}

extension MediaRef {
    /// What the loudness of its sound and how far that is from the picture are remembered by: a recording is like its channel,
    /// and episodes are like each other.
    func soundKey(parent: String) -> String {
        if kind == .catchup { return MediaRef(playlistId: playlistId, kind: .live, id: id.components(separatedBy: "|")[0]).key }
        return parent.isBlank ? key : parent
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
