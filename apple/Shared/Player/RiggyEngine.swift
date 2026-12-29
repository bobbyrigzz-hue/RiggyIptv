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
        /// What the sound is played with, while loud and quiet are evened out.
        var louder: Float?
        /// When the last picture is shown, and when that would have been if the sound weren't moved.
        var shown = 0.0, meant = 0.0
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
        synchronizer.addRenderer(view.displayLayer)
        synchronizer.addRenderer(audioRenderer)
        // For a film that's watched faster or slower: made for voices.
        audioRenderer.audioTimePitchAlgorithm = .timeDomain
    }

    deinit { MainActor.assumeIsolated { session?.cancel() } }

    // MARK: control

    func open(_ url: URL, userAgent: String, referrer: String, live: Bool) {
        let previous = session ?? Self.last
        previous?.cancel()
        synchronizer.setRate(0, time: .zero)
        view.displayLayer.flushAndRemoveImage()
        audioRenderer.flush()
        paused = false
        chosenSubtitle = nil
        let s = Session(url: url.absoluteString, userAgent: userAgent, referrer: referrer, live: live, called: soundKey, previous: previous,
                        layer: view.displayLayer, audio: audioRenderer, synchronizer: synchronizer)
        s.rate = wantedRate
        s.wantsSpots = !lit.isEmpty
        s.speaks = speaks
        s.evens = evens
        s.later = later
        s.close = close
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

    func setBackgrounded(_ b: Bool) {
        backgrounded = b
        // Coming back: the picture layer may have been stopped by the system while in the background.
        if !b, view.displayLayer.status == .failed { view.displayLayer.flush() }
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
private let AVERROR_EIO_VALUE: Int32 = -EIO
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

private final class Session {
    let url: String
    let userAgent: String
    let referrer: String
    let live: Bool
    /// What it's remembered by.
    let called: String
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
    /// For counting how many pictures there are in a second.
    private var _countedFrom = -100.0, _counted = 0
    func facts(at now: Double?) -> RiggyEngine.Facts {
        locked {
            var f = _facts
            if let now { f.inStore = max(0, max(_readTo, _lastVideo, _lastAudio) - now) }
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

    init(url: String, userAgent: String, referrer: String, live: Bool, called: String, previous: Session?,
         layer: AVSampleBufferDisplayLayer, audio: AVSampleBufferAudioRenderer, synchronizer: AVSampleBufferRenderSynchronizer) {
        self.url = url
        self.userAgent = userAgent
        self.referrer = referrer
        self.live = live
        self.called = called
        _rule = ClockRule(live: live)
        self.previous = previous
        self.layer = layer
        self.audio = audio
        self.synchronizer = synchronizer
    }

    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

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

    func seek(toMs ms: Int) { locked { _seekToMs = ms; _seekTarget = Double(ms) / 1000 } }
    func selectAudio(stream: Int) { locked { _wantedAudio = Int32(stream) } }

    private func setState(_ s: RiggyEngine.State) { locked { _state = s } }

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
    private var vThread: Thread?
    private var aThread: Thread?
    private var vRunning = false
    private var aRunning = false
    private let threadsCond = NSCondition()

    private func run() {
        defer {
            // The connection goes first, so the next stream never waits for this one's decoders to stop.
            if let io = _io { riggy_io_hang_up(io) }
            stopDecoderThreads()
            vq.clear(); aq.clear()
            closeInput()
            doneCond.lock(); done = true; doneCond.broadcast(); doneCond.unlock()
        }
        // One connection at a time: let the previous stream finish closing first.
        previous?.waitUntilDone(timeout: 3)
        previous = nil
        if abort.isSet { return }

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
            case .retry: closeInput(); continue
            case .fail: return
            }
            if opened { break }
        }
        if !opened { if !abort.isSet && state == .opening { setState(.failed(lastOpenError)) }; return }
        if abort.isSet { return }

        findStreams()
        if vIndex < 0 && aIndex < 0 { setState(.failed("No picture or sound in this stream")); return }
        setState(.playing)
        locked { _startWait = Date() }
        startDecoderThreads()

        guard let pkt = av_packet_alloc() else { return }
        defer { var p: UnsafeMutablePointer<AVPacket>? = pkt; av_packet_free(&p) }
        var ended = false
        while !abort.isSet {
            if handleRequests() { ended = false }
            if !clockStarted { maybeStartClock(force: false) }
            if ended {
                if live { setState(.failed(networkError("The stream ended"))); return }
                if vq.isDrained && aq.isDrained {
                    guard clockStarted, let sync = synchronizer else { maybeStartClock(force: true); if !clockStarted { setState(.ended); return }; continue }
                    let last = locked { max(_lastVideo, _lastAudio) }
                    if sync.currentTime().seconds >= last - 0.15 { setState(.ended); return }
                }
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            // Read well ahead (up to about 40 seconds), so short network hiccups are never noticed.
            if vq.count > 1000 || aq.count > 2500 || vq.bytes + aq.bytes > 40 << 20 { Thread.sleep(forTimeInterval: 0.02); continue }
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
            locked { _facts.bytes += size }
            if si == vIndex || si == aIndex {
                if !live || smooth(pkt, si) {
                    if base == nil, pkt.pointee.pts != NOPTS, let st = stream(si) {
                        base = Double(pkt.pointee.pts) * Double(st.pointee.time_base.num) / Double(st.pointee.time_base.den)
                    }
                    if si == vIndex {
                        vq.push(pkt)
                        if let st = stream(si), let t = seconds(pkt.pointee.dts != NOPTS ? pkt.pointee.dts : pkt.pointee.pts, st) { locked { _readTo = max(_readTo, t - _later) } }
                    } else {
                        aq.push(pkt)
                        if let st = stream(si), let t = seconds(pkt.pointee.pts != NOPTS ? pkt.pointee.pts : pkt.pointee.dts, st) { locked { _readSound = max(_readSound, t) } }
                    }
                }
            } else if let d = textDecoders[si] {
                readSubtitle(pkt, d)
            }
            av_packet_unref(pkt)
        }
    }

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
        if let io = _io { let n = riggy_io_reopened(io); if n != reopened { reopened = n; times.reconnected() } }
        let there = Double(raw) * tb
        guard let t = times.place(there, of: si, lasts: pkt.pointee.duration > 0 ? Double(pkt.pointee.duration) * tb : 0.04) else { return false }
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
    private var foundPlaylist = false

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
        var isHls = foundPlaylist || address?.path.lowercased().hasSuffix(".m3u8") == true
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
            // HLS is many small files. One connection at a time, each closed before the next.
            av_dict_set(&opts, "user_agent", userAgent, 0)
            if !referrer.isEmpty { av_dict_set(&opts, "referer", referrer, 0) }
            av_dict_set(&opts, "icy", "0", 0)
            av_dict_set(&opts, "tls_verify", "0", 0)
            av_dict_set(&opts, "rw_timeout", "15000000", 0)
            av_dict_set(&opts, "http_multiple", "0", 0)
            av_dict_set(&opts, "http_persistent", "0", 0)
            av_dict_set(&opts, "seg_max_retry", "4", 0)
        }

        var ctx: UnsafeMutablePointer<AVFormatContext>? = fmtCtx
        let r = avformat_open_input(&ctx, target, nil, &opts)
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
        locked { _facts.format = packed; _facts.picture = codec; _facts.perSecond = pace < 121 ? pace : 0 }
        refreshAudioTracks()
        findSubtitles()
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
            _seekToMs = nil; _wantedAudio = nil
            return (s, a)
        }
        var moved = false
        if let a = wantAudio, a != aIndex, stream(a) != nil {
            aIndex = a
            refreshAudioTracks()
            if live {
                renderLock.lock()
                aq.clear()
                audio?.flush()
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
            _rule = ClockRule(live: live); _readTo = 0; _readSound = 0; _gapsVideo = []; _gapsAudio = []
            _dropBefore = target
            _startWait = Date()
        }
        synchronizer?.rate = 0
        layer?.flush()
        audio?.flush()
        return true
    }

    // MARK: decoder threads

    private var _dropBefore: Double?

    private func startDecoderThreads() {
        if vIndex >= 0 {
            vRunning = true
            let t = Thread { [self] in self.videoLoop(); threadsCond.lock(); vRunning = false; threadsCond.broadcast(); threadsCond.unlock() }
            t.name = "RiggyEngine.video"; t.qualityOfService = .userInitiated
            vThread = t; t.start()
        }
        if aIndex >= 0 {
            aRunning = true
            let t = Thread { [self] in self.audioLoop(); threadsCond.lock(); aRunning = false; threadsCond.broadcast(); threadsCond.unlock() }
            t.name = "RiggyEngine.audio"; t.qualityOfService = .userInteractive
            aThread = t; t.start()
        }
    }

    private func stopDecoderThreads() {
        abort.set()
        threadsCond.lock()
        let until = Date().addingTimeInterval(3)
        while (vRunning || aRunning) && Date() < until { threadsCond.wait(until: Date().addingTimeInterval(0.05)) }
        threadsCond.unlock()
    }

    private func openCodec(_ st: UnsafeMutablePointer<AVStream>, hardware: Bool, hw: inout UnsafeMutablePointer<AVBufferRef>?) -> UnsafeMutablePointer<AVCodecContext>? {
        guard let par = st.pointee.codecpar, let codec = avcodec_find_decoder(par.pointee.codec_id),
              let ctx = avcodec_alloc_context3(codec) else { return nil }
        var c: UnsafeMutablePointer<AVCodecContext>? = ctx
        if avcodec_parameters_to_context(ctx, par) < 0 { avcodec_free_context(&c); return nil }
        ctx.pointee.pkt_timebase = st.pointee.time_base
        ctx.pointee.thread_count = 0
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

    private func videoLoop() {
        guard let st = stream(vIndex) else { return }
        var hw: UnsafeMutablePointer<AVBufferRef>?
        var ctx = openCodec(st, hardware: true, hw: &hw)
        var sws: UnsafeMutablePointer<SwsContext>?
        var pool: CVPixelBufferPool?
        var poolSize = (0, 0)
        var framePtr = av_frame_alloc()
        defer {
            if ctx != nil { avcodec_free_context(&ctx) }
            if hw != nil { av_buffer_unref(&hw) }
            if let s = sws { sws_freeContext(s) }
            av_frame_free(&framePtr)
        }
        guard let vctx = ctx, let frame = framePtr else { return }
        var serial = vq.serial
        var flushedAtEnd = false
        var kind = (byPhone: false, interlaced: false), told = false

        func emit() {
            while !abort.isSet {
                if avcodec_receive_frame(vctx, frame) < 0 { return }
                defer { av_frame_unref(frame) }
                // 8: AV_FRAME_FLAG_INTERLACED
                let k = (byPhone: frame.pointee.format == AV_PIX_FMT_VIDEOTOOLBOX.rawValue, interlaced: frame.pointee.flags & 8 != 0)
                if !told || k != kind { told = true; kind = k; locked { _facts.byPhone = k.byPhone; _facts.interlaced = k.interlaced } }
                let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
                guard let t = seconds(pts, st) else { continue }
                if let d = locked({ _dropBefore }), t < d - 0.05 { continue }
                guard let pb = pixelBuffer(frame, &sws, &pool, &poolSize) else { continue }
                let moved = locked { () -> Double in _facts.meant = t; _facts.shown = t - _later; return t - _later }
                enqueueVideo(pb, at: moved, serial: serial)
            }
        }

        while !abort.isSet {
            guard let (pkt, s) = vq.pop() else {
                checkUnderrun()
                if vq.isDrained && !flushedAtEnd {
                    flushedAtEnd = true
                    avcodec_send_packet(vctx, nil); emit(); avcodec_flush_buffers(vctx)
                    maybeStartClock(force: aIndex < 0 || aq.isDrained)
                }
                continue
            }
            if s != serial { serial = s; avcodec_flush_buffers(vctx); flushedAtEnd = false }
            var p: UnsafeMutablePointer<AVPacket>? = pkt
            if avcodec_send_packet(vctx, pkt) >= 0 { emit() }
            av_packet_free(&p)
        }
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
        if abs(t - lastSpots) > 0.45, wantsSpots, let s = Spots.read(pb) {
            lastSpots = t
            locked { _spots.append((t, s)); if _spots.count > 30 { _spots.removeFirst(_spots.count - 30) } }
        }
        var full = false
        while !abort.isSet && vq.serial == serial && (!layer.isReadyForMoreMediaData || early(t)) {
            if layer.status == .failed { layer.flush() }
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
        }
        maybeStartClock(force: false)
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
                for s in convert(frame, at: t, swr: &swr, line: &line) { enqueueAudio(s, serial: serial) }
            }
            let shape = soundShape, louder = line.evens ? line.factor : nil
            locked { _soundBreaks = line.breaks; _facts.hz = Int(shape.0); _facts.channels = Int(shape.2); _facts.louder = louder }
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
                    let codec = String(cString: avcodec_get_name(st.pointee.codecpar.pointee.codec_id))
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
            if avcodec_send_packet(actx, pkt) >= 0 { decoded(actx, st) }
        }
    }

    /// A decoded piece as two channels for the phone, put on the line with those before it (see SoundLine).
    private func convert(_ frame: UnsafeMutablePointer<AVFrame>, at t: Double?, swr: inout OpaquePointer?, line: inout SoundLine) -> [SoundLine.Stretch] {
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
            return line.add(p, count: Int(made), at: at)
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

    private func enqueueAudio(_ s: SoundLine.Stretch, serial: Int) {
        guard let soundFormat else { return }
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
        if audio.status == .failed || (before && full) { audio.flush() }
        if !before { audio.enqueue(sb) }
        #if DEBUG
        if before { SoundTap.shared.fresh() } else { SoundTap.shared.add(s, now: clockStarted ? synchronizer?.currentTime().seconds : nil) }
        #endif
        let now = synchronizer?.currentTime().seconds
        locked {
            if _firstAudio == nil { _firstAudio = from } else if from - _lastAudio > 0.3 { note(&_gapsAudio, _lastAudio, from) }
            _rule.came(from: from, to: to, now: _clockStarted && !_paused ? now : nil)
            _lastAudio = to
            if !before { _soundPlayed += n }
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
        (ClockRule.Side(exists: vIndex >= 0, first: _firstVideo, last: _lastVideo + 0.02, waiting: vq.count > 0, full: _fullVideo, ended: vq.isDrained, gaps: _gapsVideo, read: _readTo),
         ClockRule.Side(exists: aIndex >= 0, first: _firstAudio, last: _lastAudio, waiting: aq.count > 0, full: _fullAudio, ended: aq.isDrained, gaps: _gapsAudio, read: _readSound))
    }

    /// While the phone has no room for more: the clock may have to start, or to leap over a part that's missing.
    private func tick() { if clockStarted { leap() } else { maybeStartClock(force: false) } }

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
        if let go { sync.setRate(go.1, time: CMTime(seconds: go.0, preferredTimescale: 90000)) }
    }

    /// Starts the shared clock once there's a little picture and sound queued, so they begin together. `force`: nothing more comes.
    private func maybeStartClock(force: Bool) {
        guard let sync = synchronizer else { return }
        renderLock.lock()
        defer { renderLock.unlock() }
        let go: (Double, Float)? = locked {
            guard !_clockStarted else { return nil }
            let waited = Date().timeIntervalSince(_startWait), rate = _paused ? 0 : _rate, (v, s) = sides()
            if let at = _resumeAt {
                // Carrying on after running dry: it gathers a bit more first, so it doesn't stop again.
                let from = _rule.leap(at: at, picture: v, sound: s) ?? at
                return _rule.goesOn(from: from, picture: v, sound: s, waited: waited, end: force) ? (from, rate) : nil
            }
            return _rule.start(picture: v, sound: s, read: _readTo, waited: waited, end: force).map { ($0, rate) }
        }
        guard let go else { return }
        // The clock is set before anyone may read it, so the old stream's time never shows.
        sync.setRate(go.1, time: CMTime(seconds: go.0, preferredTimescale: 90000))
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
        leap()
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
            return true
        }
        if dry { sync.rate = 0 }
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
    var evens = false
    var soundKey = ""
    var speaks = ""
    var later = 0.0
    var close = false
}
#endif
