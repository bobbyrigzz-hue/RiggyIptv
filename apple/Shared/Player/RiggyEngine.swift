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
    struct Track: Equatable { let id: Int; let name: String; let selected: Bool }

    let view = RiggyVideoView()
    private let audioRenderer = AVSampleBufferAudioRenderer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private var session: Session?
    /// The last stopped stream, so the next one waits for its connection to close.
    private var retired: Session?
    private var wantedRate: Float = 1
    private var paused = false
    private var backgrounded = false

    init() {
        synchronizer.addRenderer(view.displayLayer)
        synchronizer.addRenderer(audioRenderer)
    }

    deinit { MainActor.assumeIsolated { session?.cancel() } }

    // MARK: control

    func open(_ url: URL, userAgent: String, referrer: String, live: Bool) {
        let previous = session ?? retired
        previous?.cancel()
        retired = nil
        synchronizer.rate = 0
        view.displayLayer.flushAndRemoveImage()
        audioRenderer.flush()
        paused = false
        let s = Session(url: url.absoluteString, userAgent: userAgent, referrer: referrer, live: live, previous: previous,
                        layer: view.displayLayer, audio: audioRenderer, synchronizer: synchronizer)
        s.rate = wantedRate
        session = s
        s.start()
    }

    func stop() {
        session?.cancel()
        if let s = session { retired = s }
        session = nil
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
    var timeMs: Int {
        guard let s = session, s.clockStarted else { return 0 }
        let t = synchronizer.currentTime()
        guard t.isValid, !t.isIndefinite else { return 0 }
        return max(0, Int(t.seconds * 1000))
    }
    var lastError: String { if case .failed(let m) = state { return m }; return "" }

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
    var subtitleTracks: [Track] { [] }
    func selectAudio(id: Int) { session?.selectAudio(stream: id) }
    func selectSubtitle(id: Int?) {}
}

// MARK: - Picture in picture

/// Picture in picture for the RiggyIPTV engine's picture layer: play/pause from the floating window,
/// shown as live (no progress bar).
final class RiggyPipPlayback: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate {
    private weak var engine: RiggyEngine?
    init(engine: RiggyEngine) { self.engine = engine }

    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let e = self?.engine else { return }
            if playing { e.play() } else { e.pause() }
            c.invalidatePlaybackState()
        }
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool {
        MainActor.assumeIsolated { engine?.isPaused ?? false }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion: @escaping () -> Void) {
        completion()
    }
}

// MARK: - One stream

private let AVERROR_EOF_VALUE: Int32 = -Int32(bitPattern: UInt32(0x45) | UInt32(0x4F) << 8 | UInt32(0x46) << 16 | UInt32(0x20) << 24)
private let AVERROR_EAGAIN_VALUE: Int32 = -EAGAIN
private let AVERROR_EIO_VALUE: Int32 = -EIO
private let NOPTS = Int64(bitPattern: 0x8000000000000000)
private let TIME_BASE: Int64 = 1_000_000
private let SEEK_SIZE: Int32 = 0x10000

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

/// Packets waiting for a decoder thread.
private final class PacketQueue {
    private let cond = NSCondition()
    private var items: [UnsafeMutablePointer<AVPacket>] = []
    private(set) var ended = false

    var count: Int { cond.lock(); defer { cond.unlock() }; return items.count }

    func push(_ pkt: UnsafeMutablePointer<AVPacket>) {
        guard let c = av_packet_clone(pkt) else { return }
        cond.lock(); items.append(c); cond.signal(); cond.unlock()
    }
    func markEnded() { cond.lock(); ended = true; cond.broadcast(); cond.unlock() }

    /// Next packet; nil after a short wait if there's none (the caller checks for stop / end).
    func pop() -> UnsafeMutablePointer<AVPacket>? {
        cond.lock(); defer { cond.unlock() }
        if items.isEmpty { cond.wait(until: Date().addingTimeInterval(0.05)) }
        return items.isEmpty ? nil : items.removeFirst()
    }
    var isDrained: Bool { cond.lock(); defer { cond.unlock() }; return ended && items.isEmpty }

    func clear() {
        cond.lock()
        for p in items { var q: UnsafeMutablePointer<AVPacket>? = p; av_packet_free(&q) }
        items.removeAll()
        ended = false
        cond.unlock()
    }
}

private final class Session {
    let url: String
    let userAgent: String
    let referrer: String
    let live: Bool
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
    private var _generation = 0
    private var _firstVideo: Double?
    private var _firstAudio: Double?
    private var _lastVideo: Double = 0
    private var _lastAudio: Double = 0
    private var _startWait = Date()

    var state: RiggyEngine.State { locked { _state } }
    var buffering: Bool { locked { _buffering } }
    var sawVideo: Bool { locked { _sawVideo } }
    var videoSize: CGSize { locked { _videoSize } }
    var durationMs: Int { locked { _durationMs } }
    var audioTracks: [RiggyEngine.Track] { locked { _audioTracks } }
    var clockStarted: Bool { locked { _clockStarted } }
    var rate: Float {
        get { locked { _rate } }
        set { locked { _rate = newValue } }
    }

    init(url: String, userAgent: String, referrer: String, live: Bool, previous: Session?,
         layer: AVSampleBufferDisplayLayer, audio: AVSampleBufferAudioRenderer, synchronizer: AVSampleBufferRenderSynchronizer) {
        self.url = url
        self.userAgent = userAgent
        self.referrer = referrer
        self.live = live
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
        source?.abort()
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

    func seek(toMs ms: Int) { locked { _seekToMs = ms } }
    func selectAudio(stream: Int) { locked { _wantedAudio = Int32(stream) } }

    private func setState(_ s: RiggyEngine.State) { locked { _state = s } }

    // MARK: reader thread

    private var fmt: UnsafeMutablePointer<AVFormatContext>?
    private var avio: UnsafeMutablePointer<AVIOContext>?
    private var source: HTTPSource?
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
            stopDecoderThreads()
            vq.clear(); aq.clear()
            closeInput()
            doneCond.lock(); done = true; doneCond.broadcast(); doneCond.unlock()
        }
        // One connection at a time: let the previous stream finish closing first.
        previous?.waitUntilDone(timeout: 3)
        previous = nil
        if abort.isSet { return }

        // Busy accounts answer 401/403 for a moment after the last stream closed: try a few times.
        var opened = false
        let waits: [Double] = [0, 1, 1.5, 2, 3, 4, 4, 5]
        for (attempt, wait) in waits.enumerated() {
            if abort.isSet { return }
            if attempt > 0 {
                closeInput()
                // Sleep in small steps so a channel change isn't held up.
                var slept = 0.0
                while slept < wait && !abort.isSet { Thread.sleep(forTimeInterval: 0.1); slept += 0.1 }
            }
            switch openInput() {
            case .ok: opened = true
            case .retry: continue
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
            handleRequests()
            if !clockStarted { maybeStartClock(force: false) }
            if ended {
                if live { setState(.failed(source?.lastError.isEmpty == false ? source!.lastError : "The stream ended")); return }
                if vq.isDrained && aq.isDrained, clockStarted, let sync = synchronizer {
                    let last = locked { max(_lastVideo, _lastAudio) }
                    if sync.currentTime().seconds >= last - 0.15 { setState(.ended); return }
                } else if !clockStarted && vq.isDrained && aq.isDrained {
                    setState(.ended); return
                }
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            // Read about 4 seconds ahead at most.
            if vq.count > 160 || aq.count > 260 || farAhead() { Thread.sleep(forTimeInterval: 0.02); continue }
            let r = av_read_frame(fmt, pkt)
            if r == AVERROR_EAGAIN_VALUE { Thread.sleep(forTimeInterval: 0.01); continue }
            if r < 0 {
                if abort.isSet { return }
                if r == AVERROR_EOF_VALUE {
                    vq.markEnded(); aq.markEnded(); ended = true; continue
                }
                // The connection broke: report it, and the player reconnects (films resume where they were).
                setState(.failed(source?.lastError.isEmpty == false ? source!.lastError : ffError(r)))
                return
            }
            let si = pkt.pointee.stream_index
            if base == nil, pkt.pointee.pts != NOPTS, si == vIndex || si == aIndex, let st = stream(si) {
                base = Double(pkt.pointee.pts) * Double(st.pointee.time_base.num) / Double(st.pointee.time_base.den)
            }
            if si == vIndex { vq.push(pkt) } else if si == aIndex { aq.push(pkt) }
            av_packet_unref(pkt)
        }
    }

    private func farAhead() -> Bool {
        guard clockStarted, let sync = synchronizer else { return false }
        let now = sync.currentTime().seconds
        let (lv, la) = locked { (_lastVideo, _lastAudio) }
        return (vIndex < 0 || lv - now > 3) && (aIndex < 0 || la - now > 3)
    }

    private enum OpenResult { case ok, retry, fail }
    private var lastOpenError = "The stream couldn't be opened"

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
        let isHls = URL(string: url)?.path.lowercased().hasSuffix(".m3u8") == true
        if isHls {
            // HLS fetches many small files: FFmpeg's own reader handles that.
            av_dict_set(&opts, "user_agent", userAgent, 0)
            if !referrer.isEmpty { av_dict_set(&opts, "referer", referrer, 0) }
            av_dict_set(&opts, "icy", "0", 0)
            av_dict_set(&opts, "rw_timeout", "15000000", 0)
        } else {
            guard let u = URL(string: url) else { setState(.failed("Bad address")); return .fail }
            var headers = ["User-Agent": userAgent, "Accept": "*/*"]
            if !referrer.isEmpty { headers["Referer"] = referrer }
            let src = HTTPSource(url: u, headers: headers, live: live)
            source = src
            if let f = src.start(at: 0) {
                lastOpenError = src.describe(f)
                avformat_free_context(fmtCtx)
                if case .aborted = f { return .fail }
                if case .http(let code) = f, [401, 403, 429, 456, 458, 509, 503].contains(code) { return .retry }
                if case .network = f { return .retry }
                setState(.failed(lastOpenError))
                return .fail
            }
            let size: Int32 = 64 * 1024
            guard let buf = av_malloc(Int(size)) else { avformat_free_context(fmtCtx); return .fail }
            let srcPtr = Unmanaged.passUnretained(src).toOpaque()
            let io = avio_alloc_context(buf.assumingMemoryBound(to: UInt8.self), size, 0, srcPtr, { opaque, dst, n in
                guard let opaque, let dst else { return -1 }
                let s = Unmanaged<HTTPSource>.fromOpaque(opaque).takeUnretainedValue()
                let got = s.read(into: dst, size: Int(n))
                if got > 0 { return Int32(got) }
                return got == 0 ? AVERROR_EOF_VALUE : AVERROR_EIO_VALUE
            }, nil, { opaque, offset, whence in
                guard let opaque else { return -1 }
                let s = Unmanaged<HTTPSource>.fromOpaque(opaque).takeUnretainedValue()
                let w = whence & ~0x20000 // AVSEEK_FORCE
                if w == SEEK_SIZE { return s.length }
                guard !s.live, s.rangesWork || s.length > 0 else { return -1 }
                var target = offset
                if w == SEEK_CUR { target = s.position + offset }
                if w == SEEK_END { guard s.length > 0 else { return -1 }; target = s.length + offset }
                if target == s.position { return target }
                return s.start(at: target) == nil ? target : -1
            })
            guard let io else { av_free(buf); avformat_free_context(fmtCtx); return .fail }
            io.pointee.seekable = (!live && (src.rangesWork || src.length > 0)) ? AVIO_SEEKABLE_NORMAL : 0
            avio = io
            fmtCtx.pointee.pb = io
            fmtCtx.pointee.flags |= AVFMT_FLAG_CUSTOM_IO
        }

        var ctx: UnsafeMutablePointer<AVFormatContext>? = fmtCtx
        let r = avformat_open_input(&ctx, url, nil, &opts)
        fmt = ctx
        if r < 0 {
            if abort.isSet { return .fail }
            lastOpenError = source?.lastError.isEmpty == false ? source!.lastError : ffError(r)
            if lastOpenError.contains("401") || lastOpenError.contains("403") { return .retry }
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
        if avio != nil {
            av_freep(&avio!.pointee.buffer)
            avio_context_free(&avio)
        }
        source?.close()
        source = nil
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
        if let st = stream(vIndex) {
            let w = Int(st.pointee.codecpar.pointee.width), h = Int(st.pointee.codecpar.pointee.height)
            if w > 0 && h > 0 { locked { _videoSize = CGSize(width: w, height: h) } }
        }
        refreshAudioTracks()
    }

    private func refreshAudioTracks() {
        guard let fmt else { return }
        var list: [RiggyEngine.Track] = []
        var n = 0
        for i in 0..<Int32(fmt.pointee.nb_streams) {
            guard let st = stream(i), st.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_AUDIO else { continue }
            n += 1
            func meta(_ k: String) -> String {
                guard let e = av_dict_get(st.pointee.metadata, k, nil, 0), let v = e.pointee.value else { return "" }
                return String(cString: v)
            }
            let lang = meta("language").uppercased(), title = meta("title")
            let name = [title, lang].filter { !$0.isEmpty }.joined(separator: " · ")
            list.append(.init(id: Int(i), name: name.isEmpty ? "Track \(n)" : name, selected: i == aIndex))
        }
        locked { _audioTracks = list }
    }

    private func handleRequests() {
        let (seek, wantAudio) = locked { () -> (Int?, Int32?) in
            let s = _seekToMs, a = _wantedAudio
            _seekToMs = nil; _wantedAudio = nil
            return (s, a)
        }
        if let a = wantAudio, a != aIndex, stream(a) != nil {
            aIndex = a
            refreshAudioTracks()
            if live {
                aq.clear()
                locked { _generation += 1 }
                audio?.flush()
            } else if let sync = synchronizer {
                performSeek(toSeconds: max(0, sync.currentTime().seconds))
            }
        }
        if let ms = seek, !live { performSeek(toSeconds: Double(ms) / 1000) }
    }

    private func performSeek(toSeconds target: Double) {
        guard let fmt else { return }
        let ts = Int64((target + (base ?? 0)) * Double(TIME_BASE))
        av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD)
        vq.clear(); aq.clear()
        locked {
            _generation += 1
            _clockStarted = false
            _buffering = true
            _firstVideo = nil; _firstAudio = nil
            _lastVideo = 0; _lastAudio = 0
            _dropBefore = target
            _startWait = Date()
        }
        synchronizer?.rate = 0
        layer?.flush()
        audio?.flush()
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
        var gen = locked { _generation }
        var flushedAtEnd = false

        func emit() {
            while !abort.isSet {
                if avcodec_receive_frame(vctx, frame) < 0 { return }
                defer { av_frame_unref(frame) }
                let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
                guard let t = seconds(pts, st) else { continue }
                if let d = locked({ _dropBefore }), t < d - 0.05 { continue }
                guard let pb = pixelBuffer(frame, &sws, &pool, &poolSize) else { continue }
                enqueueVideo(pb, at: t)
            }
        }

        while !abort.isSet {
            let g = locked { _generation }
            if g != gen { gen = g; avcodec_flush_buffers(vctx); flushedAtEnd = false }
            guard let pkt = vq.pop() else {
                if vq.isDrained && !flushedAtEnd {
                    flushedAtEnd = true
                    avcodec_send_packet(vctx, nil); emit(); avcodec_flush_buffers(vctx)
                    maybeStartClock(force: true)
                }
                continue
            }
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

    private func enqueueVideo(_ pb: CVPixelBuffer, at t: Double) {
        var desc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &desc)
        guard let desc else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 90000), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: desc, sampleTiming: &timing, sampleBufferOut: &sb)
        guard let sb, let layer else { return }
        while !layer.isReadyForMoreMediaData && !abort.isSet {
            if layer.status == .failed { layer.flush() }
            // The renderer is full but nothing is playing yet: start now rather than wait forever.
            if !clockStarted { maybeStartClock(force: true) }
            Thread.sleep(forTimeInterval: 0.005)
        }
        if abort.isSet { return }
        if layer.status == .failed { layer.flush() }
        layer.enqueue(sb)
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        locked {
            _lastVideo = t
            if _firstVideo == nil { _firstVideo = t }
            _sawVideo = true
            if _videoSize.width != CGFloat(w) || _videoSize.height != CGFloat(h) { _videoSize = CGSize(width: w, height: h) }
        }
        maybeStartClock(force: false)
    }

    private let outRate: Int32 = 48000

    private func audioLoop() {
        var current: Int32 = -1
        var ctx: UnsafeMutablePointer<AVCodecContext>?
        var noHw: UnsafeMutablePointer<AVBufferRef>?
        var swr: OpaquePointer?
        var format: CMAudioFormatDescription?
        var framePtr = av_frame_alloc()
        defer {
            if ctx != nil { avcodec_free_context(&ctx) }
            swr_free(&swr)
            av_frame_free(&framePtr)
        }
        guard let frame = framePtr else { return }
        var gen = locked { _generation }

        while !abort.isSet {
            let wanted = aIndex
            if wanted != current {
                if ctx != nil { avcodec_free_context(&ctx) }
                swr_free(&swr)
                current = wanted
                if let st = stream(wanted) { ctx = openCodec(st, hardware: false, hw: &noHw) }
            }
            let g = locked { _generation }
            if g != gen { gen = g; if let ctx { avcodec_flush_buffers(ctx) } }
            guard let pkt = aq.pop() else { if aq.isDrained { maybeStartClock(force: true) }; continue }
            var p: UnsafeMutablePointer<AVPacket>? = pkt
            defer { av_packet_free(&p) }
            guard pkt.pointee.stream_index == current, let actx = ctx, let st = stream(current) else { continue }
            guard avcodec_send_packet(actx, pkt) >= 0 else { continue }
            while !abort.isSet, avcodec_receive_frame(actx, frame) >= 0 {
                defer { av_frame_unref(frame) }
                let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
                guard let t = seconds(pts, st) else { continue }
                if let d = locked({ _dropBefore }), t < d - 0.05 { continue }
                enqueueAudio(frame, at: t, swr: &swr, format: &format)
            }
        }
    }

    private func enqueueAudio(_ frame: UnsafeMutablePointer<AVFrame>, at t: Double, swr: inout OpaquePointer?, format: inout CMAudioFormatDescription?) {
        if swr == nil {
            var outLayout = AVChannelLayout()
            av_channel_layout_default(&outLayout, 2)
            var s: OpaquePointer?
            let r = swr_alloc_set_opts2(&s, &outLayout, AV_SAMPLE_FMT_FLT, outRate,
                                        &frame.pointee.ch_layout, AVSampleFormat(rawValue: frame.pointee.format), frame.pointee.sample_rate, 0, nil)
            av_channel_layout_uninit(&outLayout)
            guard r >= 0, s != nil, swr_init(s) >= 0 else { swr_free(&s); return }
            swr = s
        }
        guard let swr else { return }
        let maxOut = swr_get_out_samples(swr, frame.pointee.nb_samples)
        guard maxOut > 0 else { return }
        let bytesPerFrame = 8 // 2 channels × Float32
        var data = Data(count: Int(maxOut) * bytesPerFrame)
        let produced: Int32 = data.withUnsafeMutableBytes { raw in
            var out: UnsafeMutablePointer<UInt8>? = raw.baseAddress?.assumingMemoryBound(to: UInt8.self)
            let input = UnsafeRawPointer(frame.pointee.extended_data).assumingMemoryBound(to: UnsafePointer<UInt8>?.self)
            return swr_convert(swr, &out, maxOut, input, frame.pointee.nb_samples)
        }
        guard produced > 0 else { return }
        data.count = Int(produced) * bytesPerFrame

        if format == nil {
            var asbd = AudioStreamBasicDescription(mSampleRate: Float64(outRate), mFormatID: kAudioFormatLinearPCM,
                                                   mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                   mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
                                                   mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
            var fd: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                           magicCookie: nil, extensions: nil, formatDescriptionOut: &fd)
            format = fd
        }
        guard let format else { return }

        var block: CMBlockBuffer?
        let len = data.count
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: len, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: len, flags: 0, blockBufferOut: &block)
        guard let block else { return }
        _ = data.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: len) }

        var sb: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: outRate),
                                        presentationTimeStamp: CMTime(seconds: t, preferredTimescale: outRate), decodeTimeStamp: .invalid)
        var size = 8
        CMSampleBufferCreate(allocator: nil, dataBuffer: block, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: format, sampleCount: CMItemCount(produced), sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                             sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sb)
        guard let sb, let audio else { return }
        while !audio.isReadyForMoreMediaData && !abort.isSet {
            if !clockStarted { maybeStartClock(force: true) }
            Thread.sleep(forTimeInterval: 0.005)
        }
        if abort.isSet { return }
        if audio.status == .failed { audio.flush() }
        audio.enqueue(sb)
        locked {
            _lastAudio = t + Double(produced) / Double(outRate)
            if _firstAudio == nil { _firstAudio = t }
        }
        maybeStartClock(force: false)
    }

    // MARK: clock

    /// Starts the shared clock once there's a little picture and sound queued, so they begin together.
    private func maybeStartClock(force: Bool) {
        guard let sync = synchronizer else { return }
        let go: (Double, Float)? = locked {
            guard !_clockStarted else { return nil }
            let haveV = vIndex < 0 || _firstVideo != nil, haveA = aIndex < 0 || _firstAudio != nil
            let waited = Date().timeIntervalSince(_startWait)
            let any = _firstVideo != nil || _firstAudio != nil
            guard any, force || (haveV && haveA) || waited > 3 else { return nil }
            // Start where both have something (or the earliest, when forced), with a little queued.
            let both = [_firstVideo, _firstAudio].compactMap { $0 }
            let startAt = force ? (both.min() ?? 0) : (both.max() ?? 0)
            let lead = max(vIndex < 0 ? 0 : _lastVideo, aIndex < 0 ? 0 : _lastAudio) - startAt
            if !force && lead < (live ? 0.4 : 0.2) && waited < 2 { return nil }
            _clockStarted = true
            _buffering = false
            _dropBefore = nil
            return (startAt, _paused ? 0 : _rate)
        }
        guard let go else { return }
        sync.setRate(go.1, time: CMTime(seconds: go.0, preferredTimescale: 90000))
    }
}
#else
import UIKit
/// The Apple TV app doesn't include the RiggyIPTV engine yet; this stand-in is never used there.
@MainActor
final class RiggyEngine {
    enum State: Equatable { case idle, opening, playing, ended, failed(String) }
    struct Track: Equatable { let id: Int; let name: String; let selected: Bool }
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
    var audioTracks: [Track] { [] }
    var subtitleTracks: [Track] { [] }
    func selectAudio(id: Int) {}
    func selectSubtitle(id: Int?) {}
}
#endif
