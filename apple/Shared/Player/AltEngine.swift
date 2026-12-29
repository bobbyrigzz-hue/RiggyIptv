import UIKit

/// What the player controller needs from the engines other than VLC and Apple's player
/// (mpv, and RiggyIPTV's own engine), so it can drive either the same way.
enum AltState: Equatable { case idle, opening, playing, ended, failed }
struct AltTrack: Equatable { let id: Int; let name: String; let selected: Bool; var language = "", title = "" }

@MainActor
protocol AltEngine: AnyObject {
    var altState: AltState { get }
    var lastError: String { get }
    var recentLog: [String] { get }
    var isPaused: Bool { get }
    var isBuffering: Bool { get }
    var isPlaying: Bool { get }
    var timeMs: Int { get }
    var durationMs: Int { get }
    var hasVideo: Bool { get }
    var videoSize: CGSize { get }
    var rate: Float { get set }
    var altAudio: [AltTrack] { get }
    var altSubs: [AltTrack] { get }
    func open(_ url: URL, userAgent: String, referrer: String, live: Bool)
    func stop()
    func play()
    func pause()
    func seek(toMs ms: Int)
    func setBackgrounded(_ b: Bool)
    func selectAudio(id: Int)
    func selectSubtitle(id: Int?)
    func pump()
}

extension MpvPlayer: AltEngine {
    var altState: AltState {
        switch state {
        case .idle: return .idle
        case .opening: return .opening
        case .playing: return .playing
        case .ended: return .ended
        case .failed: return .failed
        }
    }
    var altAudio: [AltTrack] { audioTracks.map { AltTrack(id: $0.id, name: $0.name, selected: $0.selected) } }
    var altSubs: [AltTrack] { subtitleTracks.map { AltTrack(id: $0.id, name: $0.name, selected: $0.selected) } }
}

extension RiggyEngine: AltEngine {
    var altState: AltState {
        switch state {
        case .idle: return .idle
        case .opening: return .opening
        case .playing: return .playing
        case .ended: return .ended
        case .failed: return .failed
        }
    }
    var recentLog: [String] { [] }
    var altAudio: [AltTrack] { audioTracks.map { AltTrack(id: $0.id, name: $0.name, selected: $0.selected, language: $0.language, title: $0.title) } }
    var altSubs: [AltTrack] { subtitleTracks.map { AltTrack(id: $0.id, name: $0.name, selected: $0.selected, language: $0.language, title: $0.title) } }
    func pump() {}
}
