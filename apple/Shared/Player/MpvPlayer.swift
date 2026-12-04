#if os(iOS)
import Foundation
import UIKit
import Libmpv

/// The layer mpv draws into (Vulkan through MoltenVK, on Metal).
final class MpvMetalLayer: CAMetalLayer {
    // MoltenVK sometimes sets the drawable to 1x1 to finish a frame; ignoring that avoids flicker.
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if Int(newValue.width) > 1 && Int(newValue.height) > 1 { super.drawableSize = newValue } }
    }
}

final class MpvVideoView: UIView {
    override class var layerClass: AnyClass { MpvMetalLayer.self }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        layer.contentsScale = UIScreen.main.nativeScale
        (layer as? CAMetalLayer)?.framebufferOnly = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Turning the phone changes the view's size; the Metal surface has to follow it, or mpv keeps
    /// drawing at the old shape until something else makes it redraw.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let l = layer as? CAMetalLayer, bounds.width > 1, bounds.height > 1 else { return }
        let scale = window?.screen.nativeScale ?? UIScreen.main.nativeScale
        l.contentsScale = scale
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if l.drawableSize != size { l.drawableSize = size; onResize?() }
    }
    var onResize: (() -> Void)?
}

/// A small wrapper round libmpv (the engine behind mpv, IINA and Infuse-style players).
/// It plays the formats IPTV providers use, including HEVC / UHD / 10-bit, and swaps streams
/// in place, so switching channels never has two connections open from one player.
/// Everything here runs on the main thread; events are read on each tick of the player controller.
@MainActor
final class MpvPlayer {
    enum State { case idle, opening, playing, ended, failed }

    let view = MpvVideoView()
    private var mpv: OpaquePointer?
    private(set) var state: State = .idle
    private(set) var lastError = ""
    /// mpv's last few warnings and errors, shown on the error screen.
    private(set) var recentLog: [String] = []
    private var backgrounded = false

    init() {
        guard let h = mpv_create() else { return }
        mpv = h
        var layer: CAMetalLayer = view.layer as! CAMetalLayer
        mpv_set_option(h, "wid", MPV_FORMAT_INT64, &layer)
        set("vo", "gpu-next")
        set("gpu-api", "vulkan")
        set("gpu-context", "moltenvk")
        set("hwdec", "videotoolbox")
        set("video-rotate", "no")
        set("keep-open", "no")
        set("idle", "yes")
        set("network-timeout", "10")
        set("cache", "yes")
        set("demuxer-max-bytes", "64MiB")
        set("demuxer-max-back-bytes", "16MiB")
        set("sid", "no")
        set("audio-display", "no")
        set("input-default-bindings", "no")
        set("terminal", "no")
        mpv_request_log_messages(h, "warn")
        view.onResize = { [weak self] in self?.scheduleResize() }
        mpv_initialize(h)
    }

    deinit {
        if let h = mpv { mpv_terminate_destroy(h) }
    }

    private func set(_ name: String, _ value: String) {
        guard let mpv else { return }
        mpv_set_option_string(mpv, name, value)
    }
    private func setProp(_ name: String, _ value: String) {
        guard let mpv else { return }
        mpv_set_property_string(mpv, name, value)
    }
    private func command(_ args: [String]) {
        guard let mpv else { return }
        var cargs: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) }
        cargs.append(nil)
        defer { for p in cargs where p != nil { free(UnsafeMutablePointer(mutating: p)) } }
        mpv_command(mpv, &cargs)
    }
    private func double(_ name: String) -> Double {
        guard let mpv else { return 0 }
        var v = Double()
        return mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &v) >= 0 ? v : 0
    }
    private func int(_ name: String) -> Int {
        guard let mpv else { return 0 }
        var v = Int64()
        return mpv_get_property(mpv, name, MPV_FORMAT_INT64, &v) >= 0 ? Int(v) : 0
    }
    private func flag(_ name: String) -> Bool {
        guard let mpv else { return false }
        var v = Int32()
        return mpv_get_property(mpv, name, MPV_FORMAT_FLAG, &v) >= 0 && v != 0
    }
    private func string(_ name: String) -> String {
        guard let mpv, let c = mpv_get_property_string(mpv, name) else { return "" }
        defer { mpv_free(c) }
        return String(cString: c)
    }

    // MARK: playback

    /// Opens an address, replacing whatever was playing.
    func open(_ url: URL, userAgent: String, referrer: String, live: Bool) {
        setProp("user-agent", userAgent)
        setProp("referrer", referrer)
        setProp("cache-secs", live ? "10" : "30")
        setProp("pause", "no")
        // Subtitles start off on every video; viewers turn them on from the player menu.
        setProp("sid", "no")
        if backgrounded { setProp("vid", "no") }
        state = .opening
        lastError = ""
        command(["loadfile", url.absoluteString, "replace"])
    }

    func stop() {
        guard state != .idle else { return }
        command(["stop"])
        state = .idle
    }

    /// mpv only reads the surface size when its video output starts, so after the phone turns
    /// the video output is restarted (picture only; sound carries on) to draw at the new size.
    private var resizeWork: DispatchWorkItem?
    private func scheduleResize() {
        resizeWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.state == .playing, !self.backgrounded else { return }
            // Setting "no" then "auto" at once is merged into nothing by mpv, so let the video
            // output close first, then bring it back.
            self.setProp("vid", "no")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, !self.backgrounded else { return }
                self.setProp("vid", "auto")
            }
        }
        resizeWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }

    func play() { setProp("pause", "no") }
    func pause() { setProp("pause", "yes") }

    var isPaused: Bool { flag("pause") }
    var isBuffering: Bool { flag("paused-for-cache") || flag("seeking") }
    var isPlaying: Bool { state == .playing && !isPaused && !isBuffering }
    var timeMs: Int { Int(double("time-pos") * 1000) }
    var durationMs: Int { Int(double("duration") * 1000) }
    var hasVideo: Bool { flag("vo-configured") }
    var videoSize: CGSize { CGSize(width: int("dwidth"), height: int("dheight")) }

    var rate: Float {
        get { Float(double("speed")) }
        set { setProp("speed", String(newValue)) }
    }

    func seek(toMs ms: Int) {
        command(["seek", String(Double(ms) / 1000), "absolute"])
    }

    /// The app went to the background: drop the picture (drawing in the background isn't allowed).
    func setBackgrounded(_ b: Bool) {
        backgrounded = b
        setProp("vid", b ? "no" : "auto")
    }

    // MARK: tracks

    struct Track { let id: Int; let name: String; let selected: Bool }

    private func tracks(_ type: String) -> [Track] {
        var out: [Track] = []
        let n = int("track-list/count")
        guard n > 0 else { return out }
        for i in 0..<n where string("track-list/\(i)/type") == type {
            let title = string("track-list/\(i)/title"), lang = string("track-list/\(i)/lang")
            let name = [title, lang.uppercased()].filter { !$0.isEmpty }.joined(separator: " · ")
            out.append(Track(id: int("track-list/\(i)/id"), name: name, selected: flag("track-list/\(i)/selected")))
        }
        return out
    }
    var audioTracks: [Track] { tracks("audio") }
    var subtitleTracks: [Track] { tracks("sub") }
    func selectAudio(id: Int) { setProp("aid", String(id)) }
    func selectSubtitle(id: Int?) { setProp("sid", id.map(String.init) ?? "no") }

    // MARK: events

    /// Reads mpv's events and updates `state`. Called from the controller's tick.
    func pump() {
        guard let mpv else { return }
        while let e = mpv_wait_event(mpv, 0), e.pointee.event_id != MPV_EVENT_NONE {
            switch e.pointee.event_id {
            case MPV_EVENT_START_FILE:
                state = .opening
            case MPV_EVENT_PLAYBACK_RESTART, MPV_EVENT_FILE_LOADED:
                if state == .opening || e.pointee.event_id == MPV_EVENT_PLAYBACK_RESTART { state = .playing }
            case MPV_EVENT_END_FILE:
                guard let d = e.pointee.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee else { break }
                switch d.reason {
                case MPV_END_FILE_REASON_EOF:
                    state = .ended
                case MPV_END_FILE_REASON_ERROR:
                    lastError = String(cString: mpv_error_string(d.error))
                    state = .failed
                default:
                    // STOP / REDIRECT / QUIT: we replaced or stopped the stream ourselves.
                    break
                }
            case MPV_EVENT_LOG_MESSAGE:
                if let m = e.pointee.data?.assumingMemoryBound(to: mpv_event_log_message.self).pointee,
                   let t = m.text, let pre = m.prefix {
                    let line = "\(String(cString: pre)): \(String(cString: t))".trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.isEmpty { recentLog.append(line); if recentLog.count > 6 { recentLog.removeFirst() } }
                }
            default:
                break
            }
        }
    }
}
#else
import UIKit
/// mpv isn't built into the Apple TV app yet; this stand-in is never used there.
@MainActor
final class MpvPlayer {
    enum State { case idle, opening, playing, ended, failed }
    struct Track { let id: Int; let name: String; let selected: Bool }
    let view = UIView()
    let state: State = .idle
    let lastError = ""
    let recentLog: [String] = []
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
    func pump() {}
}
#endif
