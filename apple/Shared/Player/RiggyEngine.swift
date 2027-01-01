#if os(iOS)
import Foundation
import UIKit
import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import Libavformat
import Libavcodec
import Libavutil
import Libswresample
import Libswscale
import os

// MARK: - The view

/// The picture: Apple's sample-buffer layer. It is the view's own layer, so it always matches the
/// view's size, whichever way the phone is turned.
final class RiggyVideoView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        displayLayer.videoGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Engine

/// RiggyIPTV's own player engine.
///
/// FFmpeg opens and reads the stream (any IPTV format: MPEG-TS, HLS, MKV, MP4…) and decodes it,
/// using the phone's hardware decoder (VideoToolbox) for H.264 / HEVC / 10-bit and FFmpeg's own
/// decoders for everything else (MPEG-2 SD channels, AC-3 sound…). The decoded pictures and sound
/// go to Apple's sample-buffer renderers, kept in sync by one clock.
///
/// Every stream gets its own reading thread. Stopping a stream aborts its network reads at once,
/// so the provider sees the old connection close before the next channel opens.
///
/// The public API is used from the main thread only.
@MainActor
final class RiggyEngine {
    enum State: Equatable { case idle, opening, playing, ended, failed(String) }
    /// `language` is "en", or nothing when the stream doesn't say it, and `title` what it calls it besides.
    struct Track: Equatable { let id: Int; let name: String; let selected: Bool; var language = "", title = "" }
    /// What is known about the stream that's playing.
    struct Facts: Equatable {
        /// How it's packed, as FFmpeg calls it.
        var format = ""
        var width = 0, height = 0, interlaced = false, perSecond = 0.0, picture = ""
        /// The phone's own hardware makes the pictures.
        var byPhone = false
        var sound = "", channels = 0, hz = 0
        /// All that has come in so far, and how many seconds of it haven't been played yet.
        var bytes = 0, inStore = 0.0
        /// How big the whole file is, 0 if that isn't known or there's no end to it.
        var whole: Int64 = 0
        /// In bits a second: what the stream needs and what comes in, as far as that's known; and that it comes in too slowly.
        var needs = 0.0, comes = 0.0, slow = false
        /// How often it had to stop lately, what of its sound and how many of its pictures came damaged, how many pictures were left
        /// out, how often the decoder was made anew, and how long one picture takes it, in seconds.
        var stops = 0, damagedSound = 0, damagedPictures = 0, skipped = 0, renewed = 0, each = 0.0
        /// How often the clock stood still without a reason, and was set going again.
        var woken = 0
        /// What the sound is played with, while loud and quiet are evened out.
        var louder: Float?
        /// When the last picture is shown, and when that would have been if the sound weren't moved.
        var shown = 0.0, meant = 0.0
        #if DEBUG
        /// How many were largely of that grey that a decoder puts where it knows nothing.
        var greys = 0
        #endif
    }

    #if DEBUG
    /// For the tests: a phone that takes so long for every picture.
    nonisolated(unsafe) static var toll = 0.0
    /// And what it does, for finding out why.
    nonisolated(unsafe) static var diary: ((String) -> Void)?
    /// What FFmpeg's decoder makes is taken for the work of the phone's own.
    nonisolated(unsafe) static var asPhone = false
    /// How often iOS threw the sound away, and how often the clock was set going again, since the app was started.
    nonisolated(unsafe) static var thrown = 0, wakes = 0
    static func forget() { carries = [:] }
    #endif
    /// What the next stream is called in the report, and what the last ones went through.
    var title = ""
    private nonisolated(unsafe) static var playbook = Playbook()
    private static let shelf = NSLock()
    fileprivate nonisolated static func keep(_ p: Playbook.Page, lasted: Double) { shelf.lock(); playbook.add(p, lasted: lasted); shelf.unlock() }
    /// What happened to the last streams and to the one that's playing, for finding out why something doesn't play well.
    static func story(clock: (Date) -> String) -> String {
        let on = last.flatMap { $0.isOver ? nil : $0.page }
        shelf.lock(); defer { shelf.unlock() }
        return playbook.text(on, clock: clock)
    }
    /// The last one that was on for a while: how often it had to stop, for how many minutes it was on, and how many seconds ago that was.
    static func lately() -> (stops: Int, minutes: Int, ago: Double) {
        let on = last.flatMap { $0.isOver ? nil : $0.page }
        shelf.lock(); defer { shelf.unlock() }
        guard let p = on ?? playbook.pages.last(where: { $0.lasted > 50 }) ?? playbook.pages.last else { return (0, 0, .infinity) }
        let end = playbook.pages.last.map { $0.at.addingTimeInterval($0.lasted) } ?? p.at
        return (p.waits, Int((p.lasted / 60).rounded()), on != nil ? 0 : Date().timeIntervalSince(end))
    }
    let view = RiggyVideoView()
    private let audioRenderer = AVSampleBufferAudioRenderer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private var session: Session?
    /// The last stream any player opened, so the next one waits for its connection to close,
    /// also when the player screen was closed and opened again in between.
    private static var last: Session?
    private var wantedRate: Float = 1
    private var paused = false
    private var backgrounded = false

    /// The one whose picture is showing.
    private(set) static weak var showing: RiggyEngine?
    /// What on the page wants the picture's light (see RoomLight).
    private var lit: Set<ObjectIdentifier> = [] { didSet { if lit.isEmpty != oldValue.isEmpty { session?.wantsSpots = !lit.isEmpty } } }
    func light(_ who: AnyObject, wants: Bool) { if wants { lit.insert(ObjectIdentifier(who)) } else { lit.remove(ObjectIdentifier(who)) } }
    /// The colours of the picture right now, nil while there is none.
    var spots: [UInt8]? {
        guard let s = session, s.clockStarted else { return nil }
        let t = synchronizer.currentTime()
        return t.isValid && !t.isIndefinite ? s.spots(at: t.seconds) : nil
    }

    init() {
        #if DEBUG
        Living.born(self, view, view.displayLayer, audioRenderer, synchronizer)
        #endif
        synchronizer.addRenderer(view.displayLayer)
        synchronizer.addRenderer(audioRenderer)
        // For a film that's watched faster or slower: made for voices.
        audioRenderer.audioTimePitchAlgorithm = .timeDomain
        // When headphones come or go, for example, iOS throws away the sound that was handed over ahead of its time.
        emptied = NotificationCenter.default.addObserver(forName: .AVSampleBufferAudioRendererWasFlushedAutomatically, object: audioRenderer, queue: .main) { [weak self] n in
            let from = (n.userInfo?[AVSampleBufferAudioRendererFlushTimeKey] as? NSValue)?.timeValue.seconds
            MainActor.assumeIsolated { self?.session?.lostSound(from: from) }
        }
    }
    private var emptied: NSObjectProtocol?

    deinit { MainActor.assumeIsolated { session?.cancel(); if let emptied { NotificationCenter.default.removeObserver(emptied) } } }

    #if DEBUG
    /// For the tests: the clock is stopped from outside, as iOS does when something else takes the sound; and what was handed over is thrown away.
    func trip() { synchronizer.rate = 0 }
    func loseSound(at t: Double? = nil) {
        let now = t.map { CMTime(seconds: $0, preferredTimescale: 1000) } ?? synchronizer.currentTime()
        audioRenderer.flush()
        NotificationCenter.default.post(name: .AVSampleBufferAudioRendererWasFlushedAutomatically, object: audioRenderer, userInfo: [AVSampleBufferAudioRendererFlushTimeKey: NSValue(time: now)])
    }
    #endif

    // MARK: control

    /// It's paid for by the byte, or thin: of a channel in several qualities one that needs less is taken.
    var careful = false
    /// What's playing, and how much came in lately from servers that a quality was too much for: so many bits a second.
    private var opened: (url: URL, userAgent: String, referrer: String, live: Bool)?
    private static var carries: [String: (bits: Int, when: Double)] = [:]

    /// A channel in several qualities that comes in too slowly goes on in one that needs less.
    func pump() {
        guard !paused, let o = opened, let most = session?.wantsLighter else { return }
        let at = timeMs, words = chosenSubtitle
        Self.carries[o.url.host ?? ""] = (most, ticking())
        open(o.url, userAgent: o.userAgent, referrer: o.referrer, live: o.live)
        if !o.live, at > 0 { seek(toMs: at); chosenSubtitle = words }
    }

    func open(_ url: URL, userAgent: String, referrer: String, live: Bool) {
        opened = (url, userAgent, referrer, live)
        let previous = session ?? Self.last
        previous?.cancel()
        synchronizer.setRate(0, time: .zero)
        synchronizer.delaysRateChangeUntilHasSufficientMediaData = !dark
        view.displayLayer.flushAndRemoveImage()
        audioRenderer.flush()
        paused = false
        chosenSubtitle = nil
        let s = Session(url: url.absoluteString, userAgent: userAgent, referrer: referrer, live: live, called: soundKey, title: title, previous: previous,
                        layer: view.displayLayer, audio: audioRenderer, synchronizer: synchronizer)
        s.rate = wantedRate
        s.wantsSpots = !lit.isEmpty
        s.speaks = speaks
        s.careful = careful
        if let c = Self.carries[url.host ?? ""], ticking() - c.when < 300 { s.most = c.bits }
        s.evens = evens
        s.later = later
        s.close = close
        s.goes(away: isAway, dark: dark)
        session = s
        Self.last = s
        Self.showing = self
        s.start()
    }

    func stop() {
        session?.cancel()
        session = nil
        if Self.showing === self { Self.showing = nil }
        synchronizer.rate = 0
        view.displayLayer.flushAndRemoveImage()
        audioRenderer.flush()
    }

    func play() {
        paused = false
        session?.setPaused(false)
    }

    func pause() {
        paused = true
        session?.setPaused(true)
    }

    var isPaused: Bool { paused }

    var state: State { session?.state ?? .idle }
    var isBuffering: Bool { session?.buffering ?? false }
    var isPlaying: Bool { state == .playing && !paused && !isBuffering }
    var hasVideo: Bool { session?.sawVideo ?? false }
    var videoSize: CGSize { session?.videoSize ?? .zero }
    var durationMs: Int { session?.durationMs ?? 0 }
    /// Waiting for the provider to free the connection.
    var waitingForProvider: Bool { session?.waitingForProvider ?? false }
    /// The last skip couldn't be done (the stream doesn't allow it).
    func takeSeekFailure() -> Bool { session?.takeSeekFailure() ?? false }
    var timeMs: Int {
        guard let s = session else { return 0 }
        if let held = s.heldTimeMs { return held }
        guard s.clockStarted else { return 0 }
        let t = synchronizer.currentTime()
        guard t.isValid, !t.isIndefinite else { return 0 }
        return max(0, Int(t.seconds * 1000))
    }
    var lastError: String { if case .failed(let m) = state { return m }; return "" }
    var soundLine: (breaks: Int, seconds: Double) { session?.soundLine ?? (0, 0) }

    /// Loud and quiet are played equally loud (see Evener).
    var evens = false { didSet { if evens != oldValue { session?.evens = evens } } }
    /// By how many seconds the sound is to be later than the picture; sooner when it's less than 0.
    var later = 0.0 { didSet { if later != oldValue { session?.later = later } } }
    /// Pictures are handed over only just before their time, so that a change of `later` is seen at once.
    var close = false { didSet { if close != oldValue { session?.close = close } } }
    /// What the next stream is remembered by, for how loud it is.
    var soundKey = ""
    /// The language the next stream's sound begins in, if it has it: "en".
    var speaks = ""
    /// It has to wait again and again because the stream comes in too slowly: what it needs and what comes in, in bits a second.
    var tooSlow: (needs: Double, comes: Double)? { session?.wantsLighter == nil ? session?.tooSlow : nil }
    /// What the phone itself counts, ever since the app was opened: how many pictures it was given to show, and how many of them it
    /// left out. Not every phone tells.
    func countPictures(_ told: @escaping @MainActor (_ given: Int, _ dropped: Int) -> Void) {
        guard #available(iOS 17.4, *) else { return }
        view.displayLayer.sampleBufferRenderer.loadVideoPerformanceMetrics { m in
            guard let m else { return }
            let given = m.totalNumberOfFrames, dropped = m.numberOfDroppedFrames
            Task { @MainActor in told(given, dropped) }
        }
    }
    /// The one that's playing wants it for its report.
    fileprivate static func counts(for s: Session) {
        guard let e = showing, e.session === s else { return }
        e.countPictures { [weak s] given, dropped in s?.phoneSays(given: given, dropped: dropped) }
    }
    var facts: Facts? {
        guard let s = session, s.state == .playing else { return nil }
        let t = synchronizer.currentTime()
        return s.facts(at: s.clockStarted && t.isValid && !t.isIndefinite ? t.seconds : nil)
    }

    var rate: Float {
        get { wantedRate }
        set { wantedRate = newValue; session?.rate = newValue; if !paused, session?.clockStarted == true { synchronizer.rate = newValue } }
    }

    func seek(toMs ms: Int) { session?.seek(toMs: ms) }

    /// Answers picture in picture's questions (play / pause, live or not) for this engine.
    lazy var pipPlayback = RiggyPipPlayback(engine: self)

    /// The app has left the screen and goes on, or it's back. `seen`: the small window shows the picture. Otherwise there's only the sound, and
    /// no pictures are made: the phone doesn't lend its decoder to an app that isn't to be seen, and FFmpeg's would only make it hot.
    func setAway(_ away: Bool, seen: Bool = true) {
        let was = isAway
        isAway = away; dark = away && !seen
        // It isn't to wait for pictures that don't come.
        synchronizer.delaysRateChangeUntilHasSufficientMediaData = !dark
        session?.goes(away: away, dark: dark)
        guard was, !away, view.displayLayer.status == .failed else { return }
        view.displayLayer.flush()
        session?.cameBack(emptied: true)
    }
    private(set) var isAway = false
    private var dark = false
    /// There's sound in it, or may be: it isn't open yet.
    var isHeard: Bool { state == .opening || !audioTracks.isEmpty }

    func setBackgrounded(_ b: Bool) {
        let was = backgrounded; backgrounded = b
        guard !b else { return }
        // Coming back: the picture layer may have been stopped by the system while in the background, and its decoder is gone.
        let failed = view.displayLayer.status == .failed
        if failed { view.displayLayer.flush() }
        if was { session?.cameBack(emptied: failed) }
    }

    /// The picture is in another place now, on another screen perhaps. What it lost on the way is made again; and while it's paused no
    /// new one would come.
    func moved() {
        func look(still: Bool) {
            let failed = view.displayLayer.status == .failed
            if failed { view.displayLayer.flush() }
            if failed || still { session?.cameBack(emptied: true) }
        }
        look(still: paused)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in if self?.session != nil { look(still: false) } }
    }

    var audioTracks: [Track] { session?.audioTracks ?? [] }
    var subtitleTracks: [Track] { (session?.subtitleTracks ?? []).map { Track(id: $0.id, name: $0.name, selected: $0.id == chosenSubtitle, language: $0.language, title: $0.title) } }
    func selectAudio(id: Int) { session?.selectAudio(stream: id) }
    private var chosenSubtitle: Int?
    func selectSubtitle(id: Int?) { chosenSubtitle = id }
    /// The words to show right now, or "".
    var subtitleText: String {
        guard let id = chosenSubtitle, let s = session else { return "" }
        return s.subtitle(stream: id, at: Double(timeMs) / 1000)
    }
}

// MARK: - Picture in picture

/// Picture in picture for the engine's picture layer: play/pause and skip from the floating window.
/// Live TV shows as live; films and catch-up show their progress.
final class RiggyPipPlayback: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate {
    private weak var engine: RiggyEngine?
    /// Set by the player: pause state goes through it, and skips use its own seeking.
    var onSetPlaying: ((Bool) -> Void)?
    var onSkip: ((Double) -> Void)?
    /// Length and how far the engine's clock is from the start of the programme, in seconds.
    var timeline: (() -> (length: Double, offset: Double))?
    init(engine: RiggyEngine) { self.engine = engine }

    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let f = self.onSetPlaying { f(playing) } else if playing { self.engine?.play() } else { self.engine?.pause() }
            c.invalidatePlaybackState()
        }
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        if let t = timeline?(), t.length > 0 {
            return CMTimeRange(start: CMTime(seconds: -t.offset, preferredTimescale: 1000), duration: CMTime(seconds: t.length, preferredTimescale: 1000))
        }
        return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool {
        MainActor.assumeIsolated { engine?.isPaused ?? false }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion: @escaping () -> Void) {
        let s = skipInterval.seconds
        DispatchQueue.main.async { [weak self] in
            if s.isFinite { self?.onSkip?(s) }
            c.invalidatePlaybackState()
            completion()
        }
    }
}

#if DEBUG
/// What was handed to the loudspeaker lately, for the self test: its films and channels have one steady tone, so it can be told
/// what isn't as it should be.
final class SoundTap: @unchecked Sendable {
    static let shared = SoundTap()
    private let lock = NSLock()
    private var kept: [SoundLine.Stretch] = [], on = false, late = 0.0, long = false
    /// `long`: it's listened to for as long as it takes, and only the last of it is kept.
    func listen(_ yes: Bool, long: Bool = false) { lock.lock(); on = yes; self.long = long; if yes { kept = []; late = 0 }; lock.unlock() }
    /// Another stream begins: what came before belongs to the last one.
    func fresh() { lock.lock(); kept = []; late = 0; lock.unlock() }
    /// `now`: where the clock is, if it's running. What comes after its time isn't heard.
    func add(_ s: SoundLine.Stretch, now: Double?) {
        lock.lock(); defer { lock.unlock() }
        guard on else { return }
        if kept.count >= 600 { if !long { return }; kept.removeFirst(300) }
        kept.append(s)
        if let now, Double(s.start) / 48_000 < now { late += Double(s.end - s.start) / 48_000 }
    }
    /// How loud the last seconds of it are, in LUFS.
    func loudness() -> Double {
        lock.lock(); let some = kept.suffix(60); lock.unlock()
        var m = Evener()
        for s in some { s.samples.withUnsafeBufferPointer { p in var i = 0; while i + 480 <= p.count { _ = m.listen(p.baseAddress! + i, frames: 240); i += 480 } } }
        return m.loudness
    }
    /// How long it was, how often a piece wasn't joined to the one before, the loudest of it, how much of it isn't the tone, and
    /// how much of it came too late to be heard.
    func heard(tone hz: Double) -> (seconds: Double, holes: Int, top: Float, rest: Double, late: Double) {
        lock.lock(); let all = kept, after = late; lock.unlock()
        var holes = 0, top: Float = 0, n = 0, rests: [Double] = []
        for (i, s) in all.enumerated() {
            if i > 0, s.start != all[i - 1].end { holes += 1 }
            n += s.samples.count / 2; top = max(top, s.samples.lazy.map { abs($0) }.max() ?? 0)
            let k = s.samples.count / 2; guard k >= 2_400, i > 5 else { continue }
            var c = 0.0, d = 0.0, p = 0.0
            for j in 0..<2_400 { let v = Double(s.samples[2 * j]), w = 2 * .pi * hz * Double(j) / 48_000; c += v * cos(w); d += v * sin(w); p += v * v }
            if p > 0 { rests.append((max(0, p - (c * c + d * d) / 1_200) / p).squareRoot()) }
        }
        return (Double(n) / 48_000, holes, top, rests.sorted().dropLast(rests.count / 10).last ?? 1, after)
    }
}
#endif

// MARK: - One stream

private let AVERROR_EOF_VALUE: Int32 = -Int32(bitPattern: UInt32(0x45) | UInt32(0x4F) << 8 | UInt32(0x46) << 16 | UInt32(0x20) << 24)
private let AVERROR_EAGAIN_VALUE: Int32 = -EAGAIN
private let AVERROR_INVALIDDATA_VALUE: Int32 = -Int32(bitPattern: UInt32(0x49) | UInt32(0x4E) << 8 | UInt32(0x44) << 16 | UInt32(0x41) << 24)
private let AVERROR_EIO_VALUE: Int32 = -EIO
/// The phone's decoder made nothing of a picture ("UNKN"), and there's no picture where one should be, or no decoder ("EXT ").
private let AVERROR_UNKNOWN_VALUE: Int32 = -Int32(bitPattern: UInt32(0x55) | UInt32(0x4E) << 8 | UInt32(0x4B) << 16 | UInt32(0x4E) << 24)
private let AVERROR_EXTERNAL_VALUE: Int32 = -Int32(bitPattern: UInt32(0x45) | UInt32(0x58) << 8 | UInt32(0x54) << 16 | UInt32(0x20) << 24)
/// Our own mark on a packet: some that belong before it never came.
private let HOLE_BEFORE: Int32 = 1 << 24
/// Any clock that runs on, in seconds.
private func ticking() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
private let NOPTS = Int64(bitPattern: 0x8000000000000000)
private let TIME_BASE: Int64 = 1_000_000

private func ffError(_ code: Int32) -> String {
    var buf = [CChar](repeating: 0, count: 256)
    av_strerror(code, &buf, buf.count)
    return String(cString: buf)
}

/// Lets FFmpeg's blocking calls and our threads notice that the stream was stopped.
private final class AbortFlag {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

/// Packets waiting for a decoder thread. Each carries the queue's serial number, which changes on
/// every skip, so anything read before the skip is recognised and thrown away.
private final class PacketQueue {
    private let cond = NSCondition()
    private var items: [(UnsafeMutablePointer<AVPacket>, Int)] = []
    private var head = 0
    private var ended = false
    private var _bytes = 0
    private var _serial = 0

    var count: Int { cond.lock(); defer { cond.unlock() }; return items.count - head }
    var bytes: Int { cond.lock(); defer { cond.unlock() }; return _bytes }
    var serial: Int { cond.lock(); defer { cond.unlock() }; return _serial }
    var isDrained: Bool { cond.lock(); defer { cond.unlock() }; return ended && items.count == head }

    func push(_ pkt: UnsafeMutablePointer<AVPacket>) {
        guard let c = av_packet_clone(pkt) else { return }
        cond.lock(); items.append((c, _serial)); _bytes += Int(c.pointee.size); cond.signal(); cond.unlock()
    }
    func markEnded() { cond.lock(); ended = true; cond.broadcast(); cond.unlock() }

    /// Next packet; nil after a short wait if there's none (the caller checks for stop / end).
    func pop() -> (UnsafeMutablePointer<AVPacket>, Int)? {
        cond.lock(); defer { cond.unlock() }
        if items.count == head { cond.wait(until: Date().addingTimeInterval(0.03)) }
        guard items.count > head else { return nil }
        let it = items[head]
        head += 1
        if head > 256 { items.removeSubrange(0..<head); head = 0 }
        _bytes -= Int(it.0.pointee.size)
        return it
    }

    /// Throws everything away and starts a new serial.
    func clear() {
        cond.lock()
        for i in head..<items.count { var q: UnsafeMutablePointer<AVPacket>? = items[i].0; av_packet_free(&q) }
        items.removeAll()
        head = 0
        _bytes = 0
        ended = false
        _serial += 1
        cond.broadcast()
        cond.unlock()
    }
}

/// What was given to the phone's decoder since it could last begin (picture thread only).
private struct Again {
    private var all: [UnsafeMutablePointer<AVPacket>] = [], head = 0, bytes = 0, tooMuch = false
    var count: Int { all.count - head }
    /// It begins with a key picture, and nothing is missing.
    var isWhole: Bool { count > 0 && !tooMuch }
    mutating func add(_ p: UnsafeMutablePointer<AVPacket>) {
        guard !tooMuch, let c = av_packet_clone(p) else { return }
        all.append(c); bytes += Int(c.pointee.size)
        if bytes > 32 << 20 || all.count > 600 { clear(); tooMuch = true }
    }
    mutating func pop() -> UnsafeMutablePointer<AVPacket>? {
        guard head < all.count else { return nil }
        head += 1; let p = all[head - 1]; bytes -= Int(p.pointee.size)
        if head == all.count { all = []; head = 0 }
        return p
    }
    /// These come first, and then what's still here.
    mutating func put(before: inout Again) { all = before.all + all[head...]; bytes += before.bytes; head = 0; before = Again() }
    mutating func clear() { for i in head..<all.count { var p: UnsafeMutablePointer<AVPacket>? = all[i]; av_packet_free(&p) }; self = Again() }
}

/// What channels and films were played with, so that they're right at once when they come on again.
private enum Loudness {
    private static let lock = NSLock()
    private static var known: [String: Float] = [:], order: [String] = []
    static func of(_ key: String) -> Float? { lock.lock(); defer { lock.unlock() }; return known[key] }
    static func keep(_ key: String, _ factor: Float) {
        lock.lock(); defer { lock.unlock() }
        if known.updateValue(factor, forKey: key) == nil { order.append(key) }
        if order.count > 400 { known[order.removeFirst()] = nil }
    }
}

/// How often channels had to stop in the last ten minutes: where that happens, the next one begins with more in store.
private enum Experience {
    private static let lock = NSLock()
    private static var stops: [(clock: Double, large: Bool)] = []
    static func stopped(large: Bool) { lock.lock(); stops.append((ticking(), large)); if stops.count > 60 { stops.removeFirst(30) }; lock.unlock() }
    /// How much is to have come in before a stream begins. Very large pictures come in larger parts, and with longer pauses.
    static func head(live: Bool, large: Bool) -> Double {
        lock.lock(); let now = ticking(), n = stops.lazy.filter { now - $0.clock < 600 && $0.large == large }.count; lock.unlock()
        let usual = large ? (live ? 2.5 : 1.5) : ClockRule.head(live: live)
        return usual * (1 + 0.35 * Double(min(n, 3)))
    }
}

/// How long it takes from the phone to the ear: headphones without a wire take a moment.
private enum SoundDelay { static var now: Double { let s = AVAudioSession.sharedInstance().outputLatency; return s.isFinite ? max(0, s) : 0 } }

/// How much of a stream may be kept in memory before it's played: more on a phone that has the room, for channels in 4K.
private let mostInStore: Int = min(120 << 20, max(40 << 20, os_proc_available_memory() / 12))

private final class Session {
    let url: String
    let userAgent: String
    let referrer: String
    let live: Bool
    /// What it's remembered by.
    let called: String
    private let title: String
    /// What happens to it is written down.
    private var book = Logbook()
    private let bookLock = NSLock(), began = ticking(), since = Date()
    var page: Playbook.Page { bookLock.lock(); defer { bookLock.unlock() }; return .init(title: title, at: since, log: book.text, waits: waits, lasted: ticking() - began) }
    /// How often it had to stop since it was opened.
    private var waits: Int { locked { _waits } }
    private var _waits = 0
    var isOver: Bool { doneCond.lock(); defer { doneCond.unlock() }; return done }
    private weak var layer: AVSampleBufferDisplayLayer?
    private weak var audio: AVSampleBufferAudioRenderer?
    private weak var synchronizer: AVSampleBufferRenderSynchronizer?
    /// The stream that played before this one: it must have closed its connection before we open ours.
    private var previous: Session?

    private let abort = AbortFlag()
    private let lock = NSLock()
    private let doneCond = NSCondition()
    private var done = false

    // Shared with the main thread (under `lock`).
    private var _state: RiggyEngine.State = .opening
    private var _buffering = true
    private var _sawVideo = false
    private var _videoSize = CGSize.zero
    private var _durationMs = 0
    private var _audioTracks: [RiggyEngine.Track] = []
    private var _clockStarted = false
    private var _paused = false
    private var _rate: Float = 1
    private var _seekToMs: Int?
    /// The place in the film is being looked for. Until it's found nothing begins, least of all where the film does.
    private var _seeking = false
    private var _wantedAudio: Int32?
    /// Where playback stopped because nothing more had arrived; it carries on from there.
    private var _resumeAt: Double?
    /// Where the viewer skipped to, until the picture is there.
    private var _seekTarget: Double?
    private var _seekFailed = false
    private var _pictures = 0
    private var _subtitleTracks: [RiggyEngine.Track] = []
    private var _cues: [Int: [Cue]] = [:]
    private struct Cue { let start: Double; let end: Double; let text: String }
    private var _firstVideo: Double?
    private var _firstAudio: Double?
    private var _lastVideo: Double = 0
    private var _lastAudio: Double = 0
    /// How often the sound had to begin anew in this stream, and how much of it was handed to the phone; the tests look at it.
    private var _soundBreaks = 0, _soundPlayed = 0
    var soundLine: (breaks: Int, seconds: Double) { locked { (_soundBreaks, Double(_soundPlayed) / Double(outRate)) } }
    private var _evens = false
    var evens: Bool { get { locked { _evens } } set { locked { _evens = newValue } } }
    /// It's the pictures that are moved: the sound would break.
    private var _later = 0.0
    var later: Double { get { locked { _later } } set { locked { _later = newValue } } }
    private var _close = false
    var close: Bool { get { locked { _close } } set { locked { _close = newValue } } }
    /// It's too early for this picture.
    private func early(_ t: Double) -> Bool {
        guard locked({ _close && _clockStarted }), let now = synchronizer?.currentTime().seconds else { return false }
        return t > now + 0.4
    }
    private var _facts = RiggyEngine.Facts()
    private var _flow = Flow()
    /// How many pictures didn't even go to the decoder.
    private var _leftOut = 0
    /// There's no room for more: it waits until some of it is played.
    private var _brim = false
    /// The phone's decoder has pictures that haven't come out yet.
    private var _underWay = false
    /// HLS: the qualities there are, and the one that was taken. `most`: only so many bits a second came in before.
    private var _list: HlsList?, _quality: HlsList.Quality?
    var most: Int?, careful = false
    /// It comes in too slowly, and one that needs less is there: so many bits a second there are for it.
    var wantsLighter: Int? {
        locked {
            let now = ticking()
            guard let l = _list, let q = _quality, _rule.stopped(since: now) >= 1, _flow.slow(clock: now), let v = _flow.speeds(clock: now) else { return nil }
            let room = min(Int(v.comes * 0.85), q.bits - 1)
            return l.isLighter(than: q, most: room) ? room : nil
        }
    }
    var tooSlow: (needs: Double, comes: Double)? {
        locked { let now = ticking(); return _rule.stopped(since: now) >= 2 && _flow.slow(clock: now) ? _flow.speeds(clock: now) : nil }
    }
    /// For counting how many pictures there are in a second.
    private var _countedFrom = -100.0, _counted = 0
    func facts(at now: Double?) -> RiggyEngine.Facts {
        locked {
            var f = _facts; let clock = ticking()
            if let now { f.inStore = max(0, max(_readTo, _lastVideo, _lastAudio) - now) }
            f.skipped += _leftOut
            if !live, let io = _io { f.whole = max(0, riggy_io_size(io)) }
            if let s = _flow.speeds(clock: clock) { f.needs = s.needs; f.comes = s.comes; f.slow = _flow.slow(clock: clock) }
            f.stops = _rule.stopped(since: clock)
            return f
        }
    }
    private var _startWait = Date()
    /// When the clock starts, stops and goes on.
    private var _rule: ClockRule
    /// How far the pictures have been read, whether the phone has room for more of either, and where parts of them are missing.
    private var _readTo = 0.0, _readSound = 0.0, _fullVideo = false, _fullAudio = false, _usualStep = 0.04
    private var _gapsVideo: [(from: Double, to: Double)] = [], _gapsAudio: [(from: Double, to: Double)] = []
    /// Very small copies of the picture, now and then, while something wants its light.
    private var _spots: [(t: Double, rgb: [UInt8])] = []
    private var _wantsSpots = false
    private var lastSpots = -9.0        // the picture thread only

    var wantsSpots: Bool { get { locked { _wantsSpots } } set { locked { _wantsSpots = newValue; if !newValue { _spots = [] } } } }
    func spots(at t: Double) -> [UInt8]? { locked { (_spots.last { $0.t <= t + 0.05 } ?? _spots.first)?.rgb } }

    var state: RiggyEngine.State { locked { _state } }
    /// A skip counts as waiting from the moment it's asked for, not from when the reader gets round to it.
    var buffering: Bool { locked { _buffering || (!live && _seekToMs != nil) } }
    var sawVideo: Bool { locked { _sawVideo } }
    var videoSize: CGSize { locked { _videoSize } }
    var durationMs: Int { locked { _durationMs } }
    var audioTracks: [RiggyEngine.Track] { locked { _audioTracks } }
    var clockStarted: Bool { locked { _clockStarted } }
    var subtitleTracks: [RiggyEngine.Track] { locked { _subtitleTracks } }
    var waitingForProvider: Bool { locked { _io.map { riggy_io_waiting($0) != 0 } ?? false } }
    /// The time to show while the clock isn't running (skipping, or waiting for data).
    var heldTimeMs: Int? {
        locked {
            if let t = _seekTarget { return Int(t * 1000) }
            if !_clockStarted, let t = _resumeAt { return max(0, Int(t * 1000)) }
            return nil
        }
    }
    func takeSeekFailure() -> Bool { locked { defer { _seekFailed = false }; return _seekFailed } }
    func subtitle(stream: Int, at t: Double) -> String {
        locked { (_cues[stream] ?? []).filter { t >= $0.start && t < $0.end }.map(\.text).joined(separator: "\n") }
    }
    var rate: Float {
        get { locked { _rate } }
        set { locked { _rate = newValue } }
    }

    init(url: String, userAgent: String, referrer: String, live: Bool, called: String, title: String, previous: Session?,
         layer: AVSampleBufferDisplayLayer, audio: AVSampleBufferAudioRenderer, synchronizer: AVSampleBufferRenderSynchronizer) {
        self.url = url
        self.userAgent = userAgent
        self.referrer = referrer
        self.live = live
        self.called = called
        self.title = title
        _rule = ClockRule(live: live)
        self.previous = previous
        self.layer = layer
        self.audio = audio
        self.synchronizer = synchronizer
        #if DEBUG
        Living.born(self)
        #endif
    }

    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    /// `kind`: there may be hundreds of these.
    private func note(_ s: @autoclosure () -> String, kind: String? = nil) {
        let text = s()
        #if DEBUG
        if let d = RiggyEngine.diary { d(text) }
        #endif
        bookLock.lock(); book.add(text, at: ticking() - began, kind: kind); bookLock.unlock()
    }
    /// Now and then: how fast it comes in, how much is in store, and what went wrong meanwhile. A minute is enough where all is well.
    private var told = ticking(), nextTold = ticking() + 10, before = RiggyEngine.Facts()
    private func tells() {
        let now = ticking(), f = facts(at: place()), took = now - told
        let hurt = Details.damaged(sound: f.damagedSound - before.damagedSound, pictures: f.damagedPictures - before.damagedPictures), out = f.skipped - before.skipped, anew = f.renewed - before.renewed
        if took < 60, hurt.isEmpty, out < 5, anew == 0, f.inStore > 1.5 || !clockStarted { return }
        var s = "in \(Int(took.rounded())) s: \(Details.megabits(bytes: f.bytes - before.bytes, seconds: took)), \(String(format: "%.1f", f.inStore)) s in store"
        if f.slow { s += ", \(Details.tooSlow(comes: f.comes, needs: f.needs))" }
        if !hurt.isEmpty { s += ", damaged: \(hurt)" }
        if out > 0 { s += ", \(out) left out" }
        if anew > 0 { s += ", \(anew) new decoders" }
        if f.each > 0.0005 { s += String(format: ", %.1f ms each", f.each * 1000) }
        note(s); told = now; before = f
    }

    func start() {
        let t = Thread { [self] in self.run() }
        t.name = "RiggyEngine.reader"
        t.qualityOfService = .userInitiated
        t.start()
    }

    func cancel() {
        abort.set()
    }

    /// Waits (up to `timeout`) until this stream has closed its connection and freed everything.
    func waitUntilDone(timeout: TimeInterval) {
        doneCond.lock()
        let until = Date().addingTimeInterval(timeout)
        while !done && Date() < until { doneCond.wait(until: until) }
        doneCond.unlock()
    }

    func setPaused(_ p: Bool) {
        let started = locked { _paused = p; return _clockStarted }
        guard started, let sync = synchronizer else { return }
        sync.rate = p ? 0 : rate
    }

    /// The app is on the screen again. `emptied`: and what was handed over ahead of its time is lost.
    private var _back: Bool?
    func cameBack(emptied: Bool) { locked { _back = emptied || _back == true } }
    /// The app isn't on the screen; and nobody sees its picture, not in the small window either.
    private var _away = false, _dark = false
    func goes(away: Bool, dark: Bool) { locked { _away = away; _dark = dark } }

    func seek(toMs ms: Int) { locked { _seekToMs = ms; _seekTarget = Double(ms) / 1000 } }
    func selectAudio(stream: Int) { locked { _wantedAudio = Int32(stream) } }

    /// How many pictures the phone was given and didn't show, ever since the app was opened (main thread only).
    private var saidByPhone: (given: Int, dropped: Int)?
    func phoneSays(given: Int, dropped: Int) {
        if let last = saidByPhone, dropped - last.dropped > max(5, (given - last.given) / 50) { note("the phone didn't show \(dropped - last.dropped) of \(given - last.given) pictures") }
        saidByPhone = (given, dropped)
    }

    private func setState(_ s: RiggyEngine.State) {
        locked { _state = s }
        if case .failed(let m) = s { note("fails: \(m)") } else if s == .ended { note("it's over") }
    }

    // MARK: reader thread

    private var fmt: UnsafeMutablePointer<AVFormatContext>?
    /// The stream reader (riggy_io.c). Written only under `lock`, because the main thread asks it for its state.
    private var _io: OpaquePointer?
    private var textDecoders: [Int32: UnsafeMutablePointer<AVCodecContext>] = [:]
    /// Live: correction added to the stream's times when they jump, and the last time seen per track.
    private var times = Timeline()
    private var reopened: Int32 = 0
    /// Held while pictures or sound are handed to the renderers, so a skip can't interleave with it.
    private let renderLock = NSRecursiveLock()
    private var vIndex: Int32 = -1
    private var aIndex: Int32 = -1
    private var base: Double?
    private let vq = PacketQueue()
    private let aq = PacketQueue()
    private var vRunning = false
    private var aRunning = false
    private let threadsCond = NSCondition()

    private func run() {
        defer {
            // The connection goes first, so the next stream never waits for this one's decoders to stop.
            if let io = _io { riggy_io_hang_up(io) }
            if abort.isSet { note("closed") }
            stopDecoderThreads()
            vq.clear(); aq.clear(); bring(nil)
            closeInput()
            // One that didn't work out is always worth telling.
            if case .failed = state { RiggyEngine.keep(page, lasted: .infinity) } else { RiggyEngine.keep(page, lasted: ticking() - began) }
            doneCond.lock(); done = true; doneCond.broadcast(); doneCond.unlock()
        }
        // One connection at a time: let the previous stream finish closing first.
        previous?.waitUntilDone(timeout: 3)
        previous = nil
        if abort.isSet { return }
        if ticking() - began > 0.5 { note("the one before it has let go") }

        // Files and channels wait for a busy account inside the stream reader; HLS is retried here.
        var opened = false
        let waits: [Double] = [0, 0.5, 1, 1.5, 2, 3, 4, 5]
        for wait in waits {
            // Sleep in small steps so a channel change isn't held up.
            var slept = 0.0
            while slept < wait && !abort.isSet { Thread.sleep(forTimeInterval: 0.05); slept += 0.05 }
            if abort.isSet { return }
            switch openInput() {
            case .ok: opened = true
            case .retry: note("refused: \(lastOpenError)"); closeInput(); continue
            case .fail: return
            }
            if opened { break }
        }
        if !opened { if !abort.isSet && state == .opening { setState(.failed(lastOpenError)) }; return }
        if abort.isSet { return }

        findStreams()
        if vIndex < 0 && aIndex < 0 { setState(.failed("No picture or sound in this stream")); return }
        setState(.playing)
        note("open: " + contents())
        locked { _startWait = Date() }
        startDecoderThreads()

        guard let pkt = av_packet_alloc() else { return }
        defer { var p: UnsafeMutablePointer<AVPacket>? = pkt; av_packet_free(&p) }
        var ended = false, came = 0
        while !abort.isSet {
            // (Where a film begins has to be known before another place in it can be looked for.)
            if live || base != nil || ended || came > 50, handleRequests() { ended = false }
            if !clockStarted { maybeStartClock(force: false) }
            if ticking() > nextTold { nextTold = ticking() + 10; tells(); Task { @MainActor [weak self] in if let self { RiggyEngine.counts(for: self) } } }
            if ended {
                if live { setState(.failed(networkError("The stream ended"))); return }
                if vq.isDrained && aq.isDrained {
                    guard clockStarted, let sync = synchronizer else { maybeStartClock(force: true); if !clockStarted, locked({ _seekToMs == nil }) { setState(.ended); return }; continue }
                    let last = locked { max(_lastVideo, _lastAudio) }
                    if sync.currentTime().seconds >= last - 0.15 { setState(.ended); return }
                }
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            // Read well ahead (up to about 40 seconds), so short network hiccups are never noticed.
            let kept = vq.bytes + aq.bytes, full = vq.count > 2000 || aq.count > 2500 || kept > mostInStore
            locked { _brim = full || (_brim && kept > mostInStore / 10 * 9); if full { _flow.rested() } }
            if full { Thread.sleep(forTimeInterval: 0.02); continue }
            let r = av_read_frame(fmt, pkt)
            if r == AVERROR_EAGAIN_VALUE { Thread.sleep(forTimeInterval: 0.01); continue }
            if r < 0 {
                if abort.isSet { return }
                if r == AVERROR_EOF_VALUE && !networkBroke {
                    vq.markEnded(); aq.markEnded(); ended = true; continue
                }
                // The connection broke and couldn't be repaired: play what's left, then report it.
                vq.markEnded(); aq.markEnded()
                while !abort.isSet, clockStarted, let sync = synchronizer, !locked({ _paused }),
                      sync.currentTime().seconds < locked({ max(_lastVideo, _lastAudio) }) - 0.1 { Thread.sleep(forTimeInterval: 0.05) }
                if !abort.isSet { setState(.failed(networkError(ffError(r)))) }
                return
            }
            let si = pkt.pointee.stream_index, size = Int(pkt.pointee.size)
            came += 1
            locked { _facts.bytes += size }
            if si == vIndex || si == aIndex {
                if !live || smooth(pkt, si) {
                    if base == nil, pkt.pointee.pts != NOPTS, let st = stream(si) {
                        base = Double(pkt.pointee.pts) * Double(st.pointee.time_base.num) / Double(st.pointee.time_base.den)
                    }
                    if si == vIndex {
                        let t = stream(si).flatMap { seconds(pkt.pointee.dts != NOPTS ? pkt.pointee.dts : pkt.pointee.pts, $0) }
                        vq.push(pkt)
                        if let t { locked { _readTo = max(_readTo, t - _later) } }
                    } else {
                        if newLine { newLine = false; pkt.pointee.flags |= HOLE_BEFORE }
                        aq.push(pkt)
                        if let st = stream(si), let t = seconds(pkt.pointee.pts != NOPTS ? pkt.pointee.pts : pkt.pointee.dts, st) { locked { _readSound = max(_readSound, t); _rule.soundCame(at: t, read: _readTo) } }
                    }
                }
            } else if let d = textDecoders[si] {
                readSubtitle(pkt, d)
            } else if live, stream(si)?.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO, smooth(pkt, si) {
                keep(pkt, si)
            }
            locked { _flow.came(size, at: vIndex >= 0 ? _readTo : _readSound, clock: ticking()) }
            av_packet_unref(pkt)
        }
    }

    /// The other sound tracks of a channel, from about now on: changing to one of them is heard at once, not only when what
    /// comes in from then on is played (reading thread only).
    private var others: [Int32: [UnsafeMutablePointer<AVPacket>]] = [:]
    private func keep(_ pkt: UnsafeMutablePointer<AVPacket>, _ si: Int32) {
        guard let st = stream(si), let c = av_packet_clone(pkt) else { return }
        var all = others[si] ?? []
        all.append(c)
        // Now and then what's over is let go of; and all of it when it's getting too much.
        if all.count % 64 == 0 {
            let now = place() ?? -.infinity, over = all.prefix { p in seconds(p.pointee.pts != NOPTS ? p.pointee.pts : p.pointee.dts, st).map { $0 < now - 1 } ?? true }.count
            let gone = all.count > 6_000 ? all.count : over
            for p in all.prefix(gone) { var q: UnsafeMutablePointer<AVPacket>? = p; av_packet_free(&q) }
            all.removeFirst(gone)
        }
        others[si] = all
    }
    /// Hands over what has come in of a track and isn't over yet, or lets go of everything.
    private func bring(_ si: Int32?) {
        let now = place() ?? -.infinity
        for (i, all) in others where si == nil || i == si {
            let st = stream(i)
            for p in all {
                if i == si, let st, seconds(p.pointee.pts != NOPTS ? p.pointee.pts : p.pointee.dts, st).map({ $0 > now }) ?? true { aq.push(p) }
                var q: UnsafeMutablePointer<AVPacket>? = p; av_packet_free(&q)
            }
            others[i] = nil
        }
    }

    /// What was being received when the connection broke came only in part; and some of the sound may be missing after that.
    private var torn: Set<Int32> = [], newLine = false

    private var networkBroke: Bool { _io.map { riggy_io_last_error($0) != 0 } ?? false }
    private func networkError(_ fallback: String) -> String {
        guard let io = _io else { return fallback }
        let e = riggy_io_last_error(io)
        return e == 0 ? fallback : describe(e)
    }
    private func describe(_ e: Int32) -> String {
        let code = Int(riggy_io_http_status(e))
        return code == 0 ? ffError(e) : "Server returned \(code) \(HTTPURLResponse.localizedString(forStatusCode: code))"
    }

    /// Live channels: keeps the stream's times running smoothly when the provider restarts or loops it,
    /// and leaves out what was already played after the stream was reopened. False = skip this packet.
    private func smooth(_ pkt: UnsafeMutablePointer<AVPacket>, _ si: Int32) -> Bool {
        guard let st = stream(si) else { return true }
        let raw = pkt.pointee.dts != NOPTS ? pkt.pointee.dts : pkt.pointee.pts
        guard raw != NOPTS else { return true }
        let tb = Double(st.pointee.time_base.num) / Double(st.pointee.time_base.den)
        if let io = _io { let n = riggy_io_reopened(io); if n != reopened { reopened = n; times.reconnected(); torn = [vIndex, aIndex]; newLine = true; note("the connection was lost and made anew, \(n)") } }
        // The connection broke in the middle of this one. The new connection brings it again, and whole.
        if torn.remove(si) != nil { note(String(format: "%@ at %.2f was torn", si == vIndex ? "picture" : "sound", Double(raw) * tb - (base ?? 0)), kind: "torn"); return false }
        let there = Double(raw) * tb
        guard let t = times.place(there, of: si, lasts: pkt.pointee.duration > 0 ? Double(pkt.pointee.duration) * tb : 0.04) else { note(String(format: "%@ at %.2f was here", si == vIndex ? "picture" : "sound", there - (base ?? 0)), kind: "here before"); return false }
        let ticks = Int64(((t - there) / tb).rounded())
        if ticks != 0 {
            if pkt.pointee.pts != NOPTS { pkt.pointee.pts += ticks }
            if pkt.pointee.dts != NOPTS { pkt.pointee.dts += ticks }
        }
        return true
    }

    private func readSubtitle(_ pkt: UnsafeMutablePointer<AVPacket>, _ d: UnsafeMutablePointer<AVCodecContext>) {
        let si = pkt.pointee.stream_index
        guard let st = stream(si), let t = seconds(pkt.pointee.pts, st), let raw = riggy_text_decode(d, pkt) else { return }
        let text = String(cString: raw)
        av_free(raw)
        let tb = Double(st.pointee.time_base.num) / Double(st.pointee.time_base.den)
        let length = pkt.pointee.duration > 0 ? Double(pkt.pointee.duration) * tb : 4
        locked {
            var list = _cues[Int(si)] ?? []
            // Skipping back reads the same lines again.
            if list.contains(where: { $0.start == t && $0.text == text }) { return }
            list.append(Cue(start: t, end: t + length, text: text))
            if list.count > 3000 { list.removeFirst(500) }
            _cues[Int(si)] = list
        }
    }

    private enum OpenResult { case ok, retry, fail }
    private var lastOpenError = "The stream couldn't be opened"
    private var foundPlaylist = false, noPlaylist = false
    /// How FFmpeg asks for the pieces of HLS (riggy_io.c).
    private var pieces: OpaquePointer?

    /// What to open for an HLS address: the list itself, or, where there are several qualities, one with only the best of them that's
    /// likely to come in fast enough.
    private func readList(_ fmtCtx: UnsafeMutablePointer<AVFormatContext>, _ opaque: UnsafeMutableRawPointer) -> (target: String?, error: Int32) {
        var from: UnsafeMutablePointer<CChar>?, cookies: UnsafeMutablePointer<CChar>?, e: Int32 = 0
        let text: UnsafeMutablePointer<CChar>? = url.withCString { u in userAgent.withCString { ua in referrer.withCString { ref in
            var o = RiggyIOOptions(url: u, user_agent: ua, referrer: ref, live: live ? 1 : 0, busy_seconds: 0, cache_mb: 0)
            return riggy_list(&o, { p in
                guard let p else { return 0 }
                return Unmanaged<AbortFlag>.fromOpaque(p).takeUnretainedValue().isSet ? 1 : 0
            }, opaque, &from, &cookies, &e)
        } } }
        defer { av_free(text); av_free(from); av_free(cookies) }
        guard let text else { return (nil, e) }
        riggy_pieces_free(&pieces)
        pieces = userAgent.withCString { ua in referrer.withCString { ref in riggy_pieces_attach(fmtCtx, ua, ref, cookies) } }
        // Where it came from in the end: whoever asks at the first address again is somebody else to some providers.
        let came = from.map { String(cString: $0) } ?? "", at = came.contains("://") ? came : url
        guard strstr(text, "#EXT-X-STREAM-INF") != nil, let list = HlsList(String(cString: text), from: at) else { return (at, 0) }
        let q = list.best(most: most, careful: careful)
        locked { _list = list; _quality = q }
        note("HLS in \(list.qualities.count) qualities: \(q.width) × \(q.height), \(Details.megabits(bytes: q.bits / 8, seconds: 1))")
        return ("data:application/vnd.apple.mpegurl;base64," + Data(list.only(q, live: live, speaks: speaks).utf8).base64EncodedString(), 0)
    }

    private func openInput() -> OpenResult {
        guard let fmtCtx = avformat_alloc_context() else { setState(.failed("Out of memory")); return .fail }
        let opaque = Unmanaged.passUnretained(abort).toOpaque()
        fmtCtx.pointee.interrupt_callback = AVIOInterruptCB(callback: { p in
            guard let p else { return 0 }
            return Unmanaged<AbortFlag>.fromOpaque(p).takeUnretainedValue().isSet ? 1 : 0
        }, opaque: opaque)
        fmtCtx.pointee.probesize = live ? 1_000_000 : 5_000_000
        fmtCtx.pointee.max_analyze_duration = live ? 1_500_000 : 5_000_000

        var opts: OpaquePointer?
        defer { av_dict_free(&opts) }
        let address = URL(string: url)
        var target = url
        var isHls = foundPlaylist || (!noPlaylist && address?.path.lowercased().hasSuffix(".m3u8") == true)
        if let address, address.isFileURL {
            // A download: read straight from the phone.
            target = address.path
            isHls = false
        } else if !isHls {
            let io: OpaquePointer? = url.withCString { u in userAgent.withCString { ua in referrer.withCString { ref in
                var o = RiggyIOOptions(url: u, user_agent: ua, referrer: ref, live: live ? 1 : 0, busy_seconds: 25, cache_mb: 40)
                return riggy_io_create(&o, { p in
                    guard let p else { return 0 }
                    return Unmanaged<AbortFlag>.fromOpaque(p).takeUnretainedValue().isSet ? 1 : 0
                }, opaque)
            } } }
            guard let io else { avformat_free_context(fmtCtx); setState(.failed("Out of memory")); return .fail }
            locked { _io = io }
            let e = riggy_io_open(io)
            if e < 0 {
                avformat_free_context(fmtCtx)
                if !abort.isSet { lastOpenError = describe(e); setState(.failed(lastOpenError)) }
                return .fail
            }
            if riggy_io_is_playlist(io) != 0 {
                // The address answers with an HLS playlist, whatever its name says.
                isHls = true
                foundPlaylist = true
                closeInput()
            } else {
                fmtCtx.pointee.pb = riggy_io_context(io)
                fmtCtx.pointee.flags |= AVFMT_FLAG_CUSTOM_IO
            }
        }
        if isHls {
            let (found, e) = readList(fmtCtx, opaque)
            guard let found else {
                avformat_free_context(fmtCtx)
                if abort.isSet { return .fail }
                // It's called a list, and it's the channel or the film itself.
                if e == AVERROR_INVALIDDATA_VALUE && !foundPlaylist { noPlaylist = true; return openInput() }
                lastOpenError = describe(e)
                if [401, 403, 429].contains(riggy_io_http_status(e)) { return .retry }
                setState(.failed(lastOpenError))
                return .fail
            }
            target = found
            // HLS is many small files. One connection at a time, each closed before the next.
            av_dict_set(&opts, "http_multiple", "0", 0)
            av_dict_set(&opts, "http_persistent", "0", 0)
            av_dict_set(&opts, "seg_max_retry", "4", 0)
            // Whatever its pieces are called, but none of them is a file on this phone.
            av_dict_set(&opts, "extension_picky", "0", 0)
            av_dict_set(&opts, "allowed_extensions", "ALL", 0)
            av_dict_set(&opts, "allowed_segment_extensions", "ALL", 0)
            av_dict_set(&opts, "protocol_whitelist", "http,https,httpproxy,tcp,tls,crypto,data", 0)
        }

        var ctx: UnsafeMutablePointer<AVFormatContext>? = fmtCtx
        let r = avformat_open_input(&ctx, target, isHls ? av_find_input_format("hls") : nil, &opts)
        fmt = ctx
        if r < 0 {
            if abort.isSet { return .fail }
            lastOpenError = networkBroke ? networkError("") : describe(r)
            if isHls && [401, 403, 429].contains(riggy_io_http_status(r)) { return .retry }
            setState(.failed(lastOpenError))
            return .fail
        }
        _ = avformat_find_stream_info(ctx, nil)
        if abort.isSet { return .fail }
        if let ctx, !live {
            if ctx.pointee.duration > 0 { locked { _durationMs = Int(ctx.pointee.duration / 1000) } }
            if ctx.pointee.start_time != NOPTS { base = Double(ctx.pointee.start_time) / Double(TIME_BASE) }
        }
        return .ok
    }

    private func closeInput() {
        if fmt != nil { avformat_close_input(&fmt) }
        for d in textDecoders.values { var c: UnsafeMutablePointer<AVCodecContext>? = d; avcodec_free_context(&c) }
        textDecoders = [:]
        var io: OpaquePointer? = locked { defer { _io = nil }; return _io }
        riggy_io_free(&io)
        riggy_pieces_free(&pieces)
    }

    func stream(_ i: Int32) -> UnsafeMutablePointer<AVStream>? {
        guard let fmt, i >= 0, i < Int32(fmt.pointee.nb_streams) else { return nil }
        return fmt.pointee.streams[Int(i)]
    }

    private func findStreams() {
        guard let fmt else { return }
        vIndex = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, nil, 0)
        aIndex = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, vIndex, nil, 0)
        if vIndex < 0 { vIndex = -1 }
        if aIndex < 0 { aIndex = -1 }
        // The first moment of a channel in 4K has a lot of picture, and maybe nothing of its sound yet. That it has one is known.
        if aIndex < 0, let i = (0..<Int32(fmt.pointee.nb_streams)).first(where: { i in stream(i).map { $0.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO && $0.pointee.codecpar.pointee.codec_id != AV_CODEC_ID_NONE } ?? false }) { aIndex = i }
        if let i = spoken(speaks) { aIndex = i }
        // Radio stations often carry a still cover picture: that isn't video.
        if let st = stream(vIndex), st.pointee.disposition & AV_DISPOSITION_ATTACHED_PIC != 0 { vIndex = -1 }
        if let st = stream(vIndex) {
            let w = Int(st.pointee.codecpar.pointee.width), h = Int(st.pointee.codecpar.pointee.height)
            if w > 0 && h > 0 { locked { _videoSize = CGSize(width: w, height: h) } }
        }
        let packed = fmt.pointee.iformat.map { String(cString: $0.pointee.name) } ?? ""
        let codec = stream(vIndex).map { String(cString: avcodec_get_name($0.pointee.codecpar.pointee.codec_id)) } ?? ""
        var pace = 0.0
        if let r = stream(vIndex)?.pointee.avg_frame_rate, r.den > 0, r.num > 0 { pace = Double(r.num) / Double(r.den) }
        let size = stream(vIndex).map { Int($0.pointee.codecpar.pointee.width) * Int($0.pointee.codecpar.pointee.height) } ?? 0
        locked { _facts.format = packed; _facts.picture = codec; _facts.perSecond = pace < 121 ? pace : 0; knowsSize(size); _rule.edge = 0.1 + min(0.4, SoundDelay.now) }
        refreshAudioTracks()
        findSubtitles()
    }

    /// "MPEG-TS, 3840 × 2160, 50 pictures a second, HEVC; Dolby Digital Plus 5.1, 48 kHz; 2 sounds"
    private func contents() -> String {
        guard let fmt else { return "" }
        var out = [Details.sentAs(locked { _facts.format })]
        if let p = stream(vIndex)?.pointee.codecpar { out.append(Details.picture(width: Int(p.pointee.width), height: Int(p.pointee.height), interlaced: false, perSecond: locked { _facts.perSecond }, codec: locked { _facts.picture }) + (p.pointee.bits_per_raw_sample > 8 ? ", \(p.pointee.bits_per_raw_sample) bits" : "")) } else { out.append("no picture") }
        if let p = stream(aIndex)?.pointee.codecpar { out.append(Details.sound(codec: String(cString: avcodec_get_name(p.pointee.codec_id)), channels: Int(p.pointee.ch_layout.nb_channels), hz: Int(p.pointee.sample_rate))) } else { out.append("no sound") }
        let sounds = (0..<Int32(fmt.pointee.nb_streams)).filter { stream($0)?.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO }.count
        if sounds > 1 { out.append("\(sounds) sounds") }
        return out.joined(separator: "; ")
    }

    /// Pictures of 4K: they come in larger parts, and only the phone's own decoder makes them in time. Under `lock`.
    private var _large = false
    private func knowsSize(_ pixels: Int) {
        let large = pixels > 1920 * 1200
        if large != _large || !_clockStarted { _large = large; _rule.head = Experience.head(live: live, large: large) }
    }

    var speaks = ""
    /// The sound that's in that language, unless the usual one is. Rather not one that tells the blind what's to be seen, or a commentary.
    private func spoken(_ language: String) -> Int32? {
        guard !language.isEmpty, let fmt, let now = stream(aIndex), Languages.short(meta(now, "language")) != language else { return nil }
        let aside = AV_DISPOSITION_COMMENT | AV_DISPOSITION_VISUAL_IMPAIRED | AV_DISPOSITION_HEARING_IMPAIRED | AV_DISPOSITION_DESCRIPTIONS
        var second: Int32?
        for i in 0..<Int32(fmt.pointee.nb_streams) {
            guard let st = stream(i), st.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO, Languages.short(meta(st, "language")) == language else { continue }
            if st.pointee.disposition & aside == 0 { return i }
            second = second ?? i
        }
        return second
    }

    private func meta(_ st: UnsafeMutablePointer<AVStream>, _ k: String) -> String {
        guard let e = av_dict_get(st.pointee.metadata, k, nil, 0), let v = e.pointee.value else { return "" }
        return String(cString: v)
    }

    private func trackName(_ st: UnsafeMutablePointer<AVStream>, _ fallback: String) -> String {
        let code = meta(st, "language"), title = meta(st, "title")
        let short = Languages.short(code), lang = short.isEmpty ? "" : Languages.name(short)
        let name = [lang, title].filter { !$0.isEmpty }.joined(separator: " · ")
        return name.isEmpty ? fallback : name
    }

    /// Text subtitles are read all the time (they're tiny), so turning them on shows them at once.
    private func findSubtitles() {
        guard let fmt, !live else { return }
        var list: [RiggyEngine.Track] = []
        for i in 0..<Int32(fmt.pointee.nb_streams) {
            guard let st = stream(i), st.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_SUBTITLE, let d = riggy_text_open(st) else { continue }
            textDecoders[i] = d
            list.append(.init(id: Int(i), name: trackName(st, "Subtitles \(list.count + 1)"), selected: false, language: Languages.short(meta(st, "language")), title: meta(st, "title")))
        }
        locked { _subtitleTracks = list }
    }

    private func refreshAudioTracks() {
        guard let fmt else { return }
        var list: [RiggyEngine.Track] = []
        var n = 0
        for i in 0..<Int32(fmt.pointee.nb_streams) {
            guard let st = stream(i), st.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO else { continue }
            n += 1
            list.append(.init(id: Int(i), name: trackName(st, "Track \(n)"), selected: i == aIndex, language: Languages.short(meta(st, "language")), title: meta(st, "title")))
        }
        locked { _audioTracks = list }
    }

    /// True when it moved to another place in the file.
    private func handleRequests() -> Bool {
        let (seek, wantAudio) = locked { () -> (Int?, Int32?) in
            let s = _seekToMs, a = _wantedAudio
            _seekToMs = nil; _wantedAudio = nil; _seeking = s != nil && !live
            return (s, a)
        }
        defer { locked { _seeking = false } }
        var moved = false
        if let a = wantAudio, a != aIndex, stream(a) != nil {
            aIndex = a
            refreshAudioTracks()
            if live {
                // All at once: with nothing there for a moment it would seem to have run dry.
                renderLock.lock()
                aq.clear()
                audio?.flush(); handed = []
                bring(a)
                renderLock.unlock()
            } else if seek == nil, let sync = synchronizer {
                moved = performSeek(toSeconds: max(0, sync.currentTime().seconds))
            }
        }
        if let ms = seek { moved = (!live && performSeek(toSeconds: Double(ms) / 1000)) || moved }
        return moved
    }

    private func performSeek(toSeconds target: Double) -> Bool {
        guard let fmt else { return false }
        // Hold the picture while finding the place.
        let wasRunning = locked { () -> Bool in _buffering = true; return _clockStarted && !_paused }
        if wasRunning { synchronizer?.rate = 0 }
        let ts = Int64((target + (base ?? 0)) * Double(TIME_BASE))
        var r = avformat_seek_file(fmt, -1, Int64.min, ts, ts, 0)
        if r < 0 && !abort.isSet { r = av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD | AVSEEK_FLAG_ANY) }
        if abort.isSet { return false }
        if r < 0 {
            // This stream can't skip: carry on where it was.
            let rate = locked { () -> Float in _seekFailed = true; _seekTarget = nil; _buffering = !_clockStarted; return _rate }
            if wasRunning { synchronizer?.rate = rate }
            return false
        }
        renderLock.lock()
        defer { renderLock.unlock() }
        vq.clear(); aq.clear()
        locked {
            _clockStarted = false
            _resumeAt = nil
            _firstVideo = nil; _firstAudio = nil
            _lastVideo = 0; _lastAudio = 0
            _rule = _rule.anew(); _readTo = 0; _readSound = 0; _gapsVideo = []; _gapsAudio = []
            _dropBefore = target
            _startWait = Date()
        }
        synchronizer?.rate = 0
        layer?.flush()
        audio?.flush(); handed = []
        return true
    }

    // MARK: decoder threads

    private var _dropBefore: Double?

    private func startDecoderThreads() {
        if vIndex >= 0 {
            vRunning = true
            let t = Thread { [self] in self.videoLoop(); threadsCond.lock(); vRunning = false; threadsCond.broadcast(); threadsCond.unlock() }
            t.name = "RiggyEngine.video"; t.qualityOfService = .userInitiated
            t.start()
        }
        if aIndex >= 0 {
            aRunning = true
            let t = Thread { [self] in self.audioLoop(); threadsCond.lock(); aRunning = false; threadsCond.broadcast(); threadsCond.unlock() }
            t.name = "RiggyEngine.audio"; t.qualityOfService = .userInteractive
            t.start()
        }
    }

    private func stopDecoderThreads() {
        abort.set()
        threadsCond.lock()
        let until = Date().addingTimeInterval(3)
        while (vRunning || aRunning) && Date() < until { threadsCond.wait(until: Date().addingTimeInterval(0.05)) }
        threadsCond.unlock()
    }

    /// `hands`: how many threads it may use; 0 is as many as it likes.
    private func openCodec(_ st: UnsafeMutablePointer<AVStream>, hardware: Bool, hands: Int32 = 0, named: String? = nil, hw: inout UnsafeMutablePointer<AVBufferRef>?) -> UnsafeMutablePointer<AVCodecContext>? {
        guard let par = st.pointee.codecpar, let codec = named.map({ avcodec_find_decoder_by_name($0) }) ?? avcodec_find_decoder(par.pointee.codec_id),
              let ctx = avcodec_alloc_context3(codec) else { return nil }
        var c: UnsafeMutablePointer<AVCodecContext>? = ctx
        if avcodec_parameters_to_context(ctx, par) < 0 { avcodec_free_context(&c); return nil }
        ctx.pointee.pkt_timebase = st.pointee.time_base
        ctx.pointee.thread_count = hands
        // Where a picture begins with one that isn't marked as whole, FFmpeg would keep everything after it to itself.
        // It's we who see to it that it begins with a whole one. (AV_CODEC_FLAG_OUTPUT_CORRUPT)
        if par.pointee.codec_type == AVMEDIA_TYPE_VIDEO { ctx.pointee.flags |= 1 << 3 }
        if hardware {
            // The phone's hardware decoder for H.264 / HEVC (8 and 10-bit); FFmpeg's own decoder takes
            // over by itself for anything the hardware can't do (MPEG-2, for example).
            if hw == nil {
                var dev: UnsafeMutablePointer<AVBufferRef>?
                if av_hwdevice_ctx_create(&dev, AV_HWDEVICE_TYPE_VIDEOTOOLBOX, nil, nil, 0) >= 0 { hw = dev }
            }
            if let hw { ctx.pointee.hw_device_ctx = av_buffer_ref(hw) }
        }
        if avcodec_open2(ctx, codec, nil) < 0 { avcodec_free_context(&c); return nil }
        return ctx
    }

    private func seconds(_ pts: Int64, _ st: UnsafeMutablePointer<AVStream>) -> Double? {
        guard pts != NOPTS else { return nil }
        let t = Double(pts) * Double(st.pointee.time_base.num) / Double(st.pointee.time_base.den)
        return t - (base ?? t)
    }

    /// Where the clock is, or stands and waits; nil before it was started.
    private func place() -> Double? {
        let (runs, held) = locked { (_clockStarted, _resumeAt) }
        guard runs else { return held }
        guard let t = synchronizer?.currentTime(), t.isValid, !t.isIndefinite else { return nil }
        return t.seconds
    }

    private func videoLoop() {
        guard let st = stream(vIndex), let par = st.pointee.codecpar else { return }
        // These two the phone's own decoder makes, one after another. For the others FFmpeg's take as many hands as there are.
        let hevc = par.pointee.codec_id == AV_CODEC_ID_HEVC, known = hevc || par.pointee.codec_id == AV_CODEC_ID_H264
        // Channels don't always say which pictures are whole. (In a file each part has its length before it, and the first byte is 1.)
        let unmarked = par.pointee.codec_id == AV_CODEC_ID_H264 && !(par.pointee.extradata_size > 0 && par.pointee.extradata?.pointee == 1)
        /// Something went into the decoder since it was made or emptied.
        var used = false
        /// These are a lot of work for FFmpeg's, and what it makes of damaged ones in HEVC isn't any better than what the phone's does.
        /// Where that one doesn't get any it's the other way round, as long as they aren't too large for FFmpeg's.
        func isLarge(_ w: Int, _ h: Int) -> Bool { w * h > 1920 * 1200 || hevc && !PhoneDecoder.isFrail }
        var rule = PictureRule(known: known, large: isLarge(Int(par.pointee.width), Int(par.pointee.height)))
        let hands = Int32(max(2, ProcessInfo.processInfo.activeProcessorCount - 1))
        var hw: UnsafeMutablePointer<AVBufferRef>?
        /// Pictures in HEVC, as in nearly every channel in 4K, go to the phone's decoder directly.
        var direct = hevc && PhoneDecoder.isUsable, phone: PhoneDecoder?
        var (sets, lengths) = hevc ? Hevc.Sets.from(Array(UnsafeBufferPointer(start: par.pointee.extradata, count: Int(par.pointee.extradata_size)))) : (Hevc.Sets(), 0)
        /// Pictures were made with these: when others come that are of no use, it's not the channel's kind but something that went wrong on the way.
        var proven = Hevc.Sets()
        var light = Hevc.Light()
        /// Those that were made and wait for one that's shown earlier.
        var order = Order<CVPixelBuffer>()
        /// The next one lost a part on its way; and whether that can be believed.
        var hurtNext = false, rumour = Rumour()
        /// How many came to nothing one after another. Where it has to begin again the decoder was given a few more before that was known:
        /// what it makes of those isn't shown, up to the one that it begins again with.
        var row = 0, bad = false, good = 0
        /// From these on something was missing, up to the next whole key picture. Where a decoder has nothing to go by it paints a picture
        /// grey, and those aren't shown. How much of that grey there usually is, and when that was looked at.
        var doubts: [Int] = [], usual = 0.0, looked = -9.0
        /// It's better to go on with another decoder.
        var broken = false
        /// Since when all that FFmpeg's makes has been grey, and where the key pictures belong that it got damaged.
        var greySince = 0.0, badKeys: [Double] = []
        /// Where the last one belongs that was given to the decoder, or the first of all; and that everything ends with it.
        var lastAt: Double?, endsHere = false
        /// All since the last key picture. When the app was away for a moment its decoder is gone, and a new one can only go on from there:
        /// then they're given once more, and what has been on the screen already isn't shown again.
        var kept = Again(), again = Again(), seen = -Double.infinity, notBefore = 0.0, taken = false, strange = false, takenAt = -1.0, tries = 0
        /// Up to where they have been on the screen, while they're given once more.
        var upTo = -Double.infinity
        /// Spoken to directly, the phone's decoder made nothing of this channel, not once: then by FFmpeg's way to it, like the others.
        var useless = false
        /// No pictures are made: nobody sees them, or the phone's decoder isn't to be had because the app isn't on the screen, and is asked for again then.
        var wasDark = false, restUntil = 0.0
        func isDark() -> Bool { let (d, a) = locked { (_dark, _away) }; return d || a && ticking() < restUntil }
        func rests() -> Bool { guard locked({ _away }) else { return false }; restUntil = ticking() + 2; return true }
        /// A decoder can begin with it.
        func isKey(_ p: UnsafeMutablePointer<AVPacket>) -> Bool {
            guard let d = p.pointee.data else { return false }
            let n = Int(p.pointee.size)
            return hevc ? Hevc.look(d, Hevc.parts(d, n, lengthSize: lengths)).isKey : p.pointee.flags & 1 != 0 || unmarked && WholePicture.h264(d, count: n)
        }
        func ffmpegs(byPhone: Bool) -> UnsafeMutablePointer<AVCodecContext>? {
            let hard = byPhone && (!hevc || useless)
            return openCodec(st, hardware: hard, hands: hard ? 1 : hands, hw: &hw) ?? openCodec(st, hardware: false, hands: hands, hw: &hw)
        }
        var ctx = direct ? nil : known ? ffmpegs(byPhone: true) : openCodec(st, hardware: true, hw: &hw)
        var sws: UnsafeMutablePointer<SwsContext>?
        var pool: CVPixelBufferPool?
        var poolSize = (0, 0)
        var framePtr = av_frame_alloc()
        defer {
            // The next channel wants it.
            phone?.leave(wait: 0.4); kept.clear(); again.clear()
            if ctx != nil { avcodec_free_context(&ctx) }
            if hw != nil { av_buffer_unref(&hw) }
            if let s = sws { sws_freeContext(s) }
            av_frame_free(&framePtr)
        }
        guard direct || ctx != nil, let frame = framePtr else { return }
        var serial = vq.serial
        var flushedAtEnd = false
        var kind = (byPhone: false, interlaced: false), told = false, lastShown = 0.0, each = 0.0, counted = -1.0
        if live { rule.begins(at: ticking()) }
        #if DEBUG
        var stepBefore = PictureRule.Step.make
        let pretends = RiggyEngine.asPhone
        #else
        let pretends = false
        #endif

        func trouble(_ e: Int32) {
            if kind.byPhone, e == AVERROR_EXTERNAL_VALUE, rests() { return }
            rule.failed(e == AVERROR_UNKNOWN_VALUE ? .picture : e == AVERROR_EXTERNAL_VALUE ? .decoder : .data, clock: ticking())
        }
        /// A picture that was made, to the screen with it if there's still time for that.
        func show(_ t: Double, byPhone: Bool, interlaced: Bool, _ picture: () -> CVPixelBuffer?) {
            let k = (byPhone: byPhone, interlaced: interlaced), clock = ticking()
            if !told || k != kind { told = true; kind = k; locked { _facts.byPhone = k.byPhone; _facts.interlaced = k.interlaced } }
            if let d = locked({ _dropBefore }), t < d - 0.05 { return }
            // It goes on from somewhere else, and nothing has been shown yet: not the beginning first.
            if !live, locked({ (_seeking || _seekToMs != nil) && !_clockStarted }) { return }
            let moved = locked { () -> Double in _facts.meant = t; _facts.shown = t - _later; return t - _later }
            // Its time is over: now and then one all the same, so that something moves.
            if clock - lastShown < 0.2, clockStarted, let now = place(), moved < now - 0.1 { locked { _facts.skipped += 1 }; return }
            guard let pb = picture() else { return }
            lastShown = ticking()
            enqueueVideo(pb, at: moved, serial: serial)
        }
        /// Everything that has come out of FFmpeg's decoder.
        func emit() {
            var wrong = 0
            while !abort.isSet, let vctx = ctx {
                let e = avcodec_receive_frame(vctx, frame)
                if e == AVERROR_EAGAIN_VALUE || e == AVERROR_EOF_VALUE || abort.isSet { return }
                if e < 0 { trouble(e); wrong += 1; if wrong > 8 || isDark() { return }; continue }
                defer { av_frame_unref(frame) }
                let byPhone = frame.pointee.format == AV_PIX_FMT_VIDEOTOOLBOX.rawValue || pretends
                // Where the phone's isn't to be had FFmpeg's steps in without a word.
                if !byPhone, kind.byPhone, rests() { return }
                rule.large = isLarge(Int(frame.pointee.width), Int(frame.pointee.height))
                rule.came(byPhone: byPhone, clock: ticking())
                let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
                guard let t = seconds(pts, st), t > upTo else { continue }
                seen = t
                // 8: AV_FRAME_FLAG_INTERLACED
                show(t, byPhone: byPhone, interlaced: frame.pointee.flags & 8 != 0) {
                    let pb = pixelBuffer(frame, &sws, &pool, &poolSize)
                    guard hevc, let pb else { return pb }
                    // It paints them grey as well where it doesn't know enough: after a damaged one, or without a key picture at first.
                    let g = grey(pb), now = ticking()
                    // 2: AV_FRAME_FLAG_KEY
                    if frame.pointee.flags & 2 != 0, !badKeys.contains(where: { abs($0 - t) < 0.001 }) { usual = g }
                    if g <= max(0.12, 2 * usual + 0.05) { greySince = 0; return pb }
                    if greySince == 0 { greySince = now }
                    return now - greySince < 10 ? nil : pb
                }
            }
        }
        /// What the phone's decoder has done by now. Doesn't wait longer than that for it.
        func collect(_ wait: Double = 0) {
            guard let d = phone, !taken else { return }
            for m in d.take(wait: wait) where !abort.isSet && vq.serial == serial {
                if bad { if m.number < good { continue }; bad = false }
                if m.key, !m.hurt { doubts.removeAll { $0 < m.number } }
                if let pb = m.picture {
                    let unsure = doubts.contains { $0 <= m.number }, now = ticking()
                    if unsure || m.key || now - looked > 0.5 {
                        let g = grey(pb)
                        if !unsure || m.key { usual = g; looked = now } else if g > max(0.12, 2 * usual + 0.05) {
                            note(String(format: "%.0f %% of the picture at %.2f is grey%@", g * 100, m.at, m.spare ? ", and it isn't needed" : ""), kind: "grey")
                            // Those that are needed may be all right.
                            if m.spare { rule.missed() } else { bad = true; good = .max; rule.failed(.picture, clock: now) }
                            continue
                        }
                    }
                    row = 0
                    if m.key, !unsure { proven = d.sets }
                    rule.large = isLarge(d.shape.width, d.shape.height)
                    rule.came(byPhone: true, clock: now)
                    for o in order.add(pb, at: m.at, waiting: d.shape.waiting) { present(o.what, o.at) }
                } else {
                    // It says so with the first one: FFmpeg's makes them.
                    if PhoneDecoder.isStrange(m.error), m.number == 0, kept.isWhole, !proven.isComplete { taken = true; strange = true; break }
                    let gone = PhoneDecoder.isGone(m.error)
                    if gone, rests() { taken = true; break }
                    note("a picture\(m.spare ? " that isn't needed" : "") at \(String(format: "%.2f", m.at)) came to nothing: \(m.error)", kind: "nothing")
                    // Those after it are made all the same, and nearly right: the picture doesn't stand still. Unless it's the one that they
                    // all go back to, or nothing comes of them either.
                    if !gone { row += 1; doubts.append(m.number); if m.spare || (!m.key && row < 6) { rule.missed(); continue } }
                    bad = true; good = .max; broken = true
                    if PhoneDecoder.isTaken(m.error), kept.isWhole {
                        // It may not be free yet when it begins again. In the middle of it, twice at the same one, it's the picture's fault.
                        tries = abs(m.at - takenAt) < 0.0005 ? tries + 1 : 1; takenAt = m.at
                        if tries <= (m.number == 0 ? 8 : 1) { taken = true; notBefore = ticking() + 0.25; break }
                    }
                    rule.failed(gone ? .taken : .picture, clock: ticking())
                }
            }
            each = d.each
            locked { _underWay = d.underWay > 0 }
        }
        /// Everything since the last key picture is given to a new one, and what's in hand after that.
        func retake(_ inHand: UnsafeMutablePointer<AVPacket>? = nil) {
            if let inHand { kept.add(inHand) }
            note("the decoder was taken away: \(kept.count) once more")
            if direct { phone?.leave(wait: 0); phone = nil; locked { _underWay = false } }
            if strange { strange = false; direct = false; useless = true }
            if !direct { avcodec_free_context(&ctx); ctx = ffmpegs(byPhone: true) }
            order.begin(); bad = false; good = 0; taken = false
            again.put(before: &kept); flushedAtEnd = false; upTo = seen
            rule.begins(at: ticking())
        }
        func present(_ pb: CVPixelBuffer, _ t: Double) {
            guard t > seen else { return }
            seen = t; show(t, byPhone: true, interlaced: false) { pb }
        }
        /// Nothing comes any more that would be shown before these.
        func showRest() { for o in order.rest() where !abort.isSet && vq.serial == serial { present(o.what, o.at) } }
        /// It's left behind if it doesn't answer any more, with what it was given.
        func isLost() -> Bool {
            guard let d = phone, d.isStuck else { return false }
            note("the phone's decoder doesn't answer any more: \(d.story)")
            d.giveUp(); phone = nil; locked { _underWay = false }
            if rests() { taken = true; return true }
            rule.failed(.silent, clock: ticking())
            showRest()
            return true
        }
        /// All that it still has comes out, and is shown.
        func settle(_ most: Double) {
            let from = ticking()
            while let d = phone, !taken, d.underWay > 0, !abort.isSet, vq.serial == serial, ticking() - from < most { collect(0.01) }
            collect()
            showRest()
        }

        while !abort.isSet {
            let dark = isDark()
            if dark != wasDark {
                wasDark = dark
                if dark {
                    note("no pictures while the app is away")
                    phone?.leave(wait: 0); phone = nil; locked { _underWay = false }
                    if !direct, kind.byPhone || known && !told { avcodec_free_context(&ctx) }
                    order.begin(); row = 0; bad = false; good = 0; doubts = []; greySince = 0; taken = false; notBefore = 0
                } else if direct || ctx == nil {
                    taken = true
                } else {
                    // FFmpeg's own goes on from the last key picture as well.
                    avcodec_flush_buffers(ctx); again.put(before: &kept); flushedAtEnd = false; upTo = seen; rule.begins(at: ticking())
                }
            }
            // The phone's decoder doesn't outlive that the app isn't on the screen. A new one goes on where that was.
            if !dark, let emptied = locked({ () -> Bool? in defer { _back = nil }; return _back }), known, direct || kind.byPhone, kept.isWhole, vq.serial == serial {
                if emptied { ahead = []; seen = place() ?? seen }
                taken = true
            }
            if taken, !dark { retake() }
            // It may be back in a moment.
            if ticking() < notBefore, vq.serial == serial { checkUnderrun(); Thread.sleep(forTimeInterval: 0.01); continue }
            guard let (pkt, s) = vq.serial == serial ? again.pop().map({ ($0, serial) }) ?? vq.pop() : vq.pop() else {
                if direct { collect(); _ = isLost() }
                checkUnderrun()
                if vq.isDrained && !flushedAtEnd {
                    flushedAtEnd = true
                    if direct { settle(1) } else if let vctx = ctx { avcodec_send_packet(vctx, nil); emit(); avcodec_flush_buffers(vctx) }
                    maybeStartClock(force: aIndex < 0 || aq.isDrained)
                }
                continue
            }
            var p: UnsafeMutablePointer<AVPacket>? = pkt
            defer { av_packet_free(&p) }
            if s != serial {
                serial = s; flushedAtEnd = false; ahead = []; rule.begins(at: ticking()); used = false; hurtNext = false; endsHere = false
                if let ctx { avcodec_flush_buffers(ctx) }
                phone?.leave(wait: 0.3); phone = nil; order.begin(); bad = false; good = 0; taken = false; lastAt = nil; greySince = 0; locked { _underWay = false }
                kept.clear(); again.clear(); seen = -.infinity; upTo = -.infinity; notBefore = 0
            }
            let clock = ticking(), size = Int(pkt.pointee.size), t = seconds(pkt.pointee.pts != NOPTS ? pkt.pointee.pts : pkt.pointee.dts, st)
            if dark {
                // It's let go by when its time comes, and not before: the screen may come on again.
                while let t, place().map({ t - later > $0 + 0.4 }) ?? true, !abort.isSet, vq.serial == serial, isDark() { tick(); Thread.sleep(forTimeInterval: 0.02) }
                if isKey(pkt) { kept.clear(); kept.add(pkt) } else if kept.isWhole { kept.add(pkt) }
                continue
            }
            if lastAt == nil { lastAt = t }
            var look: Hevc.Look?, hurt = hurtNext, refused = false
            // The word that a part is missing comes with the picture before. (2: AV_PKT_FLAG_CORRUPT)
            hurtNext = rumour.holds(pkt.pointee.flags & 2 != 0) && live
            if hevc, let d = pkt.pointee.data {
                let l = Hevc.look(d, Hevc.parts(d, size, lengthSize: lengths))
                hurt = hurt || !(l.begins || l.parts.isEmpty)
                func part(_ r: Range<Int>) -> [UInt8] { Array(UnsafeBufferPointer(start: d + r.lowerBound, count: r.count)) }
                if !hurt || !sets.isComplete { for r in l.sets where sets.take(part(r)) { light = .init() } }
                if l.isKey, !hurt, !l.notes.isEmpty { var new = Hevc.Light(); for r in l.notes { new.read(part(r)) }; if !new.isEmpty { light = new } }
                if direct, hurt || l.parts.isEmpty, let n = phone?.number, doubts.last != n { doubts.append(n) }
                if direct, l.parts.isEmpty { continue }
                look = l
                if l.isKey { rule.saw(keyAt: t, whole: !hurt) } else if hurt { rule.sawDamage() }
                // Those beside the next key picture can't be made.
                if l.isCut || endsHere { rule.begins(at: clock) }
                endsHere = l.ends
                if direct, hurt {
                    // It's given to the decoder all the same, which says so if it makes nothing of it. The ones after it are nearly right
                    // then, and without it they'd be full of grey (Tests/probe/look.swift). But a key picture that's damaged makes a black bar
                    // right across, and that stays until the next one: rather the last good picture, unless that would be there for too long
                    // or too often. Where the decoder once didn't come back from a damaged one it doesn't get any.
                    let frail = PhoneDecoder.isFrail
                    if frail, l.isSpare || l.isAside { rule.missed(); continue }
                    if l.isKey ? frail && rule.believes || rule.waitsOver(still: (t ?? 0) - (lastAt ?? 0), clock: clock) : frail {
                        if !rule.isWaiting { note("a damaged picture is left out\(l.isKey ? ", a key" : "")", kind: "left out"); rule.failed(.picture, clock: clock) }
                        refused = true
                    }
                }
            }
            // 1: AV_PKT_FLAG_KEY
            let key = !refused && (look.map(\.isKey) ?? (pkt.pointee.flags & 1 != 0 || (unmarked && pkt.pointee.data.map { WholePicture.h264($0, count: size) } == true)))
            if look == nil, key { rule.saw(keyAt: t) }
            var behind = -1.0
            if let t, let now = place() { behind = now - (t - later) }
            // Those that it still has come first.
            if let d = phone { behind += Double(d.underWay) * d.each }
            // A film begins again at a key picture before the place that was asked for: all up to there is made as fast as it goes.
            if let t, let d = locked({ _dropBefore }), t < d { behind = -1 }
            if let t, t <= seen { behind = -1 }
            var step = rule.next(key: key, at: pkt.pointee.pts != NOPTS ? t : nil, behind: behind, clock: clock)
            // No key picture for a long time, or none that's whole. The phone's decoder doesn't come back from one that has nothing to go by;
            // FFmpeg's makes something of it.
            if step == .begin, direct, !key { step = .renew(byPhone: false); rule.soft() }
            #if DEBUG
            if step != stepBefore { stepBefore = step; RiggyEngine.diary?(String(format: "%@ at %.2f, %.2f behind%@", "\(step)", t ?? 0, behind, key ? ", a key" : "")) }
            #endif
            if clock - counted > 0.5 { counted = clock; let (a, b, c) = (rule.damaged, rule.skipped, rule.renewed), one = each; locked { _facts.damagedPictures = a; _leftOut = b; _facts.renewed = c; _facts.each = one } }
            switch step {
            case .skip:
                if direct { collect(); _ = isLost() }
                continue
            case .renew(var byPhone):
                // What it still holds comes out first.
                if direct { settle(0.3); if taken { retake(pkt); continue }; phone?.leave(wait: 0.3); phone = nil } else if let vctx = ctx { avcodec_send_packet(vctx, nil); emit() }
                avcodec_free_context(&ctx)
                if hevc, !byPhone, key, !useless, !proven.isComplete { useless = true; byPhone = true }
                direct = hevc && byPhone && !useless && PhoneDecoder.isUsable
                note("a new decoder, \(byPhone ? "the phone's" : "the app's own")")
                if hevc, byPhone, !direct, !useless { rule.settles() }
                if !direct { ctx = ffmpegs(byPhone: byPhone) }
            case .begin:
                if direct {
                    settle(0.3); if taken { retake(pkt); continue }
                    if broken { phone?.leave(wait: 0.3); phone = nil }
                } else if used, let vctx = ctx { avcodec_send_packet(vctx, nil); emit(); avcodec_flush_buffers(vctx) }
            case .make, .sparing: break
            }
            if direct, let look, let data = pkt.pointee.data {
                if step == .sparing, look.isSpare { rule.spared(); continue }
                if let d = phone, d.sets != sets, !d.take(sets) { settle(0.3); if taken { retake(pkt); continue }; d.leave(wait: 0.3); phone = nil }
                if phone == nil {
                    phone = PhoneDecoder(sets); good = 0; bad = false; broken = false; doubts = hurt ? [0] : []
                    if phone == nil, proven.isComplete, proven != sets { sets = proven; phone = PhoneDecoder(sets) }
                }
                if let d = phone {
                    if step == .begin { good = d.number }
                    d.light = light
                    let at = t ?? (lastAt ?? 0) + 0.04; lastAt = at
                    if key { kept.clear() }
                    kept.add(pkt)
                    _ = d.give(data, look, at: at, hurt: hurt)
                    collect()
                    // A few at a time: more would only take up room.
                    while let d = phone, !taken, d.underWay >= (d.shape.bits > 8 ? 3 : 4), !abort.isSet, vq.serial == serial { collect(0.02); if isLost() { break } }
                    continue
                }
                // A kind that it doesn't know.
                direct = false; useless = true
                ctx = ffmpegs(byPhone: true)
            }
            guard let vctx = ctx else { return }
            used = true
            if hurt, look?.isKey == true, let t { badKeys = badKeys.suffix(7) + [t] }
            if known { if key { kept.clear() }; kept.add(pkt) }
            vctx.pointee.skip_frame = step == .sparing ? AVDISCARD_NONREF : AVDISCARD_DEFAULT
            let from = ticking()
            let e = avcodec_send_packet(vctx, pkt)
            #if DEBUG
            // One that's left out takes no time.
            if RiggyEngine.toll > 0, step != .sparing || ticking() - from > 0.0001 { Thread.sleep(forTimeInterval: RiggyEngine.toll) }
            #endif
            let took = ticking() - from
            each += (min(took, 0.5) - each) * (each == 0 ? 1 : 0.02)
            if e < 0, e != AVERROR_EAGAIN_VALUE, e != AVERROR_EOF_VALUE { trouble(e) }
            emit()
        }
    }

    /// How much of a picture is of the grey that a decoder puts where it knows nothing: right in the middle, and without any colour.
    private func grey(_ pb: CVPixelBuffer) -> Double {
        let f = CVPixelBufferGetPixelFormatType(pb), deep = f == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
        guard deep || f == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else { return 0 }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0), let c = CVPixelBufferGetBaseAddressOfPlane(pb, 1) else { return 0 }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), ys = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), cs = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
        // Ten bits lie in the upper part of two bytes: the second byte is enough.
        let step = deep ? 2 : 1, off = deep ? 1 : 0
        guard w > 64, h > 48 else { return 0 }
        func middle(_ p: UnsafeMutableRawPointer, _ at: Int) -> Bool { (127...129).contains(p.load(fromByteOffset: at + off, as: UInt8.self)) }
        var n = 0
        for r in 0..<24 {
            for k in 0..<32 {
                let px = (2 * k + 1) * w / 64, py = (2 * r + 1) * h / 48, at = py / 2 * cs + px / 2 * 2 * step
                if middle(y, py * ys + px * step), middle(c, at), middle(c, at + step) { n += 1 }
            }
        }
        return Double(n) / 768
    }

    private func pixelBuffer(_ frame: UnsafeMutablePointer<AVFrame>, _ sws: inout UnsafeMutablePointer<SwsContext>?,
                             _ pool: inout CVPixelBufferPool?, _ poolSize: inout (Int, Int)) -> CVPixelBuffer? {
        if frame.pointee.format == AV_PIX_FMT_VIDEOTOOLBOX.rawValue, let p = frame.pointee.data.3 {
            return Unmanaged<CVPixelBuffer>.fromOpaque(UnsafeRawPointer(p)).takeUnretainedValue()
        }
        // A software-decoded picture: convert it to the layout Apple's renderer takes.
        let w = Int(frame.pointee.width), h = Int(frame.pointee.height)
        guard w > 0, h > 0 else { return nil }
        if pool == nil || poolSize != (w, h) {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferWidthKey as String: w,
                kCVPixelBufferHeightKey as String: h,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p)
            pool = p
            poolSize = (w, h)
        }
        guard let pool else { return nil }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let out else { return nil }
        sws = sws_getCachedContext(sws, Int32(w), Int32(h), AVPixelFormat(rawValue: frame.pointee.format),
                                   Int32(w), Int32(h), AV_PIX_FMT_NV12, Int32(SWS_BILINEAR.rawValue), nil, nil, nil)
        guard let sws else { return nil }
        CVPixelBufferLockBaseAddress(out, [])
        defer { CVPixelBufferUnlockBaseAddress(out, []) }
        let src: [UnsafePointer<UInt8>?] = [frame.pointee.data.0, frame.pointee.data.1, frame.pointee.data.2, frame.pointee.data.3].map { $0.map { UnsafePointer($0) } }
        let srcStride: [Int32] = [frame.pointee.linesize.0, frame.pointee.linesize.1, frame.pointee.linesize.2, frame.pointee.linesize.3]
        let dst: [UnsafeMutablePointer<UInt8>?] = [
            CVPixelBufferGetBaseAddressOfPlane(out, 0)?.assumingMemoryBound(to: UInt8.self),
            CVPixelBufferGetBaseAddressOfPlane(out, 1)?.assumingMemoryBound(to: UInt8.self), nil, nil,
        ]
        let dstStride: [Int32] = [Int32(CVPixelBufferGetBytesPerRowOfPlane(out, 0)), Int32(CVPixelBufferGetBytesPerRowOfPlane(out, 1)), 0, 0]
        sws_scale(sws, src, srcStride, 0, Int32(h), dst, dstStride)
        return out
    }

    private func enqueueVideo(_ pb: CVPixelBuffer, at t: Double, serial: Int) {
        var desc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &desc)
        guard let desc else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 90000), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: desc, sampleTiming: &timing, sampleBufferOut: &sb)
        guard let sb, let layer else { return }
        #if DEBUG
        if RiggyEngine.diary != nil, grey(pb) > 0.12 { locked { _facts.greys += 1 } }
        #endif
        if abs(t - lastSpots) > 0.45, wantsSpots, let s = Spots.read(pb) {
            lastSpots = t
            locked { _spots.append((t, s)); if _spots.count > 30 { _spots.removeFirst(_spots.count - 30) } }
        }
        var full = false
        let most = PictureRule.ahead(bytes: CVPixelBufferGetDataSize(pb))
        while !abort.isSet && vq.serial == serial && (crowded(t, most) || early(t)) {
            if layer.status == .failed { layer.flush() }
            // It will begin where the sound does: those before that won't be seen, and only take up the room.
            if locked({ !_clockStarted && _resumeAt == nil && _firstAudio.map { a in t <= a && (live || a - (_firstVideo ?? a) <= 3) } == true }) {
                renderLock.lock(); if vq.serial == serial, !clockStarted { layer.flush(); ahead = [] }; renderLock.unlock()
            }
            if !full { full = true; locked { _fullVideo = true } }
            tick()
            Thread.sleep(forTimeInterval: 0.005)
        }
        if full { locked { _fullVideo = false } }
        renderLock.lock()
        defer { renderLock.unlock() }
        // Skipped meanwhile: this picture is from before.
        if abort.isSet || vq.serial != serial { return }
        if layer.status == .failed { layer.flush() }
        layer.enqueue(sb)
        ahead.append(t)
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        locked {
            // Some channels have a picture only now and then: that's no gap.
            let step = t - _lastVideo
            if _firstVideo == nil { _firstVideo = t; _usualStep = 0.04 } else if step > max(0.5, 5 * _usualStep) { note(&_gapsVideo, _lastVideo, t) }
            if step > 0 { _usualStep += (min(step, 3 * _usualStep) - _usualStep) * 0.2 }
            _counted += 1
            if t - _countedFrom > 4 || t < _countedFrom { _countedFrom = t; _counted = 0 } else if t - _countedFrom >= 2 { _facts.perSecond = Double(_counted) / (t - _countedFrom); _countedFrom = t; _counted = 0 }
            _lastVideo = t
            _sawVideo = true
            _pictures += 1
            if _videoSize.width != CGFloat(w) || _videoSize.height != CGFloat(h) { _videoSize = CGSize(width: w, height: h) }
            _facts.width = w; _facts.height = h
            knowsSize(w * h)
        }
        maybeStartClock(force: false)
    }

    /// The pictures that were handed over and haven't been shown yet (picture thread only).
    private var ahead: [Double] = []
    /// Half a second of them is enough, and `most` is as many as there's room for: one of 4K takes 25 MB.
    ///
    /// The screen itself says that it has enough after five to seven (`isReadyForMoreMediaData`). With fifty in a second that's less
    /// than a tenth of a second, and a single large picture that takes the decoder longer than that is seen as a jolt. It takes more all
    /// the same, and by Apple's own count it then drops about half as many (Tests/probe/lead.swift).
    private func crowded(_ t: Double, _ most: Int) -> Bool {
        let now = place()
        if let now { ahead.removeAll { $0 <= now } }
        guard ahead.count >= 8 else { return false }
        return ahead.count >= most || t - (now ?? ahead[0]) > 0.5
    }

    private let outRate = Int32(SoundLine.rate)
    /// The sound format the converter was made for (sound thread only); it can change with an advert or a film.
    private var soundShape: (Int32, Int32, Int32) = (0, 0, 0)

    private func audioLoop() {
        var current: Int32 = -1
        var ctx: UnsafeMutablePointer<AVCodecContext>?
        var noHw: UnsafeMutablePointer<AVBufferRef>?
        var swr: OpaquePointer?
        var line = SoundLine()
        var framePtr = av_frame_alloc()
        defer {
            if ctx != nil { avcodec_free_context(&ctx) }
            swr_free(&swr)
            av_frame_free(&framePtr)
            if let f = line.evened { Loudness.keep(called, f) }
        }
        guard let frame = framePtr else { return }
        var serial = aq.serial
        var flushedAtEnd = false
        /// Some that came just now were damaged on their way: the next few are looked at more closely. And how many were left out.
        var doubtful = 0, damaged = 0
        /// Dolby's pieces carry a sum that says whether they're whole.
        var dolby: Dolby?
        /// So many in a row that came whole and couldn't be read: then Apple's own decoder may know more.
        var unread = 0, apple = false
        #if DEBUG
        SoundTap.shared.fresh()
        #endif

        func decoded(_ actx: UnsafeMutablePointer<AVCodecContext>, _ st: UnsafeMutablePointer<AVStream>) {
            while !abort.isSet, avcodec_receive_frame(actx, frame) >= 0 {
                defer { av_frame_unref(frame) }
                let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
                // The first few pieces of a channel often don't say when they're to be heard: they come right after one another.
                let t = seconds(pts, st)
                if let t, let d = locked({ _dropBefore }), t < d - 0.05 { continue }
                // It couldn't be read, and was made up: a hum, mostly.
                if frame.pointee.decode_error_flags != 0 { line.broken(); damaged += 1; unread += 1; continue }
                unread = 0
                for s in convert(frame, at: t, doubtful: doubtful > 0, proven: dolby?.counts ?? false, swr: &swr, line: &line) { enqueueAudio(s, serial: serial) }
            }
            let shape = soundShape, louder = line.evens ? line.factor : nil
            locked { _soundBreaks = line.breaks; _facts.hz = Int(shape.0); _facts.channels = Int(shape.2); _facts.louder = louder; _facts.damagedSound = max(damaged, line.filled) }
        }

        while !abort.isSet {
            let wanted = aIndex
            if wanted != current {
                if ctx != nil { avcodec_free_context(&ctx) }
                swr_free(&swr)
                line.reset()
                current = wanted
                if let st = stream(wanted) {
                    ctx = openCodec(st, hardware: false, hw: &noHw)
                    let id = st.pointee.codecpar.pointee.codec_id, codec = String(cString: avcodec_get_name(id))
                    dolby = id == AV_CODEC_ID_AC3 || id == AV_CODEC_ID_EAC3 ? Dolby() : nil; unread = 0; apple = false
                    locked { _facts.sound = codec }
                }
            }
            let even = evens
            if even != line.evens { line.even(even, remembered: even ? Loudness.of(called) : nil) }
            guard let (pkt, s) = aq.pop() else {
                checkUnderrun()
                if aq.isDrained {
                    // The last of it, which waited for what would come after.
                    if !flushedAtEnd {
                        flushedAtEnd = true
                        if let actx = ctx, let st = stream(current) { avcodec_send_packet(actx, nil); decoded(actx, st); avcodec_flush_buffers(actx) }
                        for s in line.finish() { enqueueAudio(s, serial: serial) }
                    }
                    maybeStartClock(force: vIndex < 0 || vq.isDrained)
                }
                continue
            }
            if s != serial { serial = s; if let ctx { avcodec_flush_buffers(ctx) }; swr_free(&swr); line.reset(); flushedAtEnd = false }
            var p: UnsafeMutablePointer<AVPacket>? = pkt
            defer { av_packet_free(&p) }
            guard pkt.pointee.stream_index == current, let actx = ctx, let st = stream(current) else { continue }
            // 2: AV_PKT_FLAG_CORRUPT
            if pkt.pointee.flags & (2 | HOLE_BEFORE) != 0 { doubtful = 4; pkt.pointee.flags &= ~HOLE_BEFORE } else if doubtful > 0 { doubtful -= 1 }
            // One that isn't whole isn't given to the decoder at all: it would make a loud beep of it.
            if dolby != nil, let d = pkt.pointee.data, dolby?.plays(Dolby.whole(d, count: Int(pkt.pointee.size))) == false { line.broken(); damaged += 1; continue }
            if avcodec_send_packet(actx, pkt) >= 0 { decoded(actx, st) } else { line.broken(); damaged += 1; unread += 1; doubtful = max(doubtful, 2) }
            if unread >= 12, !apple {
                apple = true
                let codec = String(cString: avcodec_get_name(st.pointee.codecpar.pointee.codec_id))
                note("sound: \(unread) in a row weren't read, trying Apple's decoder")
                if let own = openCodec(st, hardware: false, named: codec + "_at", hw: &noHw) { avcodec_free_context(&ctx); ctx = own; unread = 0 }
            }
        }
    }

    /// A decoded piece as two channels for the phone, put on the line with those before it (see SoundLine).
    /// `doubtful`: it may have come damaged. `proven`: this piece hasn't, but one before it may be missing.
    private func convert(_ frame: UnsafeMutablePointer<AVFrame>, at t: Double?, doubtful: Bool, proven: Bool, swr: inout OpaquePointer?, line: inout SoundLine) -> [SoundLine.Stretch] {
        let shape = (frame.pointee.sample_rate, frame.pointee.format, frame.pointee.ch_layout.nb_channels)
        if swr != nil && shape != soundShape { swr_free(&swr) }
        if swr == nil {
            soundShape = shape
            var outLayout = AVChannelLayout()
            av_channel_layout_default(&outLayout, 2)
            var s: OpaquePointer?
            let r = swr_alloc_set_opts2(&s, &outLayout, AV_SAMPLE_FMT_FLT, outRate,
                                        &frame.pointee.ch_layout, AVSampleFormat(rawValue: frame.pointee.format), frame.pointee.sample_rate, 0, nil)
            av_channel_layout_uninit(&outLayout)
            guard r >= 0, s != nil, swr_init(s) >= 0 else { swr_free(&s); return [] }
            swr = s
        }
        guard let swr else { return [] }
        // What the converter still holds of the piece before comes out first.
        let held = Double(max(0, swr_get_delay(swr, Int64(outRate)))) / Double(outRate)
        let maxOut = swr_get_out_samples(swr, frame.pointee.nb_samples)
        guard maxOut > 0 else { return [] }
        var data = [Float](repeating: 0, count: Int(maxOut) * 2)
        return data.withUnsafeMutableBytes { raw -> [SoundLine.Stretch] in
            var out: UnsafeMutablePointer<UInt8>? = raw.baseAddress?.assumingMemoryBound(to: UInt8.self)
            let input = UnsafeRawPointer(frame.pointee.extended_data).assumingMemoryBound(to: UnsafePointer<UInt8>?.self)
            let made = swr_convert(swr, &out, maxOut, input, frame.pointee.nb_samples)
            guard made > 0, let p = raw.baseAddress?.assumingMemoryBound(to: Float.self) else { return [] }
            guard let at = t.map({ $0 - held }) ?? line.next else { return [] }
            if doubtful, !proven, line.absurd(p, count: Int(made)) { line.broken(); return [] }
            return line.add(p, count: Int(made), at: at, doubtful: doubtful)
        }
    }

    private lazy var soundFormat: CMAudioFormatDescription? = {
        var asbd = AudioStreamBasicDescription(mSampleRate: Float64(outRate), mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,   // 2 channels × Float32
                                               mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var fd: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &fd)
        return fd
    }()

    /// The piece before was left out, so this one begins softly (sound thread only).
    private var rises = false
    private func enqueueAudio(_ given: SoundLine.Stretch, serial: Int) {
        guard let soundFormat else { return }
        let s = rises ? given.rising : given
        let n = s.samples.count / 2, len = n * 8
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: len, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: len, flags: 0, blockBufferOut: &block)
        guard n > 0, let block else { return }
        _ = s.samples.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: len) }

        var sb: CMSampleBuffer?
        // To the sample: the next one begins exactly where this one ends.
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: outRate),
                                        presentationTimeStamp: CMTime(value: CMTimeValue(s.start), timescale: outRate), decodeTimeStamp: .invalid)
        var size = 8
        CMSampleBufferCreate(allocator: nil, dataBuffer: block, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: soundFormat, sampleCount: n, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                             sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sb)
        guard let sb, let audio else { return }
        let from = Double(s.start) / Double(outRate), to = Double(s.end) / Double(outRate)
        /// In a channel the sound of the seconds before its first picture comes first. It isn't heard, and would only take up the room.
        func isBefore() -> Bool { live && locked { !_clockStarted && _resumeAt == nil && _firstVideo.map { to <= $0 } == true } }
        var full = false, before = isBefore()
        while !before && !audio.isReadyForMoreMediaData && !abort.isSet && aq.serial == serial {
            if !full { full = true; locked { _fullAudio = true } }
            tick()
            Thread.sleep(forTimeInterval: 0.005)
            before = isBefore()
        }
        if full { locked { _fullAudio = false } }
        renderLock.lock()
        defer { renderLock.unlock() }
        if abort.isSet || aq.serial != serial { return }
        if audio.status == .failed || (before && full) { audio.flush(); handed = [] }
        let now = synchronizer?.currentTime().seconds
        // Its time has begun already. The rest of it alone would be a buzz, with one such rest after another: it's left out whole.
        let late = !before && now.map { n in from < n - ClockRule.slack && locked { _clockStarted && !_paused } } == true
        rises = late
        if !before && !late {
            audio.enqueue(sb)
            // (Until it's started the clock shows the time from before a skip, which says nothing about these.)
            if let now, handed.count > 20, clockStarted { handed.removeAll { $0.to < now } }
            handed.append((to, sb))
        }
        #if DEBUG
        if before { SoundTap.shared.fresh() } else { SoundTap.shared.add(s, now: clockStarted ? now : nil) }
        #endif
        locked {
            if _firstAudio == nil { _firstAudio = from } else if from - _lastAudio > 0.3 { note(&_gapsAudio, _lastAudio, from) }
            _rule.came(from: from, to: to, now: _clockStarted && !_paused ? now : nil)
            _lastAudio = to
            if !before && !late { _soundPlayed += n }
        }
        maybeStartClock(force: false)
    }

    // MARK: clock

    /// Remembers where a part is missing; under `lock`.
    private func note(_ gaps: inout [(from: Double, to: Double)], _ from: Double, _ to: Double) {
        gaps.append((from, to))
        if gaps.count > 20 { gaps.removeFirst(10) }
    }

    /// Both halves as the clock's rule sees them; under `lock`.
    private func sides() -> (picture: ClockRule.Side, sound: ClockRule.Side) {
        // A picture is there for a moment too; `_lastVideo` is where that begins.
        (ClockRule.Side(exists: vIndex >= 0 && !_dark, first: _firstVideo, last: _lastVideo + 0.02, waiting: vq.count > 0 || _underWay, full: _fullVideo, ended: vq.isDrained, gaps: _gapsVideo, read: _readTo),
         ClockRule.Side(exists: aIndex >= 0, first: _firstAudio, last: _lastAudio, waiting: aq.count > 0, full: _fullAudio, ended: aq.isDrained, gaps: _gapsAudio, read: _readSound))
    }

    /// The sound that was given to its renderer and may not have been heard yet; under `renderLock`.
    private var handed: [(to: Double, sb: CMSampleBuffer)] = []
    /// Sets the clock to another time while something was played already; under `renderLock`. The sound's renderer counts on from where it
    /// was all the same, and the clock would stand still at the new time for as long as the leap is (Tests/probe/leap.swift). So that one
    /// is emptied first, and given what comes from there on once more.
    private func set(_ sync: AVSampleBufferRenderSynchronizer, to t: Double, rate: Float, leaps: Bool) {
        if leaps { audio?.flush() }
        // The clock is set before anyone may read it, so the old stream's time never shows.
        sync.setRate(rate, time: CMTime(seconds: t, preferredTimescale: 90000))
        guard leaps else { return }
        handed.removeAll { $0.to <= t }
        for h in handed { audio?.enqueue(h.sb) }
    }

    /// While the phone has no room for more: the clock may have to start, or to leap over a part that's missing.
    private func tick() { if clockStarted { leap(); wake() } else { maybeStartClock(force: false) } }

    /// The clock is meant to run, and stands: the phone's sound does that when something else had it for a moment, when headphones come or
    /// go, or when it's given too little to begin with. Then it's set going again; the longer it doesn't help, the less often.
    private func wake() {
        guard let sync = synchronizer, locked({ let c = ticking(); if c < _nextLook { return false }; _nextLook = c + 0.2; return true }) else { return }
        renderLock.lock()
        defer { renderLock.unlock() }
        // (While it's looking for another place in a film the clock is held on purpose.)
        let now = sync.currentTime().seconds, clock = ticking(), rate = locked { _clockStarted && !_paused && !_buffering ? _rate : 0 }
        guard rate > 0, now.isFinite, abs(now - stood.at) < 0.001 else { stood = (now.isFinite ? now : -1, clock, 0); return }
        guard clock - stood.since > 2.5 * Double(1 << min(stood.times, 4)) else { return }
        note(String(format: "the clock stands at %.2f: set going again", now))
        // Usually it waits until there's enough of everything. If that hasn't helped it begins at once.
        if stood.times > 0 { sync.delaysRateChangeUntilHasSufficientMediaData = false }
        stood = (now, clock, stood.times + 1)
        locked { _facts.woken += 1 }
        #if DEBUG
        RiggyEngine.wakes += 1
        #endif
        set(sync, to: now, rate: rate, leaps: true)
    }
    /// Where the clock was, since when it has been there, and how often it was set going again since then; under `renderLock`.
    private var stood = (at: -1.0, since: 0.0, times: 0)
    private var _nextLook = 0.0

    /// iOS emptied the sound's renderer by itself: from there on (`t`) it's given everything once more.
    func lostSound(from t: Double?) {
        renderLock.lock()
        defer { renderLock.unlock() }
        guard let audio, let now = synchronizer?.currentTime().seconds, now.isFinite else { return }
        // A clock that hasn't been started yet still shows the time of what was on before; then none of it has been heard. And what it says
        // about when it was can be about that too.
        if clockStarted {
            let from = t.flatMap { $0 > now && $0 < now + 3 ? $0 : nil } ?? now
            handed.removeAll { $0.to <= from }
        }
        #if DEBUG
        RiggyEngine.thrown += 1
        #endif
        note(String(format: "iOS threw the sound away at %.2f (it says %.2f), %d pieces are given to it again", now, t ?? -1, handed.count))
        audio.flush()
        for h in handed { audio.enqueue(h.sb) }
    }

    /// Where a channel lost a few seconds there's neither picture nor sound: it goes on after that.
    private func leap() {
        guard live, let sync = synchronizer, !locked({ _gapsVideo.isEmpty && _gapsAudio.isEmpty }) else { return }
        renderLock.lock()
        defer { renderLock.unlock() }
        let now = sync.currentTime().seconds
        let go = locked { () -> (Double, Float)? in
            guard _clockStarted, !_paused else { return nil }
            _gapsVideo.removeAll { $0.to < now - 1 }; _gapsAudio.removeAll { $0.to < now - 1 }
            let (v, s) = sides()
            return _rule.leap(at: now, picture: v, sound: s).map { ($0, _rate) }
        }
        if let go { note(String(format: "leaps from %.2f to %.2f", now, go.0)); set(sync, to: go.0, rate: go.1, leaps: true) }
    }

    /// Starts the shared clock once there's a little picture and sound queued, so they begin together. `force`: nothing more comes.
    private func maybeStartClock(force: Bool) {
        guard let sync = synchronizer else { return }
        renderLock.lock()
        defer { renderLock.unlock() }
        let go: (Double, Float, Bool)? = locked {
            guard !_clockStarted, !_seeking, live || _seekToMs == nil else { return nil }
            let waited = Date().timeIntervalSince(_startWait), rate = _paused ? 0 : _rate, (v, s) = sides()
            if let at = _resumeAt {
                // Carrying on after running dry: it gathers a bit more first, so it doesn't stop again.
                let leap = _rule.leap(at: at, picture: v, sound: s), from = leap ?? at
                return _rule.goesOn(from: from, picture: v, sound: s, waited: waited, end: force, brim: _brim) ? (from, rate, leap != nil) : nil
            }
            return _rule.start(picture: v, sound: s, read: _readTo, waited: waited, end: force, brim: _brim).map { ($0, rate, false) }
        }
        guard let go else { return }
        let store = locked { (max(_readTo, _lastVideo) - go.0, max(_readSound, _lastAudio) - go.0, _resumeAt != nil, Date().timeIntervalSince(_startWait)) }
        note(String(format: "%@ after %.1f s, with %.1f s of picture and %.1f s of sound", store.2 ? "goes on" : "begins", store.3, vIndex < 0 ? 0 : store.0, aIndex < 0 ? 0 : store.1))
        set(sync, to: go.0, rate: go.1, leaps: go.2)
        let rate = locked { () -> Float in
            _clockStarted = true
            _buffering = false
            _resumeAt = nil
            if _seekToMs == nil { _seekTarget = nil }
            return _paused ? 0 : _rate
        }
        if rate != go.1 { sync.rate = rate }
    }

    /// Nothing left to play because the network is slow: stop the clock until more has arrived, instead of
    /// letting it run on (which would throw away everything that comes in late).
    private func checkUnderrun() {
        // Also called while waiting for the first pictures, when the reader itself may be stuck on the network.
        if !clockStarted { maybeStartClock(force: false); return }
        leap(); wake()
        guard let sync = synchronizer else { return }
        renderLock.lock()
        defer { renderLock.unlock() }
        let now = sync.currentTime().seconds
        let dry = locked { () -> Bool in
            guard _clockStarted, !_paused, _pictures > 10 || vIndex < 0 || _soundPlayed > 2 * SoundLine.rate else { return false }
            let (v, s) = sides()
            guard _rule.runsDry(at: now, picture: v, sound: s, read: _readTo) else { return false }
            _clockStarted = false
            _buffering = true
            // Not a moment later than where the sound ends: it goes on from there.
            _resumeAt = s.exists && s.last < now && s.last > now - 0.3 ? s.last : now
            _startWait = Date()
            _rule.stopped(at: ticking())
            _waits += 1
            Experience.stopped(large: _large)
            return true
        }
        if dry {
            sync.rate = 0
            let (v, a, to, rate) = locked { (_lastVideo - now, _lastAudio - now, max(_readTo, _readSound) - now, _flow.speeds(clock: ticking())) }
            note(String(format: "stops: %.1f s of picture and %.1f s of sound left, %.1f s read", vIndex < 0 ? 0 : v, aIndex < 0 ? 0 : a, to) + (rate.map { ", \(Details.tooSlow(comes: $0.comes, needs: $0.needs))" } ?? ""))
        }
    }
}
#else
import UIKit
/// The Apple TV app doesn't include the RiggyIPTV engine yet; this stand-in is never used there.
@MainActor
final class RiggyEngine {
    enum State: Equatable { case idle, opening, playing, ended, failed(String) }
    struct Track: Equatable { let id: Int; let name: String; let selected: Bool; var language = "", title = "" }
    let view = UIView()
    let state: State = .idle
    let lastError = ""
    func open(_ url: URL, userAgent: String, referrer: String, live: Bool) {}
    func stop() {}
    func play() {}
    func pause() {}
    var isPaused: Bool { false }
    var isBuffering: Bool { false }
    var isPlaying: Bool { false }
    var timeMs: Int { 0 }
    var durationMs: Int { 0 }
    var hasVideo: Bool { false }
    var videoSize: CGSize { .zero }
    var rate: Float = 1
    func seek(toMs ms: Int) {}
    func setBackgrounded(_ b: Bool) {}
    var waitingForProvider: Bool { false }
    func takeSeekFailure() -> Bool { false }
    var subtitleText: String { "" }
    var audioTracks: [Track] { [] }
    var subtitleTracks: [Track] { [] }
    func selectAudio(id: Int) {}
    func selectSubtitle(id: Int?) {}
    struct Facts: Equatable {}
    var facts: Facts? { nil }
    var tooSlow: (needs: Double, comes: Double)? { nil }
    var evens = false
    var soundKey = ""
    var speaks = ""
    var later = 0.0
    var close = false
}
#endif
