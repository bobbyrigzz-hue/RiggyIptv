import Foundation

/// What is being played, in words: for those who like to know, and for finding out why something doesn't play well.
/// Kinds of picture and sound come as FFmpeg calls them.
enum Details {
    static func called(_ codec: String) -> String {
        switch codec {
        case "": return ""
        case "h264": return "H.264"
        case "hevc": return "HEVC"
        case "mpeg2video": return "MPEG-2"
        case "mpeg1video": return "MPEG-1"
        case "mpeg4": return "MPEG-4"
        case "av1", "vp8", "vp9", "vc1", "aac", "flac", "alac": return codec.uppercased()
        case "aac_latm": return "AAC"
        case "ac3": return "Dolby Digital"
        case "eac3": return "Dolby Digital Plus"
        case "ac4": return "Dolby AC-4"
        case "truehd": return "Dolby TrueHD"
        case "dts": return "DTS"
        case "mp1", "mp2": return "MPEG sound"
        case "mp3": return "MP3"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        default: return codec.hasPrefix("pcm") ? "PCM" : codec.uppercased()
        }
    }

    /// "1920 × 1080, 50 pictures a second, H.264"
    static func picture(width: Int, height: Int, interlaced: Bool, perSecond: Double, codec: String) -> String {
        var out: [String] = []
        if width > 0 { out.append("\(width) × \(height)" + (interlaced ? " interlaced" : "")) }
        if perSecond > 1 { out.append("\(Int(perSecond.rounded())) pictures a second") }
        if !codec.isEmpty { out.append(called(codec)) }
        return out.joined(separator: ", ")
    }

    /// "Dolby Digital 5.1, 48 kHz"
    static func sound(codec: String, channels: Int, hz: Int) -> String {
        let kind = [1: "mono", 2: "stereo", 6: "5.1", 8: "7.1"][channels] ?? ""
        let rate = hz > 0 ? (hz % 1000 == 0 ? "\(hz / 1000) kHz" : String(format: "%.1f kHz", Double(hz) / 1000)) : ""
        return [[called(codec), kind].filter { !$0.isEmpty }.joined(separator: " "), rate].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func megabits(bytes: Int, seconds: Double) -> String {
        guard seconds > 0, bytes >= 0 else { return "" }
        let m = Double(bytes) * 8 / seconds / 1_000_000
        if m < 0.05 { return "nothing just now" }
        return m < 9.95 ? String(format: "%.1f Mbit/s", m) : "\(Int(m.rounded())) Mbit/s"
    }

    private static func whole(_ bits: Double) -> String { bits < 9.95e6 ? String(format: "%.1f", bits / 1e6) : "\(Int((bits / 1e6).rounded()))" }
    /// "14 of the 26 Mbit/s it needs", for one that comes in too slowly.
    static func tooSlow(comes: Double, needs: Double) -> String {
        guard needs > 0, comes >= 0, needs.isFinite, comes.isFinite else { return "" }
        return "\(whole(min(comes, needs))) of the \(whole(needs)) Mbit/s it needs"
    }

    /// "12 pieces of sound, 1 picture"
    static func damaged(sound: Int, pictures: Int) -> String {
        [sound > 0 ? "\(sound) \(sound == 1 ? "piece" : "pieces") of sound" : "", pictures > 0 ? "\(pictures) \(pictures == 1 ? "picture" : "pictures")" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "4 dB louder"
    static func evened(_ factor: Float) -> String {
        guard factor > 0, factor.isFinite else { return "as it is" }
        let db = Int((20 * log10(Double(factor))).rounded())
        return db == 0 ? "as it is" : db > 0 ? "\(db) dB louder" : "\(-db) dB quieter"
    }

    /// How it's packed, from FFmpeg's name for that.
    static func sentAs(_ format: String) -> String {
        let f = format.split(separator: ",").map(String.init)
        if f.contains("hls") { return "HLS, in short parts" }
        if f.contains("mpegts") { return "MPEG-TS" }
        if f.contains("matroska") { return "MKV" }
        if f.contains("mp4") { return "MP4" }
        return f.first.map { $0.uppercased() } ?? ""
    }
}
