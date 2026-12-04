import Foundation
import SwiftUI
import AVFoundation
import Combine
import Network
#if os(iOS)
import AVKit
#endif
import VLCKit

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
    /// A new VLC player for every stream: reusing one while it is still stopping the last stream
    /// makes it ignore the next play() when channels are switched quickly.
    private(set) var vlc = VLCMediaPlayer()
    private weak var vlcView: UIView?
    private var retiredPlayers: [VLCMediaPlayer] = []

    func attachVideoView(_ view: UIView) {
        vlcView = view
        vlc.drawable = view
    }

    private func freshVlcPlayer() {
        let old = vlc
        old.stop()
        retiredPlayers.append(old)
        // Keep the old player alive while it finishes closing its connection.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.retiredPlayers.removeAll { $0 === old }
        }
        let p = VLCMediaPlayer()
        if let v = vlcView { old.drawable = nil; p.drawable = v }
        vlc = p
    }
    let av = AVPlayer()
    let pip = PipState()

    /// True while Apple's player is showing the video.
    @Published private(set) var usingAV = false

    @Published private(set) var items: [PlayItem]
    @Published private(set) var index: Int
    @Published private(set) var buffering = true
    @Published private(set) var playing = false
    @Published private(set) var error: String?
    /// What was tried before the error, shown in small print so problems can be diagnosed.
    @Published private(set) var errorDetail = ""
    private var attemptLog: [String] = []
    private var liveRetries = 0
    private var vlcFresh = false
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
    @Published private(set) var videoSize: CGSize = .zero
    @Published private(set) var sleepAt: Date?
    /// Seconds until the next episode starts, shown near the end of an episode.
    @Published private(set) var upNextSeconds: Int?
    @Published private(set) var reconnecting = false
    /// Set while watching a live channel from earlier (paused or started over); "Go live" returns.
    @Published private(set) var behindLive = false
    /// Called when the sleep timer stops playback.
    var onSleep: (() -> Void)?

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
    private var avStartedAt = Date()
    private var avVideoChecked = false
    /// HEVC from IPTV providers often shows as a grey picture with the phone's hardware decoder,
    /// so once a channel turns out to be HEVC it's played with VLC's software decoder instead.
    private var vlcSoftware = false
    private var vlcCodecChecked = false
    private static let softwareKey = "riggy.softwareDecodeChannels"
    private var avAudioGroup: AVMediaSelectionGroup?
    private var avTextGroup: AVMediaSelectionGroup?
    private let netMonitor = NWPathMonitor()
    private var online = true

    private weak var model: AppModel?
    private var candidates: [String] = []
    private var candidateIndex = 0
    private var retriedThisCandidate = false
    private var pendingSeekMs = 0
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
    var canSeek: Bool { !isLive && durationMs > 0 }

    init(request: PlayerRequest, model: AppModel) {
        items = request.items
        index = request.index
        pendingSeekMs = request.startAtMs
        self.model = model
        // Redraw the controls when picture in picture becomes available or starts.
        pipChanges = pip.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    private var monitorStarted = false

    func start() {
        if !monitorStarted {
            monitorStarted = true
            startMonitor()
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
    }

    private func stopEngines() {
        vlc.stop()
        av.pause()
        av.replaceCurrentItem(with: nil)
        if let o = avEndObserver { NotificationCenter.default.removeObserver(o); avEndObserver = nil }
        avEnded = false
    }

    /// The app went to the background. Apple's player carries on in picture in picture; VLC can't
    /// show video there, so it pauses instead of playing sound on its own.
    func enteredBackground() {
        if !usingAV && vlc.isPlaying { vlc.pause() }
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

    func next() {
        if index + 1 < items.count { go(to: index + 1) } else if isLive && items.count > 1 { go(to: 0) }
        if isLive { notice = current?.title }
    }
    func previous() {
        if index > 0 { go(to: index - 1) } else if isLive && items.count > 1 { go(to: items.count - 1) }
        if isLive { notice = current?.title }
    }

    private var enginePlaying: Bool { usingAV ? av.timeControlStatus != .paused : vlc.isPlaying }

    func togglePause() {
        if enginePlaying {
            userPaused = true
            if isLive { livePausedAt = nowMs() }
            if usingAV { av.pause() } else { vlc.pause() }
        } else {
            userPaused = false
            lastPosAt = Date()
            // Paused a live channel for a while: carry on from the paused moment using catch-up, if it has it.
            if isLive, let at = livePausedAt, nowMs() - at > 30_000, playFromEarlier(at) {
                livePausedAt = nil
                return
            }
            livePausedAt = nil
            if usingAV { av.play() } else { vlc.play() }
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
              let item = model.catchupItem(ch, prog, subtitle: "\(ch.name)  ·  From the start") else { return }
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
        guard let item = model.catchupItem(ch, prog, subtitle: "Paused at \(Fmt.clock(start, use24h: model.settings.use24h))  ·  Behind live") else { return false }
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
        if usingAV {
            guard let g = avAudioGroup, g.options.indices.contains(id), let it = av.currentItem else { return }
            it.select(g.options[id], in: g)
        } else {
            vlc.selectTrack(at: id, type: .audio)
        }
        currentAudio = id
    }

    func selectSubtitle(_ id: Int) {
        if usingAV {
            guard let g = avTextGroup, let it = av.currentItem else { return }
            if id < 0 { it.select(nil, in: g) }
            else if g.options.indices.contains(id) { it.select(g.options[id], in: g) }
        } else {
            if id < 0 { vlc.deselectAllTextTracks() } else { vlc.selectTrack(at: id, type: .text) }
        }
        currentSubtitle = id
    }

    func setRate(_ r: Float) {
        rate = r
        if usingAV {
            av.defaultRate = r
            if av.rate != 0 { av.rate = r }
        } else {
            vlc.rate = r
        }
        notice = r == 1 ? "Normal speed" : "Speed \(r.formatted())×"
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
        let aT = vlc.audioTracks, sT = vlc.textTracks
        let audio = aT.enumerated().map { i, t in TrackOption(id: i, name: t.trackName.isBlank ? "Track \(i + 1)" : t.trackName) }
        let subs = sT.enumerated().map { i, t in TrackOption(id: i, name: t.trackName.isBlank ? "Subtitles \(i + 1)" : t.trackName) }
        if audio != audioTracks { audioTracks = audio }
        if subs != subtitleTracks { subtitleTracks = subs }
        let ca = aT.firstIndex(where: { $0.isSelected }) ?? -1, cs = sT.firstIndex(where: { $0.isSelected }) ?? -1
        if ca != currentAudio { currentAudio = ca }
        if cs != currentSubtitle { currentSubtitle = cs }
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
            if let g = audio ?? nil, let sel = item.currentMediaSelection.selectedMediaOption(in: g) {
                self.currentAudio = g.options.firstIndex(of: sel) ?? -1
            }
            if let g = text ?? nil, let sel = item.currentMediaSelection.selectedMediaOption(in: g) {
                self.currentSubtitle = g.options.firstIndex(of: sel) ?? -1
            } else {
                self.currentSubtitle = -1
            }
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
    private func reconnect(_ why: String = "dropped") {
        guard current != nil else { return }
        attemptLog.append("reconnect \(reconnects + 1): \(why)")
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
        let resumeAt = isLive ? 0 : positionMs
        let delay = [1.0, 2, 3, 5, 8][min(reconnects - 1, 4)]
        loadTask?.cancel()
        waiting = true
        stopEngines()
        buffering = true
        reconnecting = true
        loadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.startedReported = false
            self.pendingSeekMs = resumeAt
            self.quietResume = true
            self.lastPosValue = -1
            self.lastPosAt = Date()
            self.openedAt = Date()
            self.playCandidate()
        }
    }

    private func seekEngine(toMs ms: Int) {
        if usingAV { av.seek(to: CMTime(value: CMTimeValue(ms), timescale: 1000)) }
        else { vlc.time = VLCTime(int: Int32(ms)) }
    }

    func seek(bySeconds s: Int) {
        guard canSeek else { return }
        let target = max(0, min(durationMs - 1000, positionMs + s * 1000))
        seekEngine(toMs: target)
        positionMs = target
    }

    func seek(toFraction f: Double) {
        guard canSeek else { return }
        let target = Int(Double(durationMs) * max(0, min(1, f)))
        seekEngine(toMs: target)
        positionMs = target
    }

    func retry() { load() }

    // MARK: loading

    private func load() {
        guard let item = current, let model else { return }
        loadTask?.cancel()
        stopEngines()
        vlcSoftware = false
        avRejected = []
        error = nil
        notice = nil
        buffering = true
        playing = false
        positionMs = 0
        durationMs = 0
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
        avAudioGroup = nil
        avTextGroup = nil
        videoSize = .zero
        if item.isLive || item.ref.kind == .catchup { rate = 1 }
        do {
            candidates = try model.resolveUrls(item)
            // Channels that needed VLC before (e.g. HEVC) start with their .ts address straight away.
            if item.isLive && Self.isTsOnly(item.ref.key) {
                candidates = candidates.filter { !Self.isHls($0) } + candidates.filter { Self.isHls($0) }
            }
        } catch {
            fail((error as? UserFacingError)?.message ?? "This item can't be played.")
            return
        }
        candidateIndex = 0
        attemptLog = []
        errorDetail = ""
        liveRetries = 0
        waiting = true
        // Providers often allow one connection at a time: give the previous live stream a moment to close.
        // Switching channels: the provider has to see the last stream close before it accepts the next.
        let sinceStop = Date().timeIntervalSince(lastLiveStop)
        let wait = (item.isLive || item.ref.kind == .catchup) && sinceStop < 3 ? max(0.5, 1.5 - sinceStop) : 0
        loadTask = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            self?.playCandidate()
        }
    }

    private func playCandidate() {
        waiting = false
        guard let item = current, candidates.indices.contains(candidateIndex),
              let url = URL(string: candidates[candidateIndex]) else {
            fail("This stream couldn't be played.")
            return
        }
        if Self.avAllowed && !avRejected.contains(candidateIndex) && Self.avCanPlay(url) {
            playWithAV(url, item: item)
            return
        }
        if usingAV {
            av.pause()
            av.replaceCurrentItem(with: nil)
            usingAV = false
        }
        guard let media = VLCMedia(url: url) else { tryNextCandidate(); return }
        vlcCodecChecked = false
        media.addOption(":network-caching=\(item.isLive ? 2000 : 3000)")
        media.addOption(":http-user-agent=\(item.ref.userAgent.ifBlank(Http.userAgent))")
        if !item.ref.referrer.isBlank { media.addOption(":http-referrer=\(item.ref.referrer)") }
        media.addOption(":http-reconnect")
        vlcFresh = false
        freshVlcPlayer()
        vlc.media = media
        openedAt = Date()
        vlc.play()
        if rate != 1 { vlc.rate = rate }
    }

    private func playWithAV(_ url: URL, item: PlayItem) {
        vlc.stop()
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
        avVideoChecked = false
        av.replaceCurrentItem(with: playerItem)
        openedAt = Date()
        av.defaultRate = rate
        av.play()
    }

    /// Apple's player couldn't play this address: let VLC try the same one.
    private func avFailed() {
        let reason = av.currentItem?.error.map { ($0 as NSError).localizedDescription } ?? (startedReported ? "no picture" : "no response")
        logAttempt("Apple player", reason)
        avRejected.insert(candidateIndex)
        av.pause()
        av.replaceCurrentItem(with: nil)
        usingAV = false
        // Live HLS that Apple's player can't show (often HEVC): VLC plays the MPEG-TS version far better
        // than the same HLS address, so go straight to the .ts one, and remember it for this channel.
        if isLive, candidates.indices.contains(candidateIndex), Self.isHls(candidates[candidateIndex]),
           let tsIndex = candidates.indices.first(where: { $0 > candidateIndex && !Self.isHls(candidates[$0]) }) {
            if let key = current?.ref.key { Self.rememberTsOnly(key) }
            candidateIndex = tsIndex
            retriedThisCandidate = false
            waitThenPlay()
            return
        }
        playCandidate()
    }

    /// Gives the provider a moment to free the previous connection (many accounts allow only one at a time).
    private func waitThenPlay() {
        waiting = true
        stopEngines()
        buffering = true
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.openedAt = Date()
            self.playCandidate()
        }
    }

    private static func isHls(_ address: String) -> Bool { address.lowercased().before("?").hasSuffix(".m3u8") }

    private static let tsOnlyKey = "riggy.tsOnlyChannels"
    private static func rememberSoftware(_ key: String) {
        var list = UserDefaults.standard.stringArray(forKey: softwareKey) ?? []
        guard !list.contains(key) else { return }
        list.append(key)
        UserDefaults.standard.set(Array(list.suffix(500)), forKey: softwareKey)
    }
    private static func needsSoftware(_ key: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: softwareKey) ?? []).contains(key)
    }

    private static func rememberTsOnly(_ key: String) {
        var list = UserDefaults.standard.stringArray(forKey: tsOnlyKey) ?? []
        guard !list.contains(key) else { return }
        list.append(key)
        UserDefaults.standard.set(Array(list.suffix(500)), forKey: tsOnlyKey)
    }
    private static func isTsOnly(_ key: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: tsOnlyKey) ?? []).contains(key)
    }

    private func tryNextCandidate() {
        if reconnecting { reconnect(); return }
        let isCatchup = current?.ref.kind == .catchup
        if isCatchup && !retriedThisCandidate {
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
        if !usingAV { logAttempt("VLC", vlc.state == .error ? "error" : "no response") }
        candidateIndex += 1
        retriedThisCandidate = false
        if candidateIndex >= candidates.count && isLive && liveRetries < 3 && !behindLive {
            // Providers often refuse a new stream for a few seconds after the last one stopped
            // (one-device accounts, fast channel changes). Try again, waiting longer each time.
            liveRetries += 1
            let delay = UInt64(liveRetries * 2) * 1_000_000_000
            candidateIndex = 0
            avRejected = []
            reconnecting = false
            waiting = true
            stopEngines()
            buffering = true
            loadTask?.cancel()
            loadTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let self else { return }
                self.openedAt = Date()
                self.playCandidate()
            }
            return
        }
        if candidateIndex < candidates.count {
            if isLive { waitThenPlay() } else { stopEngines(); playCandidate() }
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

    private func logAttempt(_ engine: String, _ result: String) {
        guard candidates.indices.contains(candidateIndex) else { return }
        let address = candidates[candidateIndex].lowercased().before("?")
        let kind = address.hasSuffix(".m3u8") ? "HLS" : address.hasSuffix(".ts") ? "TS" : (URL(string: address)?.pathExtension.uppercased()).map { $0.isEmpty ? "stream" : $0 } ?? "stream"
        attemptLog.append("\(kind) in \(engine): \(result)")
    }

    private func fail(_ message: String) {
        errorDetail = (attemptLog.suffix(6) + ["build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")"]).joined(separator: " · ")
        waiting = false
        reconnecting = false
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
        if usingAV { tickAV(); afterTick(); return }
        // VLC reports the new stream's state a moment after play(). Until then it still shows the
        // previous one (stopped, old time), so nothing it says counts until it is opening or playing.
        if !vlcFresh {
            if vlc.state == .opening || vlc.state == .playing || vlc.state == .error {
                vlcFresh = true
            } else {
                if Date().timeIntervalSince(openedAt) > 10 { tryNextCandidate() }
                return
            }
        }
        switch vlc.state {
        case .error:
            if startedReported { reconnect("VLC error") } else { tryNextCandidate() }
            return
        case .stopping:
            return // wait until it has fully stopped
        case .stopped:
            if !startedReported {
                // Ended before anything played: the address didn't work.
                if Date().timeIntervalSince(openedAt) > 1 { tryNextCandidate() }
                return
            }
            endedAfterPlaying()
            return
        case .opening, .nothingSpecial:
            buffering = !vlc.isPlaying || (vlc.time.intValue <= 0 && !startedReported)
        case .playing:
            buffering = false
        case .paused:
            buffering = false
        @unknown default:
            break
        }
        playing = vlc.isPlaying
        let t = Int(vlc.time.intValue)
        let len = Int(vlc.media?.length.intValue ?? 0)
        if t > 0 { positionMs = t }
        if len > 0 { durationMs = len }

        if !startedReported && vlc.state == .playing && (t > 0 || vlc.hasVideoOut) {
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
        // A refused stream never answers, so give up sooner on live (it will be retried).
        if !startedReported && Date().timeIntervalSince(openedAt) > (isLive ? 10 : 25) { tryNextCandidate(); return }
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
    private var lastVlcProgress: UInt64 = 0
    /// VLC received or decoded something since the last check (its clock can stand still on live streams).
    private func vlcProgressed() -> Bool {
        guard !usingAV, let st = vlc.media?.statistics else { return false }
        let v = st.readBytes &+ UInt64(st.decodedVideo)
        defer { lastVlcProgress = v }
        return v != lastVlcProgress && lastVlcProgress != 0
    }

    private func afterTick() {
        guard startedReported, error == nil, !waiting else { return }
        if Date().timeIntervalSince(lastReconnectAt) > 45 { reconnects = 0 }
        // Paused (by the viewer, the lock screen or the floating window): nothing is frozen.
        if userPaused || (!playing && !buffering) {
            lastPosAt = Date()
        } else if positionMs != lastPosValue || vlcProgressed() {
            lastPosValue = positionMs
            lastPosAt = Date()
        } else if Date().timeIntervalSince(lastPosAt) > 20 {
            // The picture has been frozen for 20 seconds: reopen the stream.
            lastPosAt = Date()
            reconnect("frozen 20s")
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
        if isLive { reconnect("stream ended") ; return }
        if durationMs > 0 && positionMs < durationMs - 30_000 && current?.ref.kind != .catchup {
            reconnect()
        } else {
            finished()
        }
    }

    private func tickAV() {
        guard let it = av.currentItem else { return }
        if it.status == .failed { if startedReported { reconnect("Apple player failed") } else { avFailed() }; return }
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
        if t.isFinite && t > 0 { positionMs = Int(t * 1000) }
        if !isLive && d.isFinite && d > 0 { durationMs = Int(d * 1000) }

        if !startedReported && status == .playing && t > 0 {
            startedReported = true
            buffering = false
            if let item = current { model?.onStarted(item) }
            if pendingSeekMs > 0 {
                av.seek(to: CMTime(value: CMTimeValue(pendingSeekMs), timescale: 1000))
                if !quietResume { notice = "Resumed from \(Fmt.duration(pendingSeekMs))" }
                pendingSeekMs = 0
            }
            startedAgain()
            loadAVTracks(it)
            avStartedAt = Date()
        }
        // Playing but no picture after a few seconds: usually HEVC (H.265) packed in a way Apple's player
        // can't show. Hand the same address to VLC, which can.
        if startedReported && !avVideoChecked && Date().timeIntervalSince(avStartedAt) > 5 {
            avVideoChecked = true
            if it.presentationSize == .zero {
                if !isLive && positionMs > 0 { pendingSeekMs = positionMs }
                startedReported = false
                quietResume = true
                avFailed()
                return
            }
        }
        // Nothing after a while: let VLC try the same address.
        if !startedReported && Date().timeIntervalSince(openedAt) > 15 { if reconnecting { reconnect() } else { avFailed() }; return }
        if startedReported && Date().timeIntervalSince(lastProgressReport) > 10 { reportProgress(final: false) }
    }

    private func reportProgress(final: Bool) {
        guard startedReported, let item = current, !item.isLive else { return }
        lastProgressReport = Date()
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
        }
    }
}

/// Picture-in-picture state for the player screen (iPhone and iPad only).
final class PipState: NSObject, ObservableObject {
    @Published var possible = false
    @Published var active = false
    #if os(iOS)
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
            DispatchQueue.main.async { self?.possible = c.isPictureInPicturePossible }
        }
    }

    func start() { controller?.startPictureInPicture() }
    #endif
}

#if os(iOS)
extension PipState: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.active = true }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.active = false }
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // The player screen is still open underneath, so there is nothing to rebuild.
        completionHandler(true)
    }
}
#endif
