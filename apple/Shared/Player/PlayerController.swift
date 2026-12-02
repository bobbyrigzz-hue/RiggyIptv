import Foundation
import SwiftUI
import AVFoundation
import Combine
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
@MainActor
final class PlayerController: ObservableObject {
    let vlc = VLCMediaPlayer()
    let av = AVPlayer()
    let pip = PipState()

    /// True while Apple's player is showing the video.
    @Published private(set) var usingAV = false

    @Published private(set) var items: [PlayItem]
    @Published private(set) var index: Int
    @Published private(set) var buffering = true
    @Published private(set) var playing = false
    @Published private(set) var error: String?
    @Published private(set) var positionMs = 0
    @Published private(set) var durationMs = 0
    @Published var notice: String?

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

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        load()
    }

    func stop() {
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

    func next() { if index + 1 < items.count { go(to: index + 1) } else if isLive && items.count > 1 { go(to: 0) } }
    func previous() { if index > 0 { go(to: index - 1) } else if isLive && items.count > 1 { go(to: items.count - 1) } }

    func togglePause() {
        if usingAV {
            if av.timeControlStatus == .paused { av.play() } else { av.pause() }
        } else {
            if vlc.isPlaying { vlc.pause() } else { vlc.play() }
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
        avRejected = []
        error = nil
        notice = nil
        buffering = true
        playing = false
        positionMs = 0
        durationMs = 0
        startedReported = false
        retriedThisCandidate = false
        do {
            candidates = try model.resolveUrls(item)
        } catch {
            fail((error as? UserFacingError)?.message ?? "This item can't be played.")
            return
        }
        candidateIndex = 0
        waiting = true
        // Providers often allow one connection at a time: give the previous live stream a moment to close.
        let wait = item.ref.kind == .catchup && Date().timeIntervalSince(lastLiveStop) < 5 ? 1.5 : 0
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
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(item.isLive ? 2000 : 3000)")
        media.addOption(":http-user-agent=\(item.ref.userAgent.ifBlank(Http.userAgent))")
        if !item.ref.referrer.isBlank { media.addOption(":http-referrer=\(item.ref.referrer)") }
        media.addOption(":http-reconnect")
        vlc.media = media
        openedAt = Date()
        vlc.play()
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
        av.replaceCurrentItem(with: playerItem)
        openedAt = Date()
        av.play()
    }

    /// Apple's player couldn't play this address: let VLC try the same one.
    private func avFailed() {
        avRejected.insert(candidateIndex)
        av.pause()
        av.replaceCurrentItem(with: nil)
        usingAV = false
        playCandidate()
    }

    private func tryNextCandidate() {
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
        candidateIndex += 1
        retriedThisCandidate = false
        if candidateIndex < candidates.count {
            stopEngines()
            playCandidate()
        } else {
            let live = isLive || isCatchup
            fail(live
                 ? "This channel couldn't be played. It may be offline, or your provider may limit how many devices can watch at once."
                 : "This video couldn't be played. It may have been removed by your provider, or the connection dropped.")
        }
    }

    private func fail(_ message: String) {
        waiting = false
        stopEngines()
        buffering = false
        playing = false
        error = message
    }

    // MARK: state polling

    private func tick() {
        guard error == nil, current != nil, !waiting else { return }
        if usingAV { tickAV(); return }
        switch vlc.state {
        case .error:
            tryNextCandidate()
            return
        case .ended, .stopped:
            if !startedReported {
                // Ended before anything played: the address didn't work.
                if Date().timeIntervalSince(openedAt) > 1 { tryNextCandidate() }
                return
            }
            if vlc.state == .ended { finished() }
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
        if t > 0 { positionMs = t }
        if len > 0 { durationMs = len }

        if !startedReported && (t > 0 || (vlc.isPlaying && vlc.hasVideoOut)) {
            startedReported = true
            buffering = false
            if let item = current { model?.onStarted(item) }
            if pendingSeekMs > 0 {
                vlc.time = VLCTime(int: Int32(pendingSeekMs))
                notice = "Resumed from \(Fmt.duration(pendingSeekMs))"
                pendingSeekMs = 0
            }
        }
        // Nothing after a long wait: move on to the next address.
        if !startedReported && Date().timeIntervalSince(openedAt) > 25 { tryNextCandidate() }
        if startedReported && Date().timeIntervalSince(lastProgressReport) > 10 { reportProgress(final: false) }
    }

    private func tickAV() {
        guard let it = av.currentItem else { return }
        if it.status == .failed { avFailed(); return }
        if avEnded {
            avEnded = false
            if startedReported { finished() } else { avFailed() }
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
                notice = "Resumed from \(Fmt.duration(pendingSeekMs))"
                pendingSeekMs = 0
            }
        }
        // Nothing after a while: let VLC try the same address.
        if !startedReported && Date().timeIntervalSince(openedAt) > 15 { avFailed(); return }
        if startedReported && Date().timeIntervalSince(lastProgressReport) > 10 { reportProgress(final: false) }
    }

    private func reportProgress(final: Bool) {
        guard startedReported, let item = current, !item.isLive else { return }
        lastProgressReport = Date()
        model?.onProgress(item, positionMs: positionMs, durationMs: durationMs, final: final)
    }

    private func finished() {
        reportProgress(final: true)
        if let item = current, item.ref.kind == .episode, index + 1 < items.count {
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
