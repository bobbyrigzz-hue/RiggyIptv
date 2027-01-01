import Foundation
import SwiftUI
import AVFoundation
import Combine
import Network
#if os(iOS)
import AVKit
#endif
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

/// Drives VLC playback for one player session: tries each candidate address in turn, reports progress
/// for resume, and moves through channels / episodes. VLC plays the formats IPTV providers use
/// (MPEG-TS, HLS, MKV, MP4), which Apple's own player doesn't fully cover.
/// On iPhone and iPad, HLS and MP4 addresses play with Apple's player first instead, because only it
/// can keep playing in a floating window (picture in picture) over other apps. If it can't play an
/// address, VLC tries the same address next.
/// An audio or subtitle track the viewer can pick.
struct TrackOption: Identifiable, Equatable {
    let id: Int
    let name: String
}

@MainActor
final class PlayerController: ObservableObject {
    /// VLC, and the view that it draws in. It's only made when something is played with it: that takes a while, and nearly everything is
    /// played by ours. (Whoever only wants to know or to stop something asks `vlcIfMade`.)
    private var vlc: VLCMediaPlayer {
        if let v = vlcIfMade { return v }
        let v = VLCMediaPlayer(), place = UIView()
        place.backgroundColor = .black
        v.drawable = place; vlcIfMade = v; vlcView = place
        return v
    }
    private var vlcIfMade: VLCMediaPlayer?
    @Published private(set) var vlcView: UIView?
    let av = AVPlayer()
    let pip = PipState()
    /// The mpv engine (Settings → Player engine → mpv). iPhone and iPad only for now.
    lazy var mpv = MpvPlayer()
    /// RiggyIPTV's own engine (Settings → Player engine → RiggyIPTV).
    lazy var riggy = RiggyEngine()
    /// Which of the two the current stream uses.
    @Published private(set) var altKind: PlayerEngine = .mpv
    var alt: AltEngine { altKind == .riggy ? riggy : mpv }
    @Published private(set) var usingAlt = false
    /// Set when mpv couldn't open the current film or episode, so it plays with the standard engine.
    private var altBypass = false
    private var useAlt: Bool {
        #if os(iOS)
        return !altBypass && (model?.settings.playerEngine ?? .standard) != .standard
        #else
        return false
        #endif
    }

    /// True while Apple's player is showing the video.
    @Published private(set) var usingAV = false

    @Published private(set) var items: [PlayItem]
    @Published private(set) var index: Int
    @Published private(set) var buffering = true
    @Published private(set) var playing = false
    @Published private(set) var error: String?
    /// What was tried before the error, in small print, to help find the cause.
    @Published private(set) var errorDetail = ""
    private var attemptLog: [String] = []
    @Published private(set) var positionMs = 0
    @Published private(set) var durationMs = 0
    @Published var notice: String?

    @Published private(set) var audioTracks: [TrackOption] = []
    @Published private(set) var subtitleTracks: [TrackOption] = []
    @Published private(set) var currentAudio = -1
    @Published private(set) var currentSubtitle = -1
    @Published private(set) var rate: Float = 1
    /// Zoom the picture to fill the screen (cropping the edges) instead of fitting it.
    @Published var fill = false
    /// The shape this channel's or film's picture is shown in.
    @Published private(set) var shape = PictureShape.sent
    func setShape(_ s: PictureShape) { shape = s; if let i = current { model?.setShape(s, of: i.soundKey) } }
    @Published private(set) var videoSize: CGSize = .zero
    @Published private(set) var sleepAt: Date?
    /// Seconds until the next episode starts, shown near the end of an episode.
    @Published private(set) var upNextSeconds: Int?
    @Published private(set) var reconnecting = false
    /// The provider says the account is still in use: the engine keeps trying.
    @Published private(set) var providerBusy = false
    /// It has to wait again and again because the stream comes in too slowly: how much of what it needs, in words.
    @Published private(set) var tooSlow: String?
    #if os(iOS)
    /// The channel that's on, in every kind of picture that the provider has it in (see Versions). Empty when there's only this one.
    @Published private(set) var versions: [ChannelVersion] = []
    /// The same as `tooSlow`, and how many bits a second came. It's kept for a while after the channel goes on, for choosing another one.
    struct Struggle: Equatable { var words: String, comes: Double }
    @Published private(set) var struggle: Struggle?
    private var struggledAt = Date.distantPast, putsUp = false
    #endif
    /// Catch-up: how far into the programme the current stream starts.
    private var baseMs = 0
    private var lastLoadAt = Date.distantPast
    private var busySince: Date?
    /// Set while watching a live channel from earlier (paused or started over); "Go live" returns.
    @Published private(set) var behindLive = false
    /// Counts the skips to another place.
    @Published private(set) var jumps = 0
    /// Called when the sleep timer stops playback.
    var onSleep: (() -> Void)?
    /// Called when a film, a recording or the last episode has come to its end.
    var onFinished: (() -> Void)?

    private var upNextCancelled = false
    private var reconnects = 0
    private var lastReconnectAt = Date.distantPast
    private var quietResume = false
    private var userPaused = false
    private var lastPosValue = -1
    private var lastPosAt = Date()
    private var liveReturn: (items: [PlayItem], index: Int)?
    private var livePausedAt: Int?
    private var tickCount = 0
    private var avAudioGroup: AVMediaSelectionGroup?
    private var avTextGroup: AVMediaSelectionGroup?
    private let netMonitor = NWPathMonitor()
    private var online = true

    private weak var model: AppModel?
    private var candidates: [String] = []
    private var candidateIndex = 0
    private var retriedThisCandidate = false
    private var pendingSeekMs = 0
    /// The same, when the player was told as it opened it.
    private var soughtMs = 0
    private var startedReported = false
    private var timer: Timer?
    private var openedAt = Date()
    private var lastProgressReport = Date.distantPast
    private var loadTask: Task<Void, Never>?
    private var lastLiveStop = Date.distantPast
    /// True while waiting to (re)open a stream; state polling is paused meanwhile.
    private var waiting = false
    /// Candidates Apple's player already failed on; VLC plays those.
    private var avRejected = Set<Int>()
    private var avEnded = false
    private var avEndObserver: NSObjectProtocol?
    private var pipChanges: AnyCancellable?

    #if os(iOS)
    private static let avAllowed = true
    #else
    private static let avAllowed = false
    #endif

    /// Addresses Apple's player handles well: HLS and MP4-type files (downloaded or online).
    static func avCanPlay(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ["mp4", "m4v", "mov"].contains(ext) { return true }
        if ext == "m3u8" { return true }
        return !url.isFileURL && url.absoluteString.lowercased().contains(".m3u8")
    }

    var current: PlayItem? { items.indices.contains(index) ? items[index] : nil }
    var isLive: Bool { current?.isLive ?? false }
    /// (One that has been downloaded is a film like any other.)
    var isCatchup: Bool { current?.ref.kind == .catchup && !fromFile }
    /// It's on the phone.
    private var fromFile = false
    var canSeek: Bool { !isLive && durationMs > 0 }
    /// Skipping inside catch-up goes by whole minutes, because that's how providers keep recordings.
    var skipBack: Int { isCatchup ? 60 : 10 }
    var skipForward: Int { isCatchup ? 60 : 30 }
    var fraction: Double { durationMs > 0 ? min(1, max(0, Double(positionMs) / Double(durationMs))) : 0 }

    init(request: PlayerRequest, model: AppModel) {
        items = request.items
        index = request.index
        pendingSeekMs = request.startAtMs
        self.model = model
        #if DEBUG && os(iOS)
        SelfTest.player = self
        Living.born(self)
        #endif
        // Redraw the controls when picture in picture becomes available or starts.
        pipChanges = pip.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        #if os(iOS)
        pip.closed = { [weak self] in self?.windowClosed() }
        pip.opened = { [weak self] in if let r = self?.riggy, r.isAway { r.setAway(true) } }
        #endif
    }

    private var monitorStarted = false

    func start() {
        if !monitorStarted {
            monitorStarted = true
            startMonitor()
            #if os(iOS)
            listens()
            #endif
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        load()
    }

    private func startMonitor() {
        netMonitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(ok) }
        }
        netMonitor.start(queue: DispatchQueue(label: "riggy.player.network"))
    }

    func stop() {
        netMonitor.cancel()
        reportProgress(final: true)
        timer?.invalidate()
        timer = nil
        loadTask?.cancel()
        stopEngines()
        #if os(iOS)
        for o in heard { NotificationCenter.default.removeObserver(o) }
        heard = []
        DownloadManager.shared.watches(false, by: self)
        DownloadManager.shared.hold(false, by: self)
        #endif
    }

    #if os(iOS)
    // MARK: what else the phone does with its sound

    private var heard: [NSObjectProtocol] = []
    /// Something else took the sound while this was playing, a call or an alarm: afterwards it goes on. And that's over, but the app isn't
    /// on the screen again yet.
    private var interrupted = false, resumesLater = false
    /// Since when the app isn't on the screen, unless this goes on in a small window.
    private var hiddenAt: Date?
    private var hidden: Bool { hiddenAt != nil }

    private func listens() {
        let c = NotificationCenter.default, s = AVAudioSession.sharedInstance()
        heard = [
            c.addObserver(forName: AVAudioSession.interruptionNotification, object: s, queue: .main) { [weak self] n in MainActor.assumeIsolated { self?.interruption(n) } },
            c.addObserver(forName: AVAudioSession.routeChangeNotification, object: s, queue: .main) { [weak self] n in MainActor.assumeIsolated { self?.routeChanged(n) } },
            // The part of iOS that plays everything has begun anew, and nothing from before is of any use.
            c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: s, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                    guard let self, !self.userPaused, self.error == nil else { return }
                    if self.canSeek { self.pendingSeekMs = self.positionMs }
                    self.retry()
                }
            },
        ]
    }

    private func interruption(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let kind = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        // (1: the app was asleep, which it's told only afterwards.)
        if n.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt == 1 { return }
        if kind == .began {
            guard !userPaused, error == nil, enginePlaying || !hidden else { return }
            interrupted = true
            // (Apple's own player has paused already, by itself.)
            if enginePlaying { togglePause() } else { userPaused = true; if isLive { livePausedAt = nowMs() } }
        } else if interrupted {
            interrupted = false
            let how = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            guard how.contains(.shouldResume), userPaused else { return }
            if hidden { resumesLater = true } else { goesOn() }
        }
    }
    private func goesOn() {
        // (That can take a moment.)
        DispatchQueue.global(qos: .userInitiated).async {
            try? AVAudioSession.sharedInstance().setActive(true)
            DispatchQueue.main.async { [weak self] in if let self, self.userPaused, !self.hidden { self.togglePause() } }
        }
    }

    /// The headphones are gone: what was only for the ears shouldn't come out of the loudspeaker.
    private func routeChanged(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt, AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable,
              let before = n.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription,
              before.outputs.contains(where: { $0.portType != .builtInSpeaker && $0.portType != .builtInReceiver }) else { return }
        // (It may be paused already: Apple's own player does that by itself.)
        if !userPaused, enginePlaying { togglePause() }
    }
    #endif

    private func stopEngines() {
        vlcIfMade?.stop()
        if usingAlt { alt.stop() }
        av.pause()
        av.replaceCurrentItem(with: nil)
        if let o = avEndObserver { NotificationCenter.default.removeObserver(o); avEndObserver = nil }
        avEnded = false
    }

    #if os(iOS)
    /// Its picture has gone to the television, or has come back from there (see Television).
    func changedScreen(outside: Bool) {
        pip.outside = outside
        if usingAlt && altKind == .riggy { riggy.moved() }
    }
    #endif

    #if os(iOS)
    private var awayTask: Task<Void, Never>?
    /// The app has left the screen while something plays. The small window takes over when somebody does something else on the phone, but not
    /// when it's locked, nor where people have turned that off: then the sound goes on alone, if that's wanted, or all of it waits.
    private func leaves() {
        riggy.setAway(true)
        // (The window takes a moment to be there.)
        after(1.2) { c in if c.isHeardOn, c.riggy.isHeard { c.riggy.setAway(true, seen: false) } else { c.waits() } }
    }
    /// It's to be heard while the phone is locked. (There's nothing to see on a radio station anyway.)
    private var isHeardOn: Bool { model?.settings.listens ?? true || startedReported && !riggy.hasVideo }
    private func after(_ s: Double, _ act: @escaping @MainActor (PlayerController) -> Void) {
        awayTask?.cancel()
        awayTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(s * 1e9))
            guard let self, !Task.isCancelled, self.riggy.isAway, !self.pip.active, !self.userPaused else { return }
            act(self)
        }
    }
    private func waits() { hiddenAt = hiddenAt ?? Date(); riggy.pause(); riggy.setBackgrounded(true) }
    /// The small window is gone. If that didn't bring the app back, nobody wants to see it any more.
    private func windowClosed() { if riggy.isAway { after(0.8) { $0.waits() } } }
    /// Something begins while the app isn't on the screen, from the lock screen for example: nobody's there who'd see a picture.
    private func heardOnly() {
        guard hidden || riggy.isAway, !pip.active else { return }
        hiddenAt = nil; riggy.setAway(true, seen: false); riggy.setBackgrounded(false)
    }
    #endif

    /// The app went to the background. Apple's player carries on in picture in picture; VLC can't
    /// show video there, so it pauses instead of playing sound on its own.
    func enteredBackground() {
        #if os(iOS)
        if usingAlt && altKind == .riggy {
            if !userPaused, error == nil, pip.willContinueInBackground || isHeardOn { return leaves() }
            if pip.active { return riggy.setAway(true) }
        }
        hiddenAt = hiddenAt ?? Date()
        #endif
        if usingAlt { alt.pause(); alt.setBackgrounded(true); return }
        if !usingAV, let vlc = vlcIfMade, vlc.isPlaying { vlc.pause() }
    }

    func enteredForeground() {
        #if os(iOS)
        awayTask?.cancel()
        if riggy.isAway { riggy.setAway(false) }
        let away = hiddenAt.map { Date().timeIntervalSince($0) } ?? 0
        hiddenAt = nil
        if resumesLater { resumesLater = false; if usingAlt { alt.setBackgrounded(false) }; return goesOn() }
        // Television has gone on meanwhile, and the connection is most likely gone: what's on now, not the rest of what was in store.
        if away > 15, isLive, !userPaused, error == nil { if usingAlt { alt.setBackgrounded(false) }; return load() }
        #endif
        if usingAlt { alt.setBackgrounded(false); if !userPaused { alt.play() } }
    }

    // MARK: navigation

    func go(to newIndex: Int) {
        guard items.indices.contains(newIndex), newIndex != index else { return }
        reportProgress(final: true)
        if isLive { lastLiveStop = Date() }
        index = newIndex
        pendingSeekMs = items[newIndex].isLive ? 0 : (model?.resumePosition(items[newIndex]) ?? 0)
        load()
    }

    /// Switches to a channel picked from the side panel; its category becomes the channel list.
    func playFromList(_ list: [PlayItem], index i: Int) {
        guard list.indices.contains(i) else { return }
        if list.map(\.id) == items.map(\.id) { go(to: i); return }
        reportProgress(final: true)
        if isLive { lastLiveStop = Date() }
        items = list
        index = i
        pendingSeekMs = 0
        load()
    }

    #if os(iOS)
    /// The same channel with another kind of picture takes this one's place in the list.
    func playInstead(_ item: PlayItem) {
        guard let on = current, item.ref.key != on.ref.key else { return }
        if let i = items.firstIndex(where: { $0.ref.key == item.ref.key }) { return go(to: i) }
        reportProgress(final: true)
        if isLive { lastLiveStop = Date() }
        items[index] = item
        pendingSeekMs = 0
        load()
    }

    /// Looks for the other versions of a channel once it plays, or when it can't be played.
    func findVersions() async {
        let key = current?.ref.key ?? ""
        if versions.contains(where: { $0.id == key }) { return }
        if !versions.isEmpty { versions = [] }
        guard isLive, startedReported || error != nil, let model else { return }
        // The picture comes first. (And when the app opens with a channel, its list comes after it.)
        repeat { try? await Task.sleep(nanoseconds: 700_000_000); if Task.isCancelled { return } } while model.liveShown.isLoading
        guard let ch = current.flatMap({ model.channel(for: $0.ref) }), let pool = model.liveShown.value?.channels else { return }
        let found = await Task.detached(priority: .userInitiated) { Versions.of(ch, in: pool) }.value.filter { !model.isRestricted($0.channel.ref) }
        guard !Task.isCancelled, current?.ref.key == key, found.count > 1 else { return }
        versions = found
    }

    /// What the line can carry, when it can't carry the one that's on.
    var lighter: ChannelVersion? {
        guard let s = struggle, let ch = current.flatMap({ model?.channel(for: $0.ref) }) else { return nil }
        return Versions.lighter(than: ch, comes: s.comes, lines: Int(videoSize.height), in: versions)
    }
    /// Another one, when this one can't be played.
    var instead: ChannelVersion? { error == nil ? nil : current.flatMap { model?.channel(for: $0.ref) }.flatMap { Versions.instead(of: $0, in: versions) } }
    /// It's to stay with this one all the same.
    func putUp() { putsUp = true; struggle = nil }
    #if DEBUG
    /// For a picture of it.
    func pretendStruggle() { struggle = Struggle(words: Details.tooSlow(comes: 14.2e6, needs: 26.1e6), comes: 14.2e6); struggledAt = .distantFuture }
    #endif
    #endif

    /// An episode that was opened by itself ("Continue watching") gets the others of its series around it, so that it goes on
    /// with the next one.
    func findEpisodes() async {
        guard let item = current, item.ref.kind == .episode, items.count == 1, !item.parentId.isEmpty, let model else { return }
        // The picture comes first.
        for _ in 0..<40 where !playing && error == nil { try? await Task.sleep(nanoseconds: 250_000_000); if Task.isCancelled { return } }
        guard let all = await model.episodes(around: item), !Task.isCancelled, items.count == 1, current?.ref.key == item.ref.key,
              let i = all.firstIndex(where: { $0.ref.key == item.ref.key }), all.count > 1 else { return }
        items = all
        index = i
    }

    func next() {
        if index + 1 < items.count { go(to: index + 1) } else if isLive && items.count > 1 { go(to: 0) }
        if isLive { notice = current?.title }
    }
    func previous() {
        if index > 0 { go(to: index - 1) } else if isLive && items.count > 1 { go(to: items.count - 1) }
        if isLive { notice = current?.title }
    }

    private var enginePlaying: Bool { usingAlt ? !alt.isPaused : usingAV ? av.timeControlStatus != .paused : vlcIfMade?.isPlaying ?? false }

    func togglePause() {
        #if os(iOS)
        resumesLater = false
        #endif
        if enginePlaying {
            userPaused = true
            if isLive { livePausedAt = nowMs() }
            if usingAlt { alt.pause() } else if usingAV { av.pause() } else { vlcIfMade?.pause() }
            #if os(iOS)
            pip.invalidate()
            #endif
        } else {
            #if os(iOS)
            // Another app had the sound, and nobody said that it's done with it.
            if interrupted { interrupted = false; DispatchQueue.global(qos: .userInitiated).async { try? AVAudioSession.sharedInstance().setActive(true) } }
            #endif
            userPaused = false
            lastPosAt = Date()
            #if os(iOS)
            if usingAlt, altKind == .riggy { heardOnly() }
            #endif
            // Paused a live channel for a while: carry on from the paused moment using catch-up, if it has it.
            if isLive, let at = livePausedAt, nowMs() - at > 30_000, playFromEarlier(at) {
                livePausedAt = nil
                return
            }
            // Without catch-up, a channel paused for a while starts again at what's on now.
            if isLive, let at = livePausedAt, nowMs() - at > 10_000 { livePausedAt = nil; load(); return }
            livePausedAt = nil
            if usingAlt { alt.play() } else if usingAV { av.play() } else { vlcIfMade?.play() }
            #if os(iOS)
            pip.invalidate()
            #endif
        }
    }

    // MARK: live from earlier (catch-up)

    private var currentChannel: Channel? {
        guard let item = current, item.isLive else { return nil }
        return model?.channel(for: item.ref)
    }

    /// True when the current channel can be watched from the start of the programme on now.
    var canStartOver: Bool {
        guard let ch = currentChannel, ch.hasCatchup, let model else { return false }
        return model.nowNext(ch).0 != nil
    }

    func startOver() {
        guard let ch = currentChannel, let model, let prog = model.nowNext(ch).0,
              let item = model.catchupItem(ch, prog, subtitle: "\(model.shownName(ch)), from the start") else { return }
        switchToEarlier(item)
        notice = "Watching from the start"
    }

    /// Plays the current channel from `startMs` onwards. Returns false when the channel has no catch-up.
    private func playFromEarlier(_ startMs: Int) -> Bool {
        guard let ch = currentChannel, ch.hasCatchup, let model else { return false }
        let start = startMs / 60_000 * 60_000
        let now = nowMs()
        let onNow = model.nowNext(ch).0
        let stop = max(onNow?.stop ?? 0, now) + 60 * 60_000
        let prog = Programme(channelId: ch.epgId, start: start, stop: stop, title: ch.name)
        guard let item = model.catchupItem(ch, prog, subtitle: "Paused at \(Fmt.clock(start, use24h: model.settings.use24h)), behind live") else { return false }
        switchToEarlier(item)
        return true
    }

    private func switchToEarlier(_ item: PlayItem) {
        if liveReturn == nil { liveReturn = (items, index) }
        reportProgress(final: true)
        lastLiveStop = Date()
        items = [item]
        index = 0
        pendingSeekMs = 0
        behindLive = true
        load()
    }

    func goLive() {
        guard let back = liveReturn else { return }
        liveReturn = nil
        behindLive = false
        items = back.items
        index = back.index
        pendingSeekMs = 0
        load()
        notice = "Back to live"
    }

    // MARK: tracks, speed, sleep

    func selectAudio(_ id: Int) {
        if usingAlt {
            alt.selectAudio(id: id)
        } else if usingAV {
            guard let g = avAudioGroup, g.options.indices.contains(id), let it = av.currentItem else { return }
            it.select(g.options[id], in: g)
        } else {
            vlcIfMade?.currentAudioTrackIndex = Int32(id)
        }
        currentAudio = id
        // The next film begins in this language too.
        let language = usingAlt ? alt.altAudio.first { $0.id == id }?.language : usingAV ? avAudioGroup.flatMap { Self.language($0.options[id]) } : nil
        if let language, !language.isEmpty { model?.setSoundIn(language) }
    }

    private static func language(_ o: AVMediaSelectionOption) -> String? { o.extendedLanguageTag.map(Languages.short) }

    /// The subtitles there are, as they're remembered.
    private var subtitleChoices: [(id: Int, language: String, name: String)] {
        if usingAlt { return alt.altSubs.map { ($0.id, $0.language, $0.title) } }
        if usingAV { return avTextGroup?.options.enumerated().map { ($0.offset, Self.language($0.element) ?? "", $0.element.displayName) } ?? [] }
        return subtitleTracks.map { ($0.id, "", $0.name) }
    }
    /// Subtitles are off until somebody turns them on; for that film or series they then stay on.
    private var subtitlesRecalled = false
    private func recallSubtitles() {
        guard !subtitlesRecalled, let item = current, !subtitleChoices.isEmpty else { return }
        subtitlesRecalled = true
        if currentSubtitle < 0, let wanted = model?.settings.subtitles(of: item.soundKey), let id = wanted.best(of: subtitleChoices) { show(subtitle: id) }
    }

    func selectSubtitle(_ id: Int) {
        show(subtitle: id)
        subtitlesRecalled = true
        guard let item = current else { return }
        model?.setSubtitles(item.soundKey, id < 0 ? nil : subtitleChoices.first { $0.id == id }.map { SubtitleChoice(language: $0.language, name: $0.name) })
    }

    private func show(subtitle id: Int) {
        if usingAlt {
            alt.selectSubtitle(id: id < 0 ? nil : id)
        } else if usingAV {
            guard let g = avTextGroup, let it = av.currentItem else { return }
            if id < 0 { it.select(nil, in: g) }
            else if g.options.indices.contains(id) { it.select(g.options[id], in: g) }
        } else {
            vlcIfMade?.currentVideoSubTitleIndex = Int32(id)
        }
        currentSubtitle = id
    }

    func setRate(_ r: Float) {
        rate = r
        if usingAlt {
            alt.rate = r
        } else if usingAV {
            av.defaultRate = r
            if av.rate != 0 { av.rate = r }
        } else {
            vlcIfMade?.rate = r
        }
        notice = r == 1 ? "Normal speed" : "Speed \(r.formatted())×"
    }

    /// Whether loud and quiet can be evened out: only our own engine has the sound in its hands.
    var canEven: Bool { usingAlt && altKind == .riggy }
    func setEven(_ on: Bool) {
        model?.setEvenSound(on)
        riggy.evens = on
        notice = on ? "Loud and quiet are evened out" : "Volume as the channel sends it"
    }

    /// By how much the sound of what's playing is moved, all in all, in milliseconds.
    var soundLater: Int { current.flatMap { model?.settings.lips(of: $0.soundKey) } ?? 0 }
    func moveSound(by ms: Int, everything: Bool) {
        guard let item = current, let model else { return }
        model.moveLips(everything ? nil : item, by: ms)
        riggy.later = Double(soundLater) / 1000
    }

    func setSleep(at date: Date?) {
        sleepAt = date
        if let date {
            let mins = max(1, Int(date.timeIntervalSinceNow / 60 + 0.5))
            notice = "Sleep timer: \(mins) min"
        } else {
            notice = "Sleep timer off"
        }
    }

    func cancelUpNext() { upNextCancelled = true; upNextSeconds = nil }

    private func refreshVlcTracks() {
        let aNames: [Any] = vlc.audioTrackNames ?? []
        let aIdx: [Any] = vlc.audioTrackIndexes ?? []
        var audio: [TrackOption] = []
        for (i, n) in zip(aIdx, aNames) {
            guard let id = (i as? NSNumber)?.intValue, id >= 0 else { continue }
            audio.append(TrackOption(id: id, name: (n as? String).map { $0.isBlank ? "Track \(audio.count + 1)" : $0 } ?? "Track \(audio.count + 1)"))
        }
        let sNames: [Any] = vlc.videoSubTitlesNames ?? []
        let sIdx: [Any] = vlc.videoSubTitlesIndexes ?? []
        var subs: [TrackOption] = []
        for (i, n) in zip(sIdx, sNames) {
            guard let id = (i as? NSNumber)?.intValue, id >= 0 else { continue }
            subs.append(TrackOption(id: id, name: (n as? String).map { $0.isBlank ? "Subtitles \(subs.count + 1)" : $0 } ?? "Subtitles \(subs.count + 1)"))
        }
        if audio != audioTracks { audioTracks = audio }
        if subs != subtitleTracks { subtitleTracks = subs }
        let ca = Int(vlc.currentAudioTrackIndex), cs = Int(vlc.currentVideoSubTitleIndex)
        if ca != currentAudio { currentAudio = ca }
        if cs != currentSubtitle { currentSubtitle = cs }
        recallSubtitles()
        let size = vlc.videoSize
        if size != videoSize { videoSize = size }
    }

    private func loadAVTracks(_ item: AVPlayerItem) {
        Task { [weak self] in
            let asset = item.asset
            let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
            let text = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard let self, self.av.currentItem === item else { return }
            self.avAudioGroup = audio ?? nil
            self.avTextGroup = text ?? nil
            self.audioTracks = (audio ?? nil)?.options.enumerated().map { TrackOption(id: $0.offset, name: $0.element.displayName) } ?? []
            self.subtitleTracks = (text ?? nil)?.options.enumerated().map { TrackOption(id: $0.offset, name: $0.element.displayName) } ?? []
            if let g = audio ?? nil {
                let sel = item.currentMediaSelection.selectedMediaOption(in: g), wanted = self.model?.settings.soundIn ?? ""
                self.currentAudio = sel.flatMap { g.options.firstIndex(of: $0) } ?? -1
                if !wanted.isEmpty, sel.flatMap(Self.language) != wanted, let i = g.options.firstIndex(where: { Self.language($0) == wanted }) {
                    item.select(g.options[i], in: g)
                    self.currentAudio = i
                }
            }
            if let g = text ?? nil, let sel = item.currentMediaSelection.selectedMediaOption(in: g) {
                self.currentSubtitle = g.options.firstIndex(of: sel) ?? -1
            } else {
                self.currentSubtitle = -1
            }
            self.recallSubtitles()
        }
    }

    // MARK: reconnecting

    private func networkChanged(_ ok: Bool) {
        let cameBack = ok && !online
        online = ok
        if cameBack && error != nil {
            reconnects = 0
            notice = "Back online"
            retry()
        }
    }

    /// The stream dropped after it had been playing: quietly reopen it (from the same point for videos).
    private func reconnect() {
        guard current != nil else { return }
        if reconnects >= 5 {
            reconnects = 0
            reconnecting = false
            fail(online
                 ? (isLive ? "The channel stopped and couldn't be reopened. It may be offline right now." : "The video stopped and couldn't be reopened.")
                 : "You're offline. Playback will carry on by itself when the internet is back.")
            return
        }
        reconnects += 1
        lastReconnectAt = Date()
        let resumeAt = isLive || isCatchup ? 0 : positionMs
        if isCatchup { startCatchup(atMinute: positionMs / 60_000) }
        buffering = true
        reconnecting = true
        reopen(after: [0.5, 2, 3, 5, 8][min(reconnects - 1, 4)], seekTo: resumeAt)
    }

    private func seekEngine(toMs ms: Int) {
        if usingAlt { alt.seek(toMs: ms); buffering = true }
        else if usingAV { av.seek(to: CMTime(value: CMTimeValue(ms), timescale: 1000)) }
        else { vlcIfMade?.time = VLCTime(int: Int32(ms)) }
        #if os(iOS)
        pip.invalidate()
        #endif
    }

    func seek(bySeconds s: Int) {
        guard canSeek else { return }
        jumps += 1
        if isCatchup {
            // Always move at least one whole minute the way that was asked.
            let here = positionMs / 60_000
            let steps = max(1, abs(s) / 60)
            jumpCatchup(toMinute: s > 0 ? here + steps : (positionMs % 60_000 > 8_000 ? here - steps + 1 : here - steps))
            return
        }
        let target = max(0, min(durationMs - 1000, positionMs + s * 1000))
        seekEngine(toMs: target)
        positionMs = target
    }

    func seek(toFraction f: Double) {
        guard canSeek else { return }
        jumps += 1
        let target = Int(Double(durationMs) * max(0, min(1, f)))
        if isCatchup { jumpCatchup(toMinute: target / 60_000); return }
        seekEngine(toMs: min(target, durationMs - 1000))
        positionMs = target
    }

    /// Points the addresses at a later minute of the recording.
    private func startCatchup(atMinute minute: Int) {
        guard let item = current, let model, let urls = try? model.catchupUrls(item, fromMinute: minute) else { return }
        candidates = urls
        candidateIndex = min(candidateIndex, max(0, urls.count - 1))
        baseMs = minute * 60_000
    }

    /// Skips inside a recording by asking the provider for it from another minute.
    private func jumpCatchup(toMinute wanted: Int) {
        guard let item = current else { return }
        var last = max(0, (durationMs - 60_000) / 60_000)
        // A programme that's still on can only be watched up to now.
        if item.airedFrom > 0 { last = min(last, max(0, (nowMs() - item.airedFrom) / 60_000 - 1)) }
        let minute = max(0, min(last, wanted))
        reportProgress(final: false)
        startCatchup(atMinute: minute)
        positionMs = baseMs
        error = nil
        buffering = true
        reopen(after: 0.35, seekTo: 0)
    }

    /// Only Apple's player can send a picture to a TV, and only what it plays itself: HLS, and films in MP4.
    var fitsAirPlay: Bool {
        #if os(iOS)
        return usingAlt && startedReported && error == nil && candidates.indices.contains(candidateIndex) && !avRejected.contains(candidateIndex) && URL(string: candidates[candidateIndex]).map(Self.avCanPlay) == true
        #else
        return false
        #endif
    }
    /// It goes on there from the same place, and the button for AirPlay is where this one was.
    func forAirPlay() {
        guard fitsAirPlay else { return }
        altBypass = true
        buffering = true
        airPlayTries = 1
        reopen(after: 0.8, seekTo: isLive || isCatchup ? 0 : positionMs)
    }
    /// How often Apple's player has been asked for that; 0 when it isn't.
    private var airPlayTries = 0
    /// It couldn't. The provider may not have noticed yet that our connection is over; and where there's only one, it may never do:
    /// Apple's player wants several. Then ours goes on.
    private func airPlayFailed() {
        let here = isLive || isCatchup ? 0 : positionMs
        if airPlayTries < 3 { airPlayTries += 1; reopen(after: 2, seekTo: here); return }
        airPlayTries = 0
        altBypass = false
        avRejected.insert(candidateIndex)
        reopen(after: 1, seekTo: here)
        notice = "Your provider doesn't allow AirPlay for this"
    }

    /// Opens the current address again after a short pause, which also gathers quick taps into one request.
    private func reopen(after delay: Double, seekTo ms: Int) {
        loadTask?.cancel()
        waiting = true
        stopEngines()
        loadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.startedReported = false
            self.pendingSeekMs = ms
            self.quietResume = true
            self.lastPosValue = -1
            self.lastPosAt = Date()
            self.openedAt = Date()
            self.playCandidate()
        }
    }

    func retry() { load() }

    // MARK: loading

    private func load() {
        guard let item = current, let model else { return }
        loadTask?.cancel()
        stopEngines()
        avRejected = []
        error = nil
        altBypass = false
        airPlayTries = 0
        errorDetail = ""
        attemptLog = []
        notice = nil
        buffering = true
        playing = false
        baseMs = 0
        positionMs = pendingSeekMs
        durationMs = model.catchupLength(item)
        providerBusy = false
        tooSlow = nil
        #if os(iOS)
        struggle = nil; putsUp = false
        #endif
        busySince = nil
        startedReported = false
        retriedThisCandidate = false
        upNextCancelled = false
        upNextSeconds = nil
        reconnecting = false
        reconnects = 0
        quietResume = false
        userPaused = false
        lastPosValue = -1
        lastPosAt = Date()
        audioTracks = []
        subtitleTracks = []
        currentAudio = -1
        currentSubtitle = -1
        subtitlesRecalled = false
        avAudioGroup = nil
        avTextGroup = nil
        videoSize = .zero
        fromFile = !item.isLive && DownloadManager.shared.localURL(item.ref) != nil
        let s = model.settings.shapeOf[item.soundKey] ?? .sent
        if s != shape { shape = s }
        if item.isLive || isCatchup { rate = 1 }
        do {
            // Recordings resume by asking for them from the minute they were left at.
            let minute = isCatchup ? pendingSeekMs / 60_000 : 0
            candidates = try isCatchup ? model.catchupUrls(item, fromMinute: minute) : model.resolveUrls(item)
            if isCatchup { baseMs = minute * 60_000; positionMs = baseMs; pendingSeekMs = 0 }
            // (A recording from the phone and one from the provider are played in different ways.)
            if fromFile, item.ref.kind == .catchup { candidates = Array(candidates.prefix(1)) }
        } catch {
            fail((error as? UserFacingError)?.message ?? "This item can't be played.")
            return
        }
        candidateIndex = 0
        waiting = true
        #if os(iOS)
        // One connection at a time: a running download waits while something plays from the same provider.
        let online = candidates.first?.hasPrefix("file:") != true
        DownloadManager.shared.watches(online, by: self)
        DownloadManager.shared.hold(online && model.oneConnection(item.ref), by: self)
        #endif
        // Pressing "next channel" quickly only opens the channel it ends on.
        let wait = Date().timeIntervalSince(lastLoadAt) < 1 ? 0.35 : 0
        lastLoadAt = Date()
        loadTask = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            self?.playCandidate()
        }
    }

    private func playCandidate() {
        waiting = false
        guard let item = current, candidates.indices.contains(candidateIndex),
              let url = URL(string: XtreamUrls.tidyScheme(candidates[candidateIndex])) else {
            fail("This stream couldn't be played.")
            return
        }
        if useAlt {
            playWithAlt(url, item: item)
            return
        }
        if usingAlt { alt.stop(); usingAlt = false }
        #if os(iOS)
        pip.useSample = false
        #endif
        if Self.avAllowed && !avRejected.contains(candidateIndex) && Self.avCanPlay(url) {
            playWithAV(url, item: item)
            return
        }
        if usingAV {
            av.pause()
            av.replaceCurrentItem(with: nil)
            usingAV = false
        }
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(item.isLive ? 2000 : 3000)")
        media.addOption(":http-user-agent=\(item.ref.userAgent.ifBlank(Http.userAgent))")
        if !item.ref.referrer.isBlank { media.addOption(":http-referrer=\(item.ref.referrer)") }
        media.addOption(":http-reconnect")
        vlc.media = media
        openedAt = Date()
        vlc.play()
        if rate != 1 { vlc.rate = rate }
    }

    private func playWithAlt(_ url: URL, item: PlayItem) {
        vlcIfMade?.stop()
        if usingAV {
            av.pause()
            av.replaceCurrentItem(with: nil)
            usingAV = false
        }
        let kind = model?.settings.playerEngine == .riggy ? PlayerEngine.riggy : .mpv
        if usingAlt && kind != altKind { alt.stop() }
        altKind = kind
        usingAlt = true
        #if os(iOS)
        pip.useSample = kind == .riggy
        if kind == .riggy { heardOnly() }
        #endif
        openedAt = Date()
        #if os(iOS)
        if kind == .riggy {
            let p = riggy.pipPlayback
            p.onSetPlaying = { [weak self] playing in
                MainActor.assumeIsolated { if let self, self.alt.isPaused == playing { self.togglePause() } }
            }
            p.onSkip = { [weak self] s in MainActor.assumeIsolated { self?.seek(bySeconds: Int(s)) } }
            p.timeline = { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.isLive else { return (0, 0) }
                    return (Double(self.durationMs) / 1000, Double(self.baseMs) / 1000)
                }
            }
        }
        #endif
        if kind == .riggy {
            riggy.soundKey = item.soundKey
            riggy.title = item.title
            riggy.speaks = model?.settings.soundIn ?? ""
            riggy.evens = model?.settings.evenSound ?? false
            riggy.careful = DownloadManager.shared.costs
            riggy.later = Double(model?.settings.lips(of: item.soundKey) ?? 0) / 1000
        }
        alt.open(url, userAgent: item.ref.userAgent.ifBlank(Http.userAgent), referrer: item.ref.referrer, live: item.isLive)
        // A film that goes on from where it was begins there: nothing of its beginning is shown, nor fetched.
        soughtMs = kind == .riggy && !item.isLive ? pendingSeekMs : 0
        if soughtMs > 0 { alt.seek(toMs: soughtMs) }
        if rate != 1 { alt.rate = rate }
    }

    private func tickAlt() {
        alt.pump()
        switch alt.altState {
        case .failed:
            if startedReported { reconnect(); return }
            if !altBypass && !isCatchup && !alt.lastError.hasPrefix("Server returned") {
                // Safety net: something our engine can't read goes to the standard engine
                // (not when the provider refused: asking again with another player won't help).
                logAttempt()
                altBypass = true
                waiting = true
                alt.stop()
                loadTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.playCandidate()
                }
                return
            }
            tryNextCandidate()
            return
        case .ended:
            if !startedReported { tryNextCandidate(); return }
            endedAfterPlaying()
            return
        case .idle, .opening:
            buffering = true
        case .playing:
            buffering = alt.isBuffering
        }
        playing = alt.isPlaying
        let t = alt.timeMs, len = alt.durationMs
        if t > 0 { positionMs = baseMs + t }
        if len > 0 && !isLive && !isCatchup && durationMs != len {
            durationMs = len
            #if os(iOS)
            pip.invalidate()
            #endif
        }
        if altKind == .riggy {
            // Say so only when it takes a moment.
            if riggy.waitingForProvider { if busySince == nil { busySince = Date() } } else { busySince = nil }
            let busy = busySince.map { Date().timeIntervalSince($0) > 1.5 } ?? false
            if busy != providerBusy { providerBusy = busy }
            let speeds = startedReported && buffering ? riggy.tooSlow : nil, slow = speeds.map { Details.tooSlow(comes: $0.comes, needs: $0.needs) }
            if slow != tooSlow { tooSlow = slow }
            #if os(iOS)
            if let speeds, let slow, isLive, !putsUp { struggledAt = Date(); if struggle == nil { struggle = Struggle(words: slow, comes: speeds.comes) } }
            else if struggle != nil, Date().timeIntervalSince(struggledAt) > 25 { struggle = nil }
            #endif
            if riggy.takeSeekFailure() { notice = "This video can't be skipped" }
        }

        if !startedReported && alt.altState == .playing && (alt.hasVideo || t > 0 && (soughtMs == 0 || !alt.isBuffering)) {
            startedReported = true
            buffering = false
            if let item = current { model?.onStarted(item) }
            if pendingSeekMs > 0 {
                if soughtMs != pendingSeekMs { alt.seek(toMs: pendingSeekMs) }
                positionMs = pendingSeekMs
                if !quietResume { notice = "Resumed from \(Fmt.duration(pendingSeekMs))" }
                pendingSeekMs = 0
            }
            startedAgain()
        }
        if startedReported && tickCount % 4 == 0 {
            let a = alt.altAudio, s = alt.altSubs
            let audio = a.enumerated().map { i, t in TrackOption(id: t.id, name: t.name.isEmpty ? "Track \(i + 1)" : t.name) }
            let subs = s.enumerated().map { i, t in TrackOption(id: t.id, name: t.name.isEmpty ? "Subtitles \(i + 1)" : t.name) }
            if audio != audioTracks { audioTracks = audio }
            if subs != subtitleTracks { subtitleTracks = subs }
            let ca = a.first(where: { $0.selected })?.id ?? -1, cs = s.first(where: { $0.selected })?.id ?? -1
            if ca != currentAudio { currentAudio = ca }
            if cs != currentSubtitle { currentSubtitle = cs }
            recallSubtitles()
            let size = alt.videoSize
            if size != videoSize { videoSize = size }
        }
        // The RiggyIPTV engine keeps retrying a busy provider for about 20 seconds itself.
        if !startedReported && Date().timeIntervalSince(openedAt) > (altKind == .riggy ? 60 : 20) { tryNextCandidate(); return }
        if startedReported && Date().timeIntervalSince(lastProgressReport) > 10 { reportProgress(final: false) }
    }

    private func playWithAV(_ url: URL, item: PlayItem) {
        vlcIfMade?.stop()
        if let o = avEndObserver { NotificationCenter.default.removeObserver(o); avEndObserver = nil }
        var options: [String: Any] = [:]
        if !url.isFileURL {
            var headers = ["User-Agent": item.ref.userAgent.ifBlank(Http.userAgent)]
            if !item.ref.referrer.isBlank { headers["Referer"] = item.ref.referrer }
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        let playerItem = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
        avEnded = false
        avEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: playerItem, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.avEnded = true }
        }
        usingAV = true
        av.replaceCurrentItem(with: playerItem)
        openedAt = Date()
        av.defaultRate = rate
        av.play()
    }

    /// Apple's player couldn't play this address: let VLC try the same one.
    private func avFailed() {
        if airPlayTries > 0 { return airPlayFailed() }
        avRejected.insert(candidateIndex)
        av.pause()
        av.replaceCurrentItem(with: nil)
        usingAV = false
        playCandidate()
    }

    private func logAttempt() {
        guard candidates.indices.contains(candidateIndex) else { return }
        let path = candidates[candidateIndex].components(separatedBy: "?")[0].lowercased()
        let kind = path.hasSuffix(".m3u8") ? "HLS" : path.hasSuffix(".ts") ? "TS" : (URL(string: path)?.pathExtension.uppercased() ?? "")
        if usingAlt {
            var why = alt.lastError.isEmpty ? (alt.altState == .opening ? "no response" : "\(alt.altState)") : alt.lastError
            // How the address starts (never the rest of it), which is what this error is about.
            if why.hasPrefix("Protocol") { why += " (\(candidates[candidateIndex].components(separatedBy: ":")[0].prefix(8)))" }
            attemptLog.append("\(kind) in \(altKind == .riggy ? "Riggy engine" : "mpv"): \(why)")
            // Hide stream addresses: they contain the playlist's username and password.
            attemptLog.append(contentsOf: alt.recentLog.suffix(3).map {
                $0.replacingOccurrences(of: #"[a-z]+://\S+"#, with: "[address]", options: .regularExpression)
            })
        } else if usingAV {
            attemptLog.append("\(kind) in Apple player: \(av.currentItem?.error?.localizedDescription ?? "no response")")
        } else {
            attemptLog.append("\(kind) in VLC: \(vlcIfMade?.state == .error ? "error" : "no response")")
        }
    }

    private func tryNextCandidate() {
        logAttempt()
        if reconnecting { reconnect(); return }
        if isCatchup && !retriedThisCandidate && !usingAlt {
            // Catch-up servers often answer "busy" right after a stream stops; retry once after a pause.
            retriedThisCandidate = true
            waiting = true
            stopEngines()
            loadTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                self?.playCandidate()
            }
            return
        }
        candidateIndex += 1
        retriedThisCandidate = false
        if candidateIndex < candidates.count {
            stopEngines()
            playCandidate()
        } else if behindLive && liveReturn != nil {
            goLive()
            notice = "This channel can't be rewound right now. Back to live."
        } else {
            let live = isLive || isCatchup
            fail(live
                 ? "This channel couldn't be played. It may be offline, or your provider may limit how many devices can watch at once."
                 : "This video couldn't be played. It may have been removed by your provider, or the connection dropped.")
        }
    }

    private func fail(_ message: String) {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        errorDetail = (attemptLog.suffix(8) + ["build \(build)"]).joined(separator: " · ")
        waiting = false
        reconnecting = false
        providerBusy = false
        upNextSeconds = nil
        stopEngines()
        buffering = false
        playing = false
        error = message
    }

    // MARK: state polling

    private func tick() {
        if let s = sleepAt, Date() >= s {
            sleepAt = nil
            stop()
            onSleep?()
            return
        }
        guard error == nil, current != nil, !waiting else { return }
        tickCount += 1
        if usingAlt { tickAlt(); afterTick(); return }
        if usingAV { tickAV(); afterTick(); return }
        guard let vlc = vlcIfMade else { return }
        switch vlc.state {
        case .error:
            if startedReported { reconnect() } else { tryNextCandidate() }
            return
        case .ended, .stopped:
            if !startedReported {
                // Ended before anything played: the address didn't work.
                if Date().timeIntervalSince(openedAt) > 1 { tryNextCandidate() }
                return
            }
            endedAfterPlaying()
            return
        case .opening, .buffering:
            buffering = !vlc.isPlaying || (vlc.time.intValue <= 0 && !startedReported)
        case .playing, .esAdded:
            buffering = false
        case .paused:
            buffering = false
        @unknown default:
            break
        }
        playing = vlc.isPlaying
        let t = Int(vlc.time.intValue)
        let len = Int(vlc.media?.length.intValue ?? 0)
        if t > 0 { positionMs = baseMs + t }
        if len > 0 && !isCatchup { durationMs = len }

        if !startedReported && (t > 0 || (vlc.isPlaying && vlc.hasVideoOut)) {
            startedReported = true
            buffering = false
            if let item = current { model?.onStarted(item) }
            if pendingSeekMs > 0 {
                vlc.time = VLCTime(int: Int32(pendingSeekMs))
                if !quietResume { notice = "Resumed from \(Fmt.duration(pendingSeekMs))" }
                pendingSeekMs = 0
            }
            startedAgain()
        }
        if startedReported && tickCount % 4 == 0 {
            refreshVlcTracks()
            if rate != 1 && abs(vlc.rate - rate) > 0.01 && vlc.isPlaying { vlc.rate = rate }
        }
        // Nothing after a long wait: move on to the next address.
        if !startedReported && Date().timeIntervalSince(openedAt) > 25 { tryNextCandidate(); return }
        if startedReported && Date().timeIntervalSince(lastProgressReport) > 10 { reportProgress(final: false) }
        afterTick()
    }

    private func startedAgain() {
        if quietResume {
            quietResume = false
            if reconnecting { notice = "Reconnected" }
        }
        reconnecting = false
    }

    /// Checks shared by both engines: frozen picture, settled reconnects, the next-episode countdown.
    private func afterTick() {
        guard startedReported, error == nil, !waiting else { return }
        if Date().timeIntervalSince(lastReconnectAt) > 45 { reconnects = 0 }
        // Paused (by the viewer, the lock screen or the floating window): nothing is frozen.
        if userPaused || (!playing && !buffering) {
            lastPosAt = Date()
        } else if positionMs != lastPosValue {
            lastPosValue = positionMs
            lastPosAt = Date()
        } else if Date().timeIntervalSince(lastPosAt) > (usingAlt ? 35 : 20) {
            // The picture has been frozen for a while: reopen the stream.
            lastPosAt = Date()
            reconnect()
            return
        }
        updateUpNext()
    }

    private var hasNextEpisode: Bool { current?.ref.kind == .episode && index + 1 < items.count }

    private func updateUpNext() {
        guard hasNextEpisode, model?.settings.autoplayNext ?? true, !upNextCancelled, durationMs > 120_000 else {
            if upNextSeconds != nil { upNextSeconds = nil }
            return
        }
        let left = (durationMs - positionMs) / 1000
        let show: Int? = left >= 0 && left <= 15 ? left : nil
        if show != upNextSeconds { upNextSeconds = show }
    }

    /// The stream ended after it had played. Live channels reopen; videos finish only near their end.
    private func endedAfterPlaying() {
        if isLive { reconnect(); return }
        if isCatchup {
            // Cut off part-way: ask for the rest once or twice. Recordings are often a little short, which is fine.
            let aired = current?.airedFrom ?? 0
            let whole = aired == 0 || aired + durationMs < nowMs()
            if durationMs > 0 && positionMs < durationMs - 180_000 && whole && reconnects < 2 { reconnect() } else if behindLive { goLive() } else { finished() }
            return
        }
        if durationMs > 0 && positionMs < durationMs - 30_000 {
            reconnect()
        } else {
            finished()
        }
    }

    private func tickAV() {
        guard let it = av.currentItem else { return }
        if it.status == .failed { if startedReported { reconnect() } else { avFailed() }; return }
        if avEnded {
            avEnded = false
            if startedReported { endedAfterPlaying() } else { avFailed() }
            return
        }
        let status = av.timeControlStatus
        playing = status == .playing
        buffering = it.status != .readyToPlay || status == .waitingToPlayAtSpecifiedRate
        let t = it.currentTime().seconds
        let d = it.duration.seconds
        if t.isFinite && t > 0 { positionMs = baseMs + Int(t * 1000) }
        if !isLive && !isCatchup && d.isFinite && d > 0 { durationMs = Int(d * 1000) }

        if !startedReported && status == .playing && t > 0 {
            startedReported = true
            buffering = false
            if airPlayTries > 0 { airPlayTries = 0; notice = "Tap AirPlay again to choose your TV" }
            if let item = current { model?.onStarted(item) }
            if pendingSeekMs > 0 {
                av.seek(to: CMTime(value: CMTimeValue(pendingSeekMs), timescale: 1000))
                if !quietResume { notice = "Resumed from \(Fmt.duration(pendingSeekMs))" }
                pendingSeekMs = 0
            }
            startedAgain()
            loadAVTracks(it)
        }
        // Nothing after a while: let VLC try the same address.
        if !startedReported && Date().timeIntervalSince(openedAt) > (airPlayTries > 0 ? 8 : 15) { if reconnecting { reconnect() } else { avFailed() }; return }
        if startedReported && Date().timeIntervalSince(lastProgressReport) > 10 { reportProgress(final: false) }
    }

    private func reportProgress(final: Bool) {
        guard startedReported, let item = current, !item.isLive else { return }
        lastProgressReport = Date()
        if let n = riggy.facts?.whole, n > 0 { model?.weighs(item.ref.key, n) }
        model?.onProgress(item, positionMs: positionMs, durationMs: durationMs, final: final)
    }

    private func finished() {
        reportProgress(final: true)
        upNextSeconds = nil
        if hasNextEpisode && (model?.settings.autoplayNext ?? true) && !upNextCancelled {
            go(to: index + 1)
            notice = "Playing the next episode"
        } else if isLive {
            tryNextCandidate()
        } else {
            playing = false
            onFinished?()
        }
    }
}

/// Picture-in-picture state for the player screen (iPhone and iPad only).
final class PipState: NSObject, ObservableObject {
    @Published var possible = false
    @Published var active = false
    #if os(iOS)
    /// The small window is there, or it's gone.
    var opened: (() -> Void)?, closed: (() -> Void)?
    private(set) var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?

    func attach(_ layer: AVPlayerLayer) {
        guard controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
              let c = AVPictureInPictureController(playerLayer: layer) else { return }
        // Swiping up to the home screen (or opening another app) starts the floating window automatically.
        c.canStartPictureInPictureAutomaticallyFromInline = true
        c.delegate = self
        controller = c
        possibleObservation = c.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
            DispatchQueue.main.async { self?.avPossible = c.isPictureInPicturePossible; self?.refresh() }
        }
    }

    // The RiggyIPTV engine's picture layer has its own picture-in-picture controller.
    private(set) var sampleController: AVPictureInPictureController?
    private var samplePossibleObservation: NSKeyValueObservation?
    private var avPossible = false
    private var samplePossible = false
    /// Which picture picture in picture should use: the RiggyIPTV engine's (true) or Apple's player's.
    var useSample = false {
        didSet {
            guard useSample != oldValue else { return }
            refresh()
        }
    }

    func attachSample(_ layer: AVSampleBufferDisplayLayer, playback: AVPictureInPictureSampleBufferPlaybackDelegate) {
        guard sampleController == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let c = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: playback))
        c.delegate = self
        sampleController = c
        samplePossibleObservation = c.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
            DispatchQueue.main.async { self?.samplePossible = c.isPictureInPicturePossible; self?.refresh() }
        }
        refresh()
    }

    /// The picture is on a television: there's nothing on the phone that could shrink to a small window.
    var outside = false { didSet { if outside != oldValue { refresh() } } }

    private func refresh() {
        // Only the picture in use may start picture in picture by itself when leaving the app.
        controller?.canStartPictureInPictureAutomaticallyFromInline = !useSample && !outside
        sampleController?.canStartPictureInPictureAutomaticallyFromInline = useSample && !outside
        let p = !outside && (useSample ? samplePossible : avPossible)
        if possible != p { possible = p }
    }

    /// Picture in picture would take over when the app goes to the background.
    var willContinueInBackground: Bool { active || (useSample && samplePossible && !outside) }

    func invalidate() { sampleController?.invalidatePlaybackState() }

    func start() { (useSample ? sampleController : controller)?.startPictureInPicture() }
    #endif
}

#if os(iOS)
extension PipState: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.active = true; self.opened?() }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.active = false; self.closed?() }
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // The player screen is still open underneath, so there is nothing to rebuild.
        completionHandler(true)
    }
}
#endif
