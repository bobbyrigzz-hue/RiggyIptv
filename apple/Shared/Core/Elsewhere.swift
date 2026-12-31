import Foundation

/// A playlist that comes from another device.
struct RemotePlaylist: Equatable {
    var type: String
    var name: String
    var server = ""
    var username = ""
    var password = ""
    var url = ""
    var epgUrl = ""
    /// The ids of what's a favourite on the phone it comes from.
    var favourites: [ContentKind: [String]] = [:]
    /// The channels among them were put in this order there.
    var ownOrder = false
}

/// How a playlist goes from one device to another: as the page that a TV's code opens sends it too.
enum Parcel {
    /// What another device needs to know to have this playlist too, with as many of its favourites as fit in.
    static func packed(_ p: Playlist, favourites: [Favourite], fits: (String) throws -> Bool) throws -> String {
        var o: [String: Any] = ["name": p.name, "epg": p.epgUrl], along = favourites.filter { $0.ref.playlistId == p.id }
        switch p.type {
        case .xtream: o["type"] = "xtream"; o["server"] = p.source; o["username"] = p.username; o["password"] = p.password
        case .m3uUrl: o["type"] = "m3u"; o["url"] = p.source
        case .m3uFile: throw UserFacingError("This playlist was added from a file, so it can't be sent. Add its link on the TV instead.")
        }
        while true {
            func ids(_ k: ContentKind) -> String { along.filter { $0.ref.kind == k && !$0.ref.id.contains(",") }.map(\.ref.id).joined(separator: ",") }
            if !along.isEmpty { o["fav"] = ["live": ids(.live), "movie": ids(.movie), "series": ids(.series)]; o["order"] = true } else { o["fav"] = nil; o["order"] = nil }
            let m = jsonString(o)
            if try fits(m) { return m }
            if along.isEmpty { throw UserFacingError("This playlist's link is too long to send.") }
            along.removeLast(max(1, along.count / 6))
        }
    }

    static func opened(_ json: String) throws -> RemotePlaylist {
        let o = try J.parse(json)
        let type = o["type"].str.lowercased()
        guard type == "xtream" || type == "m3u" else { throw UserFacingError("The phone sent an unknown playlist type.") }
        var r = RemotePlaylist(type: type, name: o["name"].str.trimmed.take(60), server: o["server"].str.trimmed,
                               username: o["username"].str.trimmed, password: o["password"].str,
                               url: o["url"].str.trimmed, epgUrl: o["epg"].str.trimmed)
        if type == "xtream" && (r.server.isBlank || r.username.isBlank || r.password.isBlank) {
            throw UserFacingError("The phone sent an Xtream playlist without a server, username or password.")
        }
        if type == "m3u" && !XtreamUrls.hasScheme(r.url) { throw UserFacingError("The phone sent an invalid playlist link.") }
        for (name, kind) in [("live", ContentKind.live), ("movie", .movie), ("series", .series)] {
            var seen = Set<String>()
            let ids = o["fav"][name].str.components(separatedBy: ",").map(\.trimmed).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(2_000)
            if !ids.isEmpty { r.favourites[kind] = Array(ids) }
        }
        r.ownOrder = o["order"].str == "true"
        return r
    }
}

/// A playlist that somebody has on another of their devices. Their own iCloud Keychain brings it along, and it's offered here: one touch, and
/// it's here too, with nothing to type.
struct Offer: Codable, Identifiable, Equatable, Sendable {
    /// The playlist's id there; the device it's on, and what that is: "iPhone", "iPad".
    var id: String, by: String, on: String
    /// All that's needed to have it here, as it's sent to a TV (see Parcel).
    var what: String

    /// Nothing for one that was added from a file: that's only on its device.
    init?(_ p: Playlist, favourites: [Favourite], by: String, on: String) {
        guard let w = try? Parcel.packed(p, favourites: favourites, fits: { $0.utf8.count <= 3_600 }) else { return nil }
        id = p.id; self.by = by; self.on = on; what = w
    }
    var playlist: RemotePlaylist? { try? Parcel.opened(what) }
}

/// What somebody was in the middle of on one of their devices: films and episodes, and how far they had come.
struct Midway: Codable, Equatable, Sendable {
    /// `of`: whose playlist it's from. (That has another id on every device, so there's none in the entry.)
    struct One: Codable, Equatable, Sendable { var of: String, entry: WatchEntry }
    var by: String, all: [One]
}

enum Elsewhere {
    /// Whose login it is, and where: the same on every device.
    static func key(_ r: RemotePlaylist) -> String { r.type == "xtream" ? "xtream|\(r.server)|\(r.username)" : "m3u|\(r.url)" }
    static func key(_ p: Playlist) -> String { p.type == .xtream ? "xtream|\(p.source)|\(p.username)" : "m3u|\(p.source)" }

    /// Those that aren't here yet. What was waved away isn't offered again, and the same one from two devices is there once.
    static func offers(_ all: [Offer], here: [Playlist], me: String, not: Set<String>) -> [Offer] {
        var had = Set(here.map(key)).union(not)
        return all.filter { o in o.by != me && o.playlist.map { had.insert(key($0)).inserted } == true }
    }

    /// What of these others don't know yet, or not as it is now. What another device has said already needn't be said twice.
    static func news(_ mine: [Offer], there: [Offer], me: String) -> [Offer] {
        let said = Set(there.filter { $0.by != me }.compactMap { $0.playlist.map(key) })
        return mine.filter { o in o.playlist.map { !said.contains(key($0)) } == true && !there.contains(o) }
    }

    /// The last few of this device's, one of every series, as many as fit in.
    static func midway(_ history: [WatchEntry], _ playlists: [Playlist], by: String, now: Int, most: Int = 12, fits: (Midway) -> Bool = { ((try? JSONEncoder().encode($0))?.count ?? .max) <= 3_800 }) -> Midway {
        let whose = Dictionary(playlists.filter { $0.type == .xtream }.map { ($0.id, key($0)) }) { a, _ in a }
        var series = Set<String>(), out: [Midway.One] = []
        for e in history.sorted(by: { $0.updatedAt > $1.updatedAt }) where out.count < most {
            guard e.ref.kind == .movie || e.ref.kind == .episode, let of = whose[e.ref.playlistId], e.positionMs > 0, now - e.updatedAt < 45 * 86_400_000, e.ref.kind == .movie || series.insert(e.parentId).inserted else { continue }
            var x = e
            x.ref.playlistId = ""; x.locked = nil
            if x.parentId.hasPrefix(e.ref.playlistId + "|") { x.parentId.removeFirst(e.ref.playlistId.count) }
            if x.image.utf8.count > 240 { x.image = "" }
            out.append(.init(of: of, entry: x))
        }
        while !fits(Midway(by: by, all: out)), !out.isEmpty { out.removeLast() }
        return Midway(by: by, all: out)
    }

    /// What was gone on with on another device since, as it is here. `since`: before that everything was cleared away. `without`: when one thing was.
    static func further(_ all: [Midway], me: String, history: [WatchEntry], playlists: [Playlist], since: Int, without: [String: Int] = [:]) -> [WatchEntry] {
        let here = Dictionary(playlists.map { (key($0), $0.id) }) { a, _ in a }
        var at = Dictionary(history.map { ($0.id, $0.updatedAt) }) { max($0, $1) }.merging(without) { max($0, $1) }, out: [String: WatchEntry] = [:]
        for o in all where o.by != me {
            for one in o.all {
                guard let id = here[one.of], one.entry.updatedAt > since else { continue }
                var e = one.entry
                e.ref.playlistId = id
                if e.parentId.hasPrefix("|") { e.parentId = id + e.parentId }
                // (Their clocks are never quite the same.)
                if let t = at[e.id], e.updatedAt <= t + 3_000 { continue }
                at[e.id] = e.updatedAt; out[e.id] = e
            }
        }
        return out.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Everything that's said about one of them, by whichever device: it was deleted.
    static func about(_ k: String, _ there: [Offer]) -> [Offer] { there.filter { $0.playlist.map(key) == k } }
}
