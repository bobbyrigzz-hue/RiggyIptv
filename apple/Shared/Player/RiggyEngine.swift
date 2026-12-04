#if os(iOS)
import Foundation
import UIKit
import AVFoundation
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
        session?.cancel()
        synchronizer.rate = 0
        view.displayLayer.flushAndRemoveImage()
        audioRenderer.flush()
        paused = false
        let s = Session(url: url.absoluteString, userAgent: userAgent, referrer: referrer, live: live,
                        layer: view.displayLayer, audio: audioRenderer, synchronizer: synchronizer)
        s.rate = wantedRate
        session = s
        s.start()
    }

    func stop() {
        session?.cancel()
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

// MARK: - One stream

private let AVERROR_EOF_VALUE: Int32 = -Int32(bitPattern: UInt32(0x45) | UInt32(0x4F) << 8 | UInt32(0x46) << 16 | UInt32(0x20) << 24)
private let AVERROR_EAGAIN_VALUE: Int32 = -EAGAIN
private let NOPTS = Int64(bitPattern: 0x8000000000000000)
private let TIME_BASE: Int64 = 1_000_000

private func ffError(_ code: Int32) -> String {
    var buf = [CChar](repeating: 0, count: 256)
    av_strerror(code, &buf, buf.count)
    return String(cString: buf)
}

/// Lets FFmpeg's blocking network calls notice that the stream was stopped.
private final class AbortFlag {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

private final class Session {
    let url: String
    let userAgent: String
    let referrer: String
    let live: Bool
    private weak var layer: AVSampleBufferDisplayLayer?
    private weak var audio: AVSampleBufferAudioRenderer?
    private weak var synchronizer: AVSampleBufferRenderSynchronizer?

    private let abort = AbortFlag()
    private let lock = NSLock()
    private var thread: Thread?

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
    private var _wantedAudio: Int?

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

    init(url: String, userAgent: String, referrer: String, live: Bool,
         layer: AVSampleBufferDisplayLayer, audio: AVSampleBufferAudioRenderer, synchronizer: AVSampleBufferRenderSynchronizer) {
        self.url = url
        self.userAgent = userAgent
        self.referrer = referrer
        self.live = live
        self.layer = layer
        self.audio = audio
        self.synchronizer = synchronizer
    }

    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    func start() {
        let t = Thread { [self] in self.run() }
        t.name = "RiggyEngine"
        t.qualityOfService = .userInitiated
        thread = t
        t.start()
    }

    func cancel() { abort.set() }

    func setPaused(_ p: Bool) {
        let started = locked { _paused = p; return _clockStarted }
        guard started, let sync = synchronizer else { return }
        sync.rate = p ? 0 : rate
    }

    func seek(toMs ms: Int) { locked { _seekToMs = ms } }
    func selectAudio(stream: Int) { locked { _wantedAudio = stream } }

    private func setState(_ s: RiggyEngine.State) { locked { _state = s } }

    // MARK: reading thread

    private var fmt: UnsafeMutablePointer<AVFormatContext>?
    private var vctx: UnsafeMutablePointer<AVCodecContext>?
    private var actx: UnsafeMutablePointer<AVCodecContext>?
    private var hwDevice: UnsafeMutablePointer<AVBufferRef>?
    private var swr: OpaquePointer?
    private var sws: UnsafeMutablePointer<SwsContext>?
    private var pool: CVPixelBufferPool?
    private var poolSize = (0, 0)
    private var vIndex: Int32 = -1
    private var aIndex: Int32 = -1
    /// Seconds subtracted from every timestamp so the clock starts near zero (live) or at the film's start.
    private var base: Double?
    private var firstVideoPts: Double?
    private var firstAudioPts: Double?
    private var openedAt = Date()
    /// After a seek, frames before this time are decoded but not shown.
    private var dropBefore: Double?
    private var audioFormat: CMAudioFormatDescription?
    private let outRate: Int32 = 48000

    private func run() {
        defer { cleanup() }
        guard openInput() else { return }
        openDecoders()
        if vIndex < 0 && aIndex < 0 { setState(.failed("No picture or sound in this stream")); return }
        setState(.playing)

        guard let pkt = av_packet_alloc() else { return }
        defer { var p: UnsafeMutablePointer<AVPacket>? = pkt; av_packet_free(&p) }
        var framePtr = av_frame_alloc()
        defer { av_frame_free(&framePtr) }
        guard let frame = framePtr else { return }

        var endOfInput = false
        while !abort.isSet {
            handleRequests()

            if endOfInput {
                if live { setState(.failed("The stream ended")); return }
                // Let what's queued play out, then report the end.
                guard clockStarted, let sync = synchronizer else { setState(.ended); return }
                if sync.currentTime().seconds >= max(lastVideoQueued, lastAudioQueued) - 0.15 { setState(.ended); return }
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }

            if waitIfFarAhead() { continue }

            let r = av_read_frame(fmt, pkt)
            if r == AVERROR_EAGAIN_VALUE { Thread.sleep(forTimeInterval: 0.01); continue }
            if r < 0 {
                if abort.isSet { return }
                if r == AVERROR_EOF_VALUE || avio_feof(fmt?.pointee.pb) != 0 {
                    flushDecoders(frame)
                    endOfInput = true
                    continue
                }
                setState(.failed(ffError(r)))
                return
            }
            if pkt.pointee.stream_index == vIndex, let vctx {
                if avcodec_send_packet(vctx, pkt) >= 0 { drainVideo(vctx, frame) }
            } else if pkt.pointee.stream_index == aIndex, let actx {
                if avcodec_send_packet(actx, pkt) >= 0 { drainAudio(actx, frame) }
            }
            av_packet_unref(pkt)
            maybeStartClock(force: false)
        }
    }

    private func openInput() -> Bool {
        fmt = avformat_alloc_context()
        guard let fmt else { setState(.failed("Out of memory")); return false }
        let opaque = Unmanaged.passUnretained(abort).toOpaque()
        fmt.pointee.interrupt_callback = AVIOInterruptCB(callback: { p in
            guard let p else { return 0 }
            return Unmanaged<AbortFlag>.fromOpaque(p).takeUnretainedValue().isSet ? 1 : 0
        }, opaque: opaque)
        fmt.pointee.probesize = live ? 2_000_000 : 5_000_000
        fmt.pointee.max_analyze_duration = live ? 3_000_000 : 5_000_000

        var opts: OpaquePointer?
        av_dict_set(&opts, "user_agent", userAgent, 0)
        if !referrer.isEmpty { av_dict_set(&opts, "referer", referrer, 0) }
        av_dict_set(&opts, "icy", "0", 0)
        av_dict_set(&opts, "reconnect", "1", 0)
        av_dict_set(&opts, "reconnect_on_network_error", "1", 0)
        av_dict_set(&opts, "reconnect_delay_max", "4", 0)
        if live { av_dict_set(&opts, "reconnect_streamed", "1", 0) }
        av_dict_set(&opts, "rw_timeout", "15000000", 0)
        av_dict_set(&opts, "seekable", live ? "0" : "-1", 0)
        defer { av_dict_free(&opts) }

        var ctx: UnsafeMutablePointer<AVFormatContext>? = fmt
        let r = avformat_open_input(&ctx, url, nil, &opts)
        self.fmt = ctx
        if r < 0 {
            if !abort.isSet { setState(.failed(ffError(r))) }
            return false
        }
        if avformat_find_stream_info(ctx, nil) < 0 && abort.isSet { return false }
        if let ctx, ctx.pointee.duration > 0, !live {
            locked { _durationMs = Int(ctx.pointee.duration / 1000) }
        }
        if let ctx, ctx.pointee.start_time != NOPTS, !live {
            base = Double(ctx.pointee.start_time) / Double(TIME_BASE)
        }
        return true
    }

    private func stream(_ i: Int32) -> UnsafeMutablePointer<AVStream>? {
        guard let fmt, i >= 0, i < Int32(fmt.pointee.nb_streams) else { return nil }
        return fmt.pointee.streams[Int(i)]
    }

    private func openDecoders() {
        guard let fmt else { return }
        vIndex = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, nil, 0)
        if vIndex >= 0, let st = stream(vIndex) {
            vctx = openCodec(st, hardware: true)
            if vctx == nil { vIndex = -1 }
            let w = Int(st.pointee.codecpar.pointee.width), h = Int(st.pointee.codecpar.pointee.height)
            if w > 0 && h > 0 { locked { _videoSize = CGSize(width: w, height: h) } }
        }
        aIndex = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, vIndex, nil, 0)
        if aIndex >= 0, let st = stream(aIndex) {
            actx = openCodec(st, hardware: false)
            if actx == nil { aIndex = -1 }
        }
        refreshAudioTracks()
    }

    private func openCodec(_ st: UnsafeMutablePointer<AVStream>, hardware: Bool) -> UnsafeMutablePointer<AVCodecContext>? {
        guard let par = st.pointee.codecpar, let codec = avcodec_find_decoder(par.pointee.codec_id),
              let ctx = avcodec_alloc_context3(codec) else { return nil }
        if avcodec_parameters_to_context(ctx, par) < 0 { var c: UnsafeMutablePointer<AVCodecContext>? = ctx; avcodec_free_context(&c); return nil }
        ctx.pointee.pkt_timebase = st.pointee.time_base
        ctx.pointee.thread_count = 0
        if hardware {
            // The phone's hardware decoder for H.264 / HEVC (8 and 10-bit). FFmpeg falls back to its own
            // decoder by itself when the hardware can't handle a stream (MPEG-2, for example).
            if hwDevice == nil {
                var dev: UnsafeMutablePointer<AVBufferRef>?
                if av_hwdevice_ctx_create(&dev, AV_HWDEVICE_TYPE_VIDEOTOOLBOX, nil, nil, 0) >= 0 { hwDevice = dev }
            }
            if let hwDevice { ctx.pointee.hw_device_ctx = av_buffer_ref(hwDevice) }
        }
        if avcodec_open2(ctx, codec, nil) < 0 {
            var c: UnsafeMutablePointer<AVCodecContext>? = ctx
            avcodec_free_context(&c)
            return nil
        }
        return ctx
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
        let (seek, wantAudio) = locked { () -> (Int?, Int?) in
            let s = _seekToMs, a = _wantedAudio
            _seekToMs = nil; _wantedAudio = nil
            return (s, a)
        }
        if let a = wantAudio, Int32(a) != aIndex, let st = stream(Int32(a)) {
            if actx != nil { avcodec_free_context(&actx) }
            actx = openCodec(st, hardware: false)
            aIndex = actx == nil ? -1 : Int32(a)
            swr_free(&swr)
            audioFormat = nil
            refreshAudioTracks()
            // Restart from here so the new language plays straight away.
            if !live, let sync = synchronizer {
                let now = sync.currentTime().seconds
                performSeek(toSeconds: now)
            }
        }
        if let ms = seek, !live { performSeek(toSeconds: Double(ms) / 1000) }
    }

    private func performSeek(toSeconds target: Double) {
        guard let fmt else { return }
        let b = base ?? 0
        let ts = Int64((target + b) * Double(TIME_BASE))
        av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD)
        if let vctx { avcodec_flush_buffers(vctx) }
        if let actx { avcodec_flush_buffers(actx) }
        locked { _clockStarted = false; _buffering = true }
        firstVideoPts = nil
        firstAudioPts = nil
        dropBefore = target
        openedAt = Date()
        synchronizer?.rate = 0
        layer?.flush()
        audio?.flush()
        lastVideoQueued = 0
        lastAudioQueued = 0
    }

    /// Keeps decoding about two seconds ahead of what's on screen.
    private func waitIfFarAhead() -> Bool {
        guard clockStarted, let sync = synchronizer else { return false }
        let now = sync.currentTime().seconds
        let ahead = max(lastVideoQueued, lastAudioQueued) - now
        if ahead > 2.0 && (vIndex < 0 || lastVideoQueued - now > 0.5) && (aIndex < 0 || lastAudioQueued - now > 0.5) {
            Thread.sleep(forTimeInterval: 0.02)
            return true
        }
        return false
    }
    private var lastVideoQueued: Double = 0
    private var lastAudioQueued: Double = 0

    private func time(_ pts: Int64, _ st: UnsafeMutablePointer<AVStream>) -> Double? {
        guard pts != NOPTS else { return nil }
        let tb = st.pointee.time_base
        let t = Double(pts) * Double(tb.num) / Double(tb.den)
        if base == nil { base = t }
        return t - (base ?? 0)
    }

    // MARK: video

    private func drainVideo(_ ctx: UnsafeMutablePointer<AVCodecContext>, _ frame: UnsafeMutablePointer<AVFrame>) {
        while !abort.isSet {
            let r = avcodec_receive_frame(ctx, frame)
            if r < 0 { return }
            defer { av_frame_unref(frame) }
            guard let st = stream(vIndex) else { continue }
            let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
            guard let t = time(pts, st) else { continue }
            if let d = dropBefore, t < d - 0.05 { continue }
            guard let pb = pixelBuffer(frame) else { continue }
            enqueueVideo(pb, at: t)
        }
    }

    private func pixelBuffer(_ frame: UnsafeMutablePointer<AVFrame>) -> CVPixelBuffer? {
        if frame.pointee.format == AV_PIX_FMT_VIDEOTOOLBOX.rawValue, let p = frame.pointee.data.3 {
            return Unmanaged<CVPixelBuffer>.fromOpaque(UnsafeRawPointer(p)).takeUnretainedValue()
        }
        // Software-decoded picture: convert to the layout Apple's renderer takes.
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
            Thread.sleep(forTimeInterval: 0.005)
        }
        if abort.isSet { return }
        if layer.status == .failed { layer.flush() }
        layer.enqueue(sb)
        lastVideoQueued = t
        if firstVideoPts == nil { firstVideoPts = t }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        locked {
            _sawVideo = true
            if _videoSize.width != CGFloat(w) || _videoSize.height != CGFloat(h) { _videoSize = CGSize(width: w, height: h) }
        }
    }

    // MARK: audio

    private func drainAudio(_ ctx: UnsafeMutablePointer<AVCodecContext>, _ frame: UnsafeMutablePointer<AVFrame>) {
        while !abort.isSet {
            let r = avcodec_receive_frame(ctx, frame)
            if r < 0 { return }
            defer { av_frame_unref(frame) }
            guard let st = stream(aIndex) else { continue }
            let pts = frame.pointee.best_effort_timestamp != NOPTS ? frame.pointee.best_effort_timestamp : frame.pointee.pts
            guard let t = time(pts, st) else { continue }
            if let d = dropBefore, t < d - 0.05 { continue }
            enqueueAudio(frame, at: t)
        }
    }

    private func enqueueAudio(_ frame: UnsafeMutablePointer<AVFrame>, at t: Double) {
        if swr == nil {
            var outLayout = AVChannelLayout()
            av_channel_layout_default(&outLayout, 2)
            var s: OpaquePointer?
            let r = swr_alloc_set_opts2(&s, &outLayout, AV_SAMPLE_FMT_FLT, outRate,
                                        &frame.pointee.ch_layout, AVSampleFormat(rawValue: frame.pointee.format), frame.pointee.sample_rate, 0, nil)
            av_channel_layout_uninit(&outLayout)
            guard r >= 0, let s, swr_init(s) >= 0 else { var x = s; swr_free(&x); return }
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

        if audioFormat == nil {
            var asbd = AudioStreamBasicDescription(mSampleRate: Float64(outRate), mFormatID: kAudioFormatLinearPCM,
                                                   mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                   mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
                                                   mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
            var fd: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                           magicCookie: nil, extensions: nil, formatDescriptionOut: &fd)
            audioFormat = fd
        }
        guard let audioFormat else { return }

        var block: CMBlockBuffer?
        let len = data.count
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: len, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: len, flags: 0, blockBufferOut: &block)
        guard let block else { return }
        _ = data.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: len) }

        var sb: CMSampleBuffer?
        let frames = CMItemCount(produced)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: outRate),
                                        presentationTimeStamp: CMTime(seconds: t, preferredTimescale: outRate), decodeTimeStamp: .invalid)
        var size = 8
        CMSampleBufferCreate(allocator: nil, dataBuffer: block, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: audioFormat, sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                             sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sb)
        guard let sb, let audio else { return }
        while !audio.isReadyForMoreMediaData && !abort.isSet { Thread.sleep(forTimeInterval: 0.005) }
        if abort.isSet { return }
        if audio.status == .failed { audio.flush() }
        audio.enqueue(sb)
        lastAudioQueued = t + Double(produced) / Double(outRate)
        if firstAudioPts == nil { firstAudioPts = t }
    }

    // MARK: clock

    /// Starts the shared clock once there is something to show and hear, so picture and sound begin together.
    private func maybeStartClock(force: Bool) {
        guard !clockStarted, let sync = synchronizer else { return }
        let haveVideo = vIndex < 0 || firstVideoPts != nil
        let haveAudio = aIndex < 0 || firstAudioPts != nil
        let waited = Date().timeIntervalSince(openedAt)
        guard force || (haveVideo && haveAudio) || (waited > 4 && (firstVideoPts != nil || firstAudioPts != nil)) else { return }
        // Give the queue a moment of data before starting (smoother start on live streams).
        let lead = max(lastVideoQueued, lastAudioQueued)
        let startAt = [firstVideoPts, firstAudioPts].compactMap { $0 }.min() ?? 0
        if !force && lead - startAt < (live ? 0.6 : 0.3) && waited < 4 { return }
        let (p, r) = locked { () -> (Bool, Float) in _clockStarted = true; _buffering = false; return (_paused, _rate) }
        dropBefore = nil
        sync.setRate(p ? 0 : r, time: CMTime(seconds: startAt, preferredTimescale: 90000))
    }

    private func flushDecoders(_ frame: UnsafeMutablePointer<AVFrame>) {
        if let vctx { avcodec_send_packet(vctx, nil); drainVideo(vctx, frame) }
        if let actx { avcodec_send_packet(actx, nil); drainAudio(actx, frame) }
        maybeStartClock(force: true)
    }

    private func cleanup() {
        if vctx != nil { avcodec_free_context(&vctx) }
        if actx != nil { avcodec_free_context(&actx) }
        if hwDevice != nil { av_buffer_unref(&hwDevice) }
        swr_free(&swr)
        if let s = sws { sws_freeContext(s); sws = nil }
        if fmt != nil { avformat_close_input(&fmt) }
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
