import MediaPlayer
import SwiftUI
import UIKit

/// What's playing, for the lock screen, Control Centre, headphones and cars, and their buttons back to us.
@MainActor final class NowPlaying {
    static let shared = NowPlaying()
    private weak var player: PlayerController?
    private var art: (url: String, picture: MPMediaItemArtwork)?
    private var wanted = ""
    private var wired = false

    func show(_ c: PlayerController, title: String, detail: String, image: String) {
        player = c
        wire()
        var i: [String: Any] = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: detail,
                                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
                                MPNowPlayingInfoPropertyIsLiveStream: c.isLive,
                                MPNowPlayingInfoPropertyPlaybackRate: c.playing ? Double(c.rate) : 0]
        if c.canSeek {
            i[MPMediaItemPropertyPlaybackDuration] = Double(c.durationMs) / 1000
            i[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(c.positionMs) / 1000
        }
        if let art, art.url == image { i[MPMediaItemPropertyArtwork] = art.picture }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
        MPNowPlayingInfoCenter.default().playbackState = c.playing ? .playing : .paused

        let r = MPRemoteCommandCenter.shared()
        let many = c.items.count > 1
        r.nextTrackCommand.isEnabled = many; r.previousTrackCommand.isEnabled = many
        r.skipForwardCommand.isEnabled = c.canSeek && !many; r.skipBackwardCommand.isEnabled = c.canSeek && !many
        r.skipForwardCommand.preferredIntervals = [NSNumber(value: c.skipForward)]; r.skipBackwardCommand.preferredIntervals = [NSNumber(value: c.skipBack)]
        r.changePlaybackPositionCommand.isEnabled = c.canSeek

        guard art?.url != image, wanted != image, XtreamUrls.hasScheme(image) else { return }
        wanted = image
        Task {
            guard let p = await Darkroom.shared.picture(image, px: CGSize(width: 600, height: 600), fit: true), wanted == image else { return }
            // Logos are drawn on the app's own black, since many are white on nothing.
            let square = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600)).image { ctx in
                UIColor(Theme.hex(0x141112)).setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
                let k = min(520 / max(1, p.size.width), 520 / max(1, p.size.height)), s = CGSize(width: p.size.width * k, height: p.size.height * k)
                p.draw(in: CGRect(x: (600 - s.width) / 2, y: (600 - s.height) / 2, width: s.width, height: s.height))
            }
            art = (image, Self.artwork(square))
            if let c = player { show(c, title: title, detail: detail, image: image) }
        }
    }

    /// The system asks for the picture on a thread of its own.
    nonisolated private static func artwork(_ i: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: i.size) { _ in i } }

    func clear(_ c: PlayerController) {
        guard player === c || player == nil else { return }
        player = nil; wanted = ""
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func wire() {
        guard !wired else { return }
        wired = true
        let r = MPRemoteCommandCenter.shared()
        func on(_ c: MPRemoteCommand, _ act: @escaping @MainActor (PlayerController, MPRemoteCommandEvent) -> Void) {
            c.addTarget { e in
                MainActor.assumeIsolated {
                    guard let p = NowPlaying.shared.player else { return .noActionableNowPlayingItem }
                    act(p, e)
                    return .success
                }
            }
        }
        on(r.playCommand) { p, _ in if !p.playing { p.togglePause() } }
        on(r.pauseCommand) { p, _ in if p.playing { p.togglePause() } }
        on(r.togglePlayPauseCommand) { p, _ in p.togglePause() }
        on(r.nextTrackCommand) { p, _ in p.next() }
        on(r.previousTrackCommand) { p, _ in p.previous() }
        on(r.skipForwardCommand) { p, _ in p.seek(bySeconds: p.skipForward) }
        on(r.skipBackwardCommand) { p, _ in p.seek(bySeconds: -p.skipBack) }
        on(r.changePlaybackPositionCommand) { p, e in
            if let e = e as? MPChangePlaybackPositionCommandEvent, p.durationMs > 0 { p.seek(toFraction: e.positionTime * 1000 / Double(p.durationMs)) }
        }
    }
}

/// Keeps the lock screen up to date with a player.
struct TellsNowPlaying: ViewModifier {
    @EnvironmentObject var model: AppModel
    @ObservedObject var c: PlayerController
    @ObservedObject private var minute = Minute.shared
    func body(content: Content) -> some View {
        content
            .onChange(of: stamp) { _ in tell() }
            .onDisappear { NowPlaying.shared.clear(c) }
    }
    /// Changes when the lock screen has something new to say.
    private var stamp: String {
        let id: String = c.current?.id ?? ""
        let at: Int = c.isLive ? minute.now / 30_000 : c.positionMs / 10_000
        return "\(id)|\(c.playing)|\(c.durationMs / 1000)|\(at)"
    }
    private func tell() {
        guard let i = c.current else { return }
        let ch = c.isLive ? model.channel(for: i.ref) : nil
        let on = ch.flatMap { model.nowNext($0).0?.title }
        let name = ch.map { Tidy.channel($0.name).title } ?? Tidy.film(i.title).title
        NowPlaying.shared.show(c, title: on ?? name, detail: on == nil ? i.subtitle : name, image: i.image)
    }
}

/// Holding the app's icon: straight to Live TV, to search, or on with what was playing.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    static let went = Notification.Name("riggyShortcut")
    /// Chosen before the app was running.
    static var waiting: String?
    func windowScene(_ s: UIWindowScene, performActionFor i: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Self.waiting = i.type
        NotificationCenter.default.post(name: Self.went, object: nil)
        completionHandler(true)
    }
}

struct Shortcuts: ViewModifier {
    @EnvironmentObject var model: AppModel
    func body(content: Content) -> some View {
        content
            .onAppear {
                if !Self.begun {
                    Self.begun = true
                    // Like a television: it opens with what was on.
                    if SceneDelegate.waiting == nil, AppDelegate.pendingChannelKey == nil, model.settings.openLast { SceneDelegate.waiting = "channel" }
                }
                go()
            }
            .onReceive(NotificationCenter.default.publisher(for: SceneDelegate.went)) { _ in go() }
            .onChange(of: model.live.value?.channels.count) { _ in go() }
            .onChange(of: model.movies.value?.movies.count) { _ in go() }
            .onChange(of: model.series.value?.series.count) { _ in go() }
            .onChange(of: model.opening == nil) { _ in go() }
    }
    private static var begun = false
    private func go() {
        guard let t = SceneDelegate.waiting, model.activePlaylist != nil else { return }
        switch t {
        case "channel":
            // Not behind the opening, which is to stay smooth; and not when something else has been chosen by then.
            guard model.opening == nil, model.live.value != nil else { return }
            if model.player == nil, model.section == .home, let last = model.lastWatchedChannel {
                model.playEntry(last)
                // In the simple list the picture is on top, and below it are the channels around that one.
                if model.settings.layout == .list, model.player != nil, let c = model.channel(for: last.ref) {
                    model.section = .live; model.lastGroup[.live] = c.group; model.within = .live; model.playerMini = true
                }
            }
        case "live": model.section = .live
        case "search": model.section = .search
        case _ where t.contains("\n"):
            // From Siri, a shortcut or the iPhone's search (see Asked.swift). Not behind the opening, and when the lists are there.
            guard model.opening == nil, asked(t.split(separator: "\n", maxSplits: 2).map(String.init)) else { return }
        default:
            guard let e = model.visibleHistory.max(by: { $0.updatedAt < $1.updatedAt }) else { break }
            // A channel needs the list of channels first.
            if e.ref.kind == .live && model.live.value == nil { return }
            model.playEntry(model.onwards(e).entry)
        }
        SceneDelegate.waiting = nil
    }

    /// False when what's needed for it hasn't come in yet.
    private func asked(_ p: [String]) -> Bool {
        func rest(_ from: Int) -> String { p.count > from ? p[from] : "" }
        switch p[0] {
        case "watch":
            guard model.live.value != nil else { return false }
            model.visiting = nil
            model.openChannel(key: rest(1), name: rest(2))
        case "look":
            model.visiting = nil
            model.lookUp = rest(1); model.section = .search
        default:
            // "item", and then what kind it is.
            let q = rest(2).split(separator: "\n", maxSplits: 1).map(String.init), key = q.first ?? ""
            switch rest(1) {
            case "live":
                guard model.live.value != nil else { return false }
                model.openChannel(key: key, name: q.count > 1 ? q[1] : "")
            case "saved": if let r = DownloadManager.shared.records.first(where: { $0.ref.key == key && $0.isDone }) { model.playDownload(r) }
            case "movie":
                model.ensureMovies()
                guard let all = model.movies.value?.movies else { return model.movies.hasFailed }
                if let m = all.first(where: { $0.ref.key == key }) { model.playerMini = model.player != nil; model.visiting = .film(m) }
            case "series":
                model.ensureSeries()
                guard let all = model.series.value?.series else { return model.series.hasFailed }
                if let s = all.first(where: { $0.ref.key == key }) { model.playerMini = model.player != nil; model.visiting = .series(s) }
            default: break
            }
        }
        return true
    }
}
