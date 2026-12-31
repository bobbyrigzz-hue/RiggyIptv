// Our engine itself, against the pretend provider: engine BASE_URL [part of a name]
// It runs as on the phone, only the screen and the loudspeaker are stand-ins that write down what they get (shim.swift).
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import CFF

nonisolated(unsafe) var fails = 0, only = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
let base = CommandLine.arguments[1]
setvbuf(stdout, nil, _IOLBF, 0)
av_log_set_level(AV_LOG_FATAL)
func check(_ ok: Bool, _ what: String) { print((ok ? "ok    " : "FAIL  ") + what); if !ok { fails += 1 } }
func set(_ q: String) { _ = try? Data(contentsOf: URL(string: base + "/_set?" + q)!) }

/// What would have been seen and heard between two moments.
struct Seen {
    /// `frozen`: the longest time without a picture that came in time; `still`: without any other than the one before, however late.
    var ran = 0.0, stops = 0, silent = 0.0, frozen = 0.0, went = 0.0, still = 0.0
    /// When it was silent, for finding out why.
    var when: [(Double, Double, Double)] = []
    var text: String { String(format: "ran %.1f s, %d stops, %.2f s silent, frozen for at most %.2f s", ran, stops, silent, frozen) }
}
func look(from: Double, to: Double) -> Seen {
    guard let clock = AVSampleBufferRenderSynchronizer.last, let sound = AVSampleBufferAudioRenderer.last, let screen = RiggyVideoViewShown.last else { return Seen() }
    let s = sound.given.sorted { $0.at < $1.at }, v = screen.given.sorted { $0.at < $1.at }
    var out = Seen(), i = 0, k = 0, last = -Double.infinity, shown = -Double.infinity, changed = from
    let comes = screen.given.sorted { $0.came < $1.came }; var c = 0
    let turns = clock.turns + [(to, 0, 0)]
    for n in 0..<(turns.count - 1) {
        let t = turns[n], end = min(to, turns[n + 1].host)
        if t.rate == 0 { if n > 0, turns[n - 1].rate > 0, t.host > from { out.stops += 1 }; continue }
        if n > 0, t.media < turns[n - 1].media { i = 0; k = 0; last = -.infinity }
        var h = max(from, t.host)
        if end <= h { continue }
        out.ran += end - h; out.went += (end - h) * Double(t.rate)
        while h < end {
            let m = t.media + (h - t.host) * Double(t.rate)
            while i < s.count, s[i].at + s[i].lasts <= m { i += 1 }
            if !(i < s.count && s[i].at <= m + 0.0005 && s[i].came <= h + 0.002) { out.silent += 0.005; if let l = out.when.last, h - l.1 < 0.03 { out.when[out.when.count - 1].1 = h } else { out.when.append((h, h, m)) } }
            while k < v.count, v[k].at <= m { if v[k].came <= h + 0.02 { last = v[k].at }; k += 1 }
            if last > -.infinity { out.frozen = max(out.frozen, m - last) }
            // What's on the screen: the latest whose time has come, from the moment it was handed over.
            while c < comes.count, comes[c].came <= h { if comes[c].at <= m, comes[c].at > shown { shown = comes[c].at; changed = h }; c += 1 }
            if last > shown { shown = last; changed = h }
            out.still = max(out.still, h - changed)
            h += 0.005
        }
    }
    return out
}

@MainActor func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
@MainActor func until(_ limit: Double, _ f: () -> Bool) async -> Double? {
    let t = hostNow()
    while hostNow() - t < limit { if f() { return hostNow() - t }; await sleep(0.02) }
    return nil
}
@MainActor func wanted(_ name: String) -> Bool { only.isEmpty || name.contains(only) }

@MainActor func open(_ e: RiggyEngine, _ path: String, live: Bool) {
    AVSampleBufferRenderSynchronizer.last?.fresh(); AVSampleBufferAudioRenderer.last?.fresh(); e.view.displayLayer.fresh(); RiggyVideoViewShown.last = e.view.displayLayer
    e.open(URL(string: path.hasPrefix("file:") ? "file://" + (ProcessInfo.processInfo.environment["MEDIA"] ?? "") + path.dropFirst(7) : base + path)!, userAgent: "RiggyIPTV", referrer: "", live: live)
}
/// Opens something, waits until it plays, and then looks at it for a while.
@MainActor func watch(_ e: RiggyEngine, _ name: String, _ path: String, live: Bool = true, tone: Double = 440, secs: Double = 7, quiet: Double = 0.12, holes: Int = 0, frozen: Double = 0.35, purity: Double = 0.05) async {
    guard wanted(name) else { return }
    SoundTap.shared.listen(true)
    open(e, path, live: live)
    guard let after = await until(20, { e.isPlaying }) else { check(false, "\(name): doesn't begin (\(e.state), \(e.lastError))"); return }
    let from = hostNow(); await sleep(secs)
    let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: tone), f = e.facts; SoundTap.shared.listen(false)
    check(seen.ran > secs - 0.3 && seen.stops == 0 && seen.silent <= quiet && seen.frozen <= frozen, String(format: "%@: begins after %.1f s, %@", name, after, seen.text))
    check(h.holes <= holes && h.top <= 0.981 && h.rest < purity && h.late < 0.1, String(format: "%@: its sound: %.1f s, %d holes, at most %.3f, %.2f %% that isn't the tone, %.2f s too late", name, h.seconds, h.holes, h.top, h.rest * 100, h.late))
    if let f { print("      " + Details.picture(width: f.width, height: f.height, interlaced: f.interlaced, perSecond: f.perSecond, codec: f.picture) + "; " + Details.sound(codec: f.sound, channels: f.channels, hz: f.hz) + "; " + Details.sentAs(f.format) + "; \(f.bytes / 1000) KB; \(String(format: "%.1f", f.inStore)) s in store") } else { check(false, "\(name): no details") }
}

@MainActor func all() async {
    if ProcessInfo.processInfo.environment["DIARY"] != nil { let t = hostNow(); RiggyEngine.diary = { print(String(format: "      %7.2f %@", hostNow() - t, $0)) } }
    set("linger=1&drop=0&livedrop=0&limit=1&hold=0")
    let e = RiggyEngine()
    // Where the film of these channels ends it begins again, and the tone breaks off there: not while it's being listened to.
    func anew() { set("shift=\(Date().timeIntervalSince1970 - 2)") }
    anew()
    await watch(e, "channel", "/live/u/p/1.ts")
    for (id, kind) in [(21, "HEVC"), (22, "HEVC with ten bits"), (23, "MPEG-2 with MP2 sound"), (24, "AC-3"), (25, "E-AC-3"), (26, "surround"), (30, "HE-AAC"), (31, "HE-AAC v2")] {
        await watch(e, kind, "/live/u/p/\(id).ts")
    }
    await watch(e, "late sound", "/live/u/p/27.ts", secs: 12)
    // Where it begins again the tone does too, with a jump that's in the stream.
    await watch(e, "a loop", "/live/u/p/29.ts", secs: 16, quiet: 0.6, holes: 1, purity: 0.2)
    if wanted("four seconds lost") {
        SoundTap.shared.listen(true); open(e, "/live/u/p/28.ts", live: true)
        let after = await until(20) { e.isPlaying }, from = hostNow(), a = e.timeMs; await sleep(12)
        let seen = look(from: from, to: hostNow()), went = Double(e.timeMs - a) / 1000, h = SoundTap.shared.heard(tone: 440); SoundTap.shared.listen(false)
        check(after != nil && abs(went - 16) < 1.2 && seen.silent < 0.7 && seen.stops <= 1 && h.holes == 1, String(format: "four seconds lost: %.1f s went by in 12, %@, %d holes", went, seen.text, h.holes))
    }
    // A network that stands still now and then: it stops, and then goes on from there with nothing lost.
    if wanted("standing still") {
        anew(); set("hold=4.5"); open(e, "/live/u/p/2.ts", live: true); _ = await until(20) { e.isPlaying }
        let from = hostNow(); await sleep(26); let seen = look(from: from, to: hostNow()); set("hold=0")
        check(seen.stops >= 1 && seen.stops <= 4 && seen.silent < 0.5 && seen.frozen < 0.5, "a network standing still now and then: \(seen.text)")
        check(e.state == .playing, "and it still plays")
    }
    if wanted("quick changes") {
        for i in 3...9 { open(e, "/live/u/p/\(i).ts", live: true); await sleep(0.12) }
        let t = await until(20) { e.isPlaying }, from = hostNow(); await sleep(4); let seen = look(from: from, to: hostNow())
        check(t != nil && seen.stops == 0 && seen.silent < 0.15, String(format: "quick changes: plays %.1f s after the last, %@", t ?? -1, seen.text))
    }
    if wanted("drops") {
        anew(); set("livedrop=5"); open(e, "/live/u/p/4.ts", live: true); _ = await until(20) { e.isPlaying }
        let from = hostNow(); await sleep(22); let seen = look(from: from, to: hostNow()); set("livedrop=0")
        check(e.state == .playing && seen.ran > 14, "a channel that drops every five seconds: \(seen.text), \(e.state)")
        check(seen.silent < 0.3 && seen.frozen < 0.6, "and what was seen and heard hardly breaks off")
        if seen.silent > 0.3 { for w in seen.when { print(String(format: "      silent %.2f to %.2f, the clock at %.2f", w.0 - from, w.1 - from, w.2)) }; for t in AVSampleBufferRenderSynchronizer.last?.turns ?? [] { print(String(format: "      turn %.2f: %.2f x %.1f", t.host - from, t.media, t.rate)) }
            var l = 0.0; for g in AVSampleBufferAudioRenderer.last?.given ?? [] { if abs(g.at - l) > 0.03 { print(String(format: "      sound jumps from %.2f to %.2f, given at %.2f", l, g.at, g.came - from)) }; l = g.at + g.lasts } }
    }
    await heavy(e)
    await inPieces(e, anew)
    if wanted("another language on a channel") {
        open(e, "/live/u/p/34.ts", live: true); _ = await until(20) { e.isPlaying }; await sleep(5)
        for (id, tone) in [(1, 660.0), (0, 440)] {
            let tracks = e.audioTracks; e.selectAudio(id: tracks[id].id)
            let from = hostNow(); await sleep(0.4); SoundTap.shared.listen(true); await sleep(2.6); let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: tone); SoundTap.shared.listen(false)
            check(seen.silent < 0.4 && seen.stops == 0 && h.rest < 0.05 && e.audioTracks[id].selected, String(format: "another language on a channel, %@: %@, %.1f %% that isn't its tone", tracks[id].name, seen.text, h.rest * 100))
        }
    }
    // Films
    for ext in ["mkv", "mp4"] {
        await watch(e, "film in HEVC, \(ext)", "/movie/u/p/930.\(ext)", live: false, tone: 770)
        if wanted("film in HEVC, \(ext)") {
            for to in [300, 37, 593, 100] {
                e.seek(toMs: to * 1000); await sleep(0.3)
                let t = await until(12) { !e.isBuffering && e.isPlaying && abs(e.timeMs - to * 1000) < 3_000 }, from = hostNow(); await sleep(2); let seen = look(from: from, to: hostNow())
                check(t != nil && t! < 3 && seen.stops == 0 && seen.still < 0.3, String(format: "film in HEVC, %@: at %d s after %.1f s, %@", ext, to, t ?? -1, seen.text))
            }
            check(e.facts?.byPhone == true && e.facts?.damagedPictures == 0, "film in HEVC, \(ext): nothing came to nothing: \(e.facts?.damagedPictures ?? -1)")
        }
    }
    await watch(e, "MP4 film", "/movie/u/p/100.mp4", live: false, tone: 550)
    await watch(e, "MKV film", "/movie/u/p/101.mkv", live: false, tone: 660)
    if wanted("languages") {
        for (speaks, tone, first) in [("", 440.0, "en"), ("el", 660, "el"), ("fr", 440, "en")] {
            e.speaks = speaks; SoundTap.shared.listen(true); open(e, "/movie/u/p/901.mkv", live: false)
            let t = await until(20) { e.isPlaying }; await sleep(2.5); let h = SoundTap.shared.heard(tone: tone); SoundTap.shared.listen(false)
            check(t != nil && e.audioTracks.first { $0.selected }?.language == first && h.rest < 0.05 && h.holes == 0, "languages, \(speaks.isEmpty ? "as it's sent" : speaks): \(e.audioTracks.map { $0.name + ($0.selected ? "*" : "") }), \(h.rest) that isn't its tone")
        }
        check(e.subtitleTracks.map(\.language) == ["en", "en", "el"] && e.subtitleTracks.map(\.title) == ["", "SDH", ""], "languages of the subtitles: \(e.subtitleTracks.map(\.name))")
        let all = e.subtitleTracks.map { (id: $0.id, language: $0.language, name: $0.title) }
        e.selectSubtitle(id: SubtitleChoice(language: "en", name: "SDH").best(of: all)); await sleep(0.3); check(e.subtitleText.hasPrefix("[a tone]"), "the subtitles that were chosen: \(e.subtitleText)")
        e.selectSubtitle(id: SubtitleChoice(language: "el", name: "Forced").best(of: all)); await sleep(0.3); check(e.subtitleText.hasPrefix("Γειά"), "others in that language: \(e.subtitleText)")
        e.speaks = ""
    }
    if wanted("skips") {
        open(e, "/movie/u/p/101.mkv", live: false); _ = await until(20) { e.isPlaying }
        check(abs(e.durationMs - 900_000) < 5_000 && !e.subtitleTracks.isEmpty, "skips: its length is known (\(e.durationMs)), and its subtitles")
        for to in [300_000, 330_000, 320_000, 600_000, 30_000, 890_000, 5_000] {
            SoundTap.shared.listen(true); e.seek(toMs: to); await sleep(0.05)
            let t = await until(20) { e.isPlaying }, from = hostNow(); await sleep(2.5); let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: 660); SoundTap.shared.listen(false)
            check(t != nil && e.timeMs >= to + 2_000 && e.timeMs < to + 4_000 && seen.silent < 0.15 && seen.stops == 0 && h.holes <= 1, String(format: "skip to %d s: after %.1f s at %d ms, %@", to / 1000, t ?? -1, e.timeMs, seen.text))
        }
        e.pause(); await sleep(0.2); let held = e.timeMs; await sleep(1); check(e.timeMs == held, "pause holds"); e.play(); await sleep(1); check(e.timeMs > held + 700, "and goes on")
        e.rate = 1.5; await sleep(0.3); let a = e.timeMs, t0 = hostNow(); await sleep(4); let quick = Double(e.timeMs - a) / 1000 / (hostNow() - t0); check(abs(quick - 1.5) < 0.05, "one and a half times as fast (\(quick))"); e.rate = 1
    }
    // Skips at any moment, also before it has begun, and one after the other: it always arrives.
    if wanted("skips at any moment") {
        var x: UInt64 = 0x5DEE_CE66_D1CE_4E5B, late: [String] = [], longest = 0.0
        func r(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x % UInt64(n)) }
        for n in 0..<40 {
            let path = ["/movie/u/p/101.mkv", "/movie/u/p/100.mp4", "/movie/u/p/930.mkv", "file:///movie.mkv"][r(4)]; var did = [path], to = 0
            open(e, path, live: false)
            for _ in 0...r(3) { let wait = [0, 0.02, 0.1, 0.3, 0.8, 1.6, 2.6][r(7)]; await sleep(wait); to = (5 + r(560)) * 1000; e.seek(toMs: to); did.append("\(wait): \(to / 1000)") }
            let from = hostNow(), t = await until(15) { e.isPlaying && !e.isBuffering && abs(e.timeMs - to) < 6_000 }; await sleep(0.7)
            longest = max(longest, t ?? 15); if t == nil || !e.isPlaying || abs(e.timeMs - to) > 7_000 { late.append("\(n): \(did.joined(separator: ", ")) → \(e.timeMs) after \(String(format: "%.1f", hostNow() - from)), \(e.state), \(e.isBuffering)") }
        }
        check(late.isEmpty, String(format: "skips at any moment: forty films, the longest took %.1f s \(late)", longest))
    }
    // Somebody was in the middle of it: it begins there, and nothing of its beginning is seen, or heard.
    for (path, name) in [("/movie/u/p/101.mkv", "MKV"), ("/movie/u/p/100.mp4", "MP4"), ("/movie/u/p/930.mkv", "HEVC"), ("file:///movie.mkv", "from the phone"), ("file:///catchup.ts", "a recording"), ("/hls/catchup/film.m3u8", "HLS")] where wanted("a film goes on") {
        for to in [300_000, 510_000] {
            open(e, path, live: false); e.seek(toMs: to); let from = hostNow(); var said: [Int] = []
            let t = await until(20) { said.append(e.timeMs); return e.isPlaying && e.hasVideo }; await sleep(3); let seen = look(from: from, to: hostNow())
            let early = e.view.displayLayer.given.lazy.filter { $0.at < Double(to) / 1000 - 0.2 }.count, ran = AVSampleBufferRenderSynchronizer.last?.turns.contains { $0.rate > 0 && $0.host > from && $0.media < Double(to) / 1000 - 3 } ?? true
            check(t != nil && t! < 5 && early == 0 && !ran && abs(e.timeMs - to - 3_000) < 3_000 && seen.stops == 0 && seen.silent < 0.15 && said.allSatisfy { abs($0 - to) < 3_000 }, String(format: "a film goes on from %d s, %@: after %.1f s, at %d ms, %d pictures from before that, said to be at %d, %@", to / 1000, name, t ?? -1, e.timeMs, early, said.first ?? -1, seen.text))
        }
    }
    if wanted("end") {
        open(e, "/movie/u/p/100.mp4", live: false); _ = await until(20) { e.isPlaying }; e.seek(toMs: 893_000); await sleep(0.1); _ = await until(20) { e.isPlaying }
        let from = hostNow(), t = await until(15) { e.state == .ended }; let seen = look(from: from, to: hostNow())
        check(t != nil && seen.silent < 0.4 && seen.stops == 0, String(format: "the end of a film: over after %.1f s, %@", t ?? -1, seen.text))
    }
    if wanted("dropping film") {
        set("drop=6000000"); open(e, "/movie/u/p/101.mkv", live: false); _ = await until(20) { e.isPlaying }; e.seek(toMs: 450_000); await sleep(0.1); _ = await until(20) { e.isPlaying }
        let from = hostNow(); await sleep(14); let seen = look(from: from, to: hostNow()); set("drop=0")
        check(e.state == .playing && seen.silent < 0.3, "a film whose connection keeps dropping: \(seen.text)")
    }
    // Loud and quiet evened out
    if wanted("even") {
        e.evens = false; e.soundKey = "one"; SoundTap.shared.listen(true, long: true); open(e, "/live/u/p/1.ts", live: true); _ = await until(20) { e.isPlaying }; await sleep(3)
        let sent = SoundTap.shared.loudness(); e.evens = true; await sleep(9); let evened = SoundTap.shared.loudness(), to = sent + min(Evener.most, max(Evener.least, Evener.target - sent))
        check(abs(evened - to) < 1, String(format: "even volume: %.1f LUFS becomes %.1f", sent, evened))
        open(e, "/live/u/p/2.ts", live: true); e.soundKey = "two"; _ = await until(20) { e.isPlaying }; e.soundKey = "one"; open(e, "/live/u/p/1.ts", live: true); _ = await until(20) { e.isPlaying }; await sleep(0.4)
        let again = 20 * log10(Double(e.facts?.louder ?? 1)); check(abs(again - (to - sent)) < 1, String(format: "even volume is remembered: %.1f dB", again))
        let from = hostNow(); await sleep(3); let seen = look(from: from, to: hostNow()); check(seen.silent < 0.12 && seen.stops == 0, "even volume: \(seen.text)")
        e.evens = false; await sleep(6); check(abs(SoundTap.shared.loudness() - sent) < 0.6, "even volume off: as it's sent again"); SoundTap.shared.listen(false)
    }
    // Words and lips
    if wanted("lips") {
        for (path, live) in [("/movie/u/p/101.mkv", false), ("/live/u/p/1.ts", true)] {
            for by in [0.4, -0.25, 2.5, -2.5] {
                e.later = by; SoundTap.shared.listen(true); open(e, path, live: live)
                let t = await until(20) { e.isPlaying }; await sleep(1); let from = hostNow(); await sleep(4)
                let seen = look(from: from, to: hostNow()), f = e.facts, h = SoundTap.shared.heard(tone: live ? 440 : 660); SoundTap.shared.listen(false)
                check(t != nil && abs((f?.meant ?? 0) - (f?.shown ?? 0) - by) < 0.001 && seen.silent < 0.15 && seen.frozen < 0.35 && seen.stops == 0 && h.holes == 0, String(format: "lips, %@, sound %.2f s later: begins after %.1f s, %@", live ? "channel" : "film", by, t ?? -1, seen.text))
            }
            e.later = 0; await sleep(0.5)
            // Moved while it plays: with the card open the picture follows in less than half a second, however much the phone takes
            // ahead, and one that has to wait does so for as long as it's moved.
            e.close = true; await sleep(3); var worst = Seen(), silent = 0.0
            for by in [0.05, 0.3, 0.0, -0.4, 0.0] {
                e.later = by; await sleep(0.95); let from = hostNow(); await sleep(0.7); let seen = look(from: from, to: hostNow())
                silent += seen.silent; worst.stops += seen.stops; worst.frozen = max(worst.frozen, seen.frozen)
            }
            check(silent < 0.05 && worst.frozen < 0.1 && worst.stops == 0, String(format: "lips moved while it plays: a second later %.2f s silent, frozen for at most %.2f s, %d stops", silent, worst.frozen, worst.stops)); e.close = false
            let from = hostNow(); await sleep(3); let seen = look(from: from, to: hostNow()); check(seen.silent < 0.05 && seen.frozen < 0.1 && seen.stops == 0, "and on it goes: \(seen.text)")
        }
    }
    if wanted("a recording from the phone") {
        // As it comes from catch-up: television in a file, and it's to go to any place of it like a film.
        e.stop(); await sleep(0.5)
        AVSampleBufferRenderSynchronizer.last?.fresh(); AVSampleBufferAudioRenderer.last?.fresh(); e.view.displayLayer.fresh(); RiggyVideoViewShown.last = e.view.displayLayer
        e.open(URL(fileURLWithPath: (ProcessInfo.processInfo.environment["MEDIA"] ?? "") + "/catchup.ts"), userAgent: "", referrer: "", live: false)
        let t = await until(20) { e.isPlaying }; await sleep(2); let long = e.durationMs
        check(t != nil && abs(long - 600_000) < 3_000, "a recording from the phone: begins after \(String(format: "%.1f", t ?? -1)) s, \(long / 1000) s long")
        for to in [300_000, 580_000, 12_000] {
            e.seek(toMs: to); let at = await until(15) { e.isPlaying && abs(e.timeMs - to) < 4_000 }; let from = hostNow(); await sleep(3); let seen = look(from: from, to: hostNow())
            check(at != nil && !e.takeSeekFailure() && seen.stops == 0 && seen.silent < 0.1 && seen.frozen < 0.3 && abs(e.timeMs - to - 3_000) < 2_500, "a recording from the phone, at \(to / 1000) s: there after \(String(format: "%.1f", at ?? -1)) s, now at \(e.timeMs / 1000), \(seen.text)")
        }
    }
    if wanted("the report") {
        // A line that's too thin, a channel that comes damaged, and one that's cut off again and again.
        e.stop(); await sleep(1.2)
        for (title, path, how) in [("On a thin line", "/live/u/p/1.ts", "line=0.6"), ("Damaged", "/live/u/p/21.ts", "lose=0.004"), ("Cut off", "/live/u/p/2.ts", "livedrop=4"), ("Not there", "/live/u/p/99.ts", "drop=0")] {
            set(how + "&linger=0.3"); e.title = title; open(e, path, live: true); await sleep(title == "Not there" ? 5 : 24); set("line=0&lose=0&livedrop=0")
        }
        let s = RiggyEngine.story { _ in "18:42:00" }; print(s.split(separator: "\n").map { "      " + $0 }.joined(separator: "\n"))
        check(["On a thin line", "stops:", "goes on after", "Mbit/s it needs", "Damaged", "damaged:", "Cut off", "the connection was lost", "Not there", "fails: Server returned 404", "closed", "open: MPEG-TS; "].allSatisfy(s.contains), "the report says what happened")
        check(!s.contains("//") && !s.contains("/u/p") && !s.contains("127.0.0.1"), "and there's no address in it"); set("linger=1")
    }
    e.stop()
}
/// Channels like those in 4K: many more bytes, their pictures far ahead of their sound, sent in parts that take a while, over a line
/// that's hardly fast enough or not at all, damaged on their way, and on a phone that can't keep up.
@MainActor func heavy(_ e: RiggyEngine) async {
    func plain() { set("parts=0&uneven=0&line=0&lose=0&spoil=0&recount=0&hold=0&livedrop=0") }
    plain()
    // The full title of a test is asked for, not "4K" in all of them.
    await watch(e, "4K", "/live/u/p/32.ts", secs: 10)
    if wanted("4K, large pictures") {
        await watch(e, "4K, large pictures", "/live/u/p/33.ts", secs: 14)
        // There's no phone's decoder here: it's asked for, and then FFmpeg's makes them with more than one hand.
        if let f = e.facts { check(f.width == 3840 && !f.byPhone && f.renewed == 4 && f.damagedPictures == 0, "4K, large pictures: the decoder was asked for \(f.renewed) times, \(f.skipped) left out, \(Int(f.each * 1000)) ms for each") }
    }
    if wanted("4K in parts") {
        for (parts, uneven) in [(8, 2), (5, 3)] {
            set("parts=\(parts)&uneven=\(uneven)&line=3"); open(e, "/live/u/p/32.ts", live: true); let t = await until(25) { e.isPlaying }
            let from = hostNow(); await sleep(70); let seen = look(from: from, to: hostNow()), late = look(from: hostNow() - 25, to: hostNow()); plain()
            check(t != nil && seen.stops <= 5 && seen.silent < 0.1 && seen.frozen < 0.3 && late.stops == 0, String(format: "4K in parts of %d s, up to %d s late: begins after %.1f s, %@; %d stops in the last 25 s", parts, uneven, t ?? -1, seen.text, late.stops))
        }
    }
    if wanted("4K over a thin line") {
        set("line=0.8"); SoundTap.shared.listen(true, long: true); open(e, "/live/u/p/32.ts", live: true); let t = await until(25) { e.isPlaying }
        let from = hostNow(); await sleep(75); let seen = look(from: from, to: hostNow()), says = e.tooSlow, h = SoundTap.shared.heard(tone: 440); SoundTap.shared.listen(false); plain()
        check(t != nil && seen.stops >= 2 && seen.stops <= 6 && seen.silent < 0.1 && seen.frozen < 0.3 && h.holes == 0, String(format: "4K over a line with 0.8 of what it needs: %@, %d holes", seen.text, h.holes))
        check(says.map { abs($0.comes / $0.needs - 0.8) < 0.06 && abs($0.needs - 18.8e6) < 2e6 } == true, "and it says so: \(String(describing: says))")
    }
    // Damaged on its way: one packet in five hundred never comes. What's left of a piece of sound isn't played, or it's a loud beep.
    for (id, kind) in [(24, "AC-3"), (25, "E-AC-3"), (23, "MPEG-2 with MP2 sound"), (3, "AAC")] {
        guard wanted("damaged \(kind)") else { continue }
        set("lose=0.004&shift=\(Date().timeIntervalSince1970 - 2)"); SoundTap.shared.listen(true, long: true); open(e, "/live/u/p/\(id).ts", live: true); _ = await until(25) { e.isPlaying }
        let from = hostNow(); await sleep(14); let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: 440), f = e.facts; SoundTap.shared.listen(false); plain()
        check(h.top < 0.2 && h.holes <= 5 && seen.stops <= 1 && seen.silent < 0.9 && (f?.damagedSound ?? 0) > 1, String(format: "damaged %@: at most %.3f loud, %d holes, %d pieces damaged, %@", kind, h.top, h.holes, f?.damagedSound ?? -1, seen.text))
    }
    // Channels in HEVC, as nearly all in 4K are, with a stand-in for the phone's decoder (phone.swift).
    await watch(e, "4K in HEVC", "/live/u/p/35.ts", secs: 12)
    if wanted("4K in HEVC"), let f = e.facts { check(f.byPhone && f.damagedPictures == 0 && f.skipped == 0 && f.renewed == 0, "4K in HEVC: nothing was damaged or left out: \(f.damagedPictures), \(f.skipped), \(f.renewed)") }
    typealias Apple = VTDecompressionSession
    struct Way { let name: String, manner: Apple.Manner, still: Double, shown: Double, hangs: ClosedRange<Int> }
    // Like the real one, then all the ways in which it could be worse. A key picture that's damaged is waited over once: the next one
    // is taken as it is, and where the decoder can't, the picture stands for that long as well.
    for w in [Way(name: "says so and goes on", manner: .init(mild: true), still: 2.6, shown: 0.6, hangs: 0...0),
              Way(name: "goes on in grey", manner: .init(mild: true, grey: true), still: 4.5, shown: 0.3, hangs: 0...0),
              Way(name: "says so", manner: .init(), still: 4.5, shown: 0.3, hangs: 0...0),
              Way(name: "says nothing about it", manner: .init(lenient: true), still: 2.6, shown: 0.6, hangs: 0...0),
              Way(name: "is gone after it", manner: .init(dies: true), still: 4.5, shown: 0.3, hangs: 0...0),
              Way(name: "doesn't answer any more", manner: .init(silent: true), still: 6.4, shown: 0.4, hangs: 0...0),
              Way(name: "doesn't come back", manner: .init(silent: true, blocks: true, back: false), still: 6.4, shown: 0.4, hangs: 1...1)] {
        let name = "a damaged channel in HEVC, the decoder \(w.name)"
        guard wanted(name) else { continue }
        for (id, how, many) in [(35, "lose", 0.0002), (21, "lose", 0.002), (22, "lose", 0.006), (22, "spoil", 0.002), (21, "spoil", 0.004)] where !(w.manner.silent && many == 0.006) {
            // (Nearly every key picture is damaged there: a decoder that doesn't come back from one can't show much.)
            PhoneDecoder.fresh(); Apple.manner = w.manner; let was = Apple.counts; CVPixelBuffer.greyShown = 0
            set("\(how)=\(many)"); SoundTap.shared.listen(true, long: true); open(e, "/live/u/p/\(id).ts", live: true); _ = await until(25) { e.isPlaying }
            let from = hostNow(), a = e.view.displayLayer.given.count; await sleep(30)
            let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: 440), f = e.facts, now = Apple.counts, share = Double(e.view.displayLayer.given.count - a) / 30 / (id == 35 ? 50 : 25); SoundTap.shared.listen(false); plain()
            check(seen.stops == 0 && seen.silent < 0.9 && h.top < 0.3 && seen.still < w.still && share > w.shown && (how == "spoil" && w.hangs.upperBound > 0 || w.hangs.contains(PhoneDecoder.hangs)) && CVPixelBuffer.greyShown == 0 && now.made - was.made <= 2 * (now.broke - was.broke) + 2,
                  String(format: "%@, channel %d, %@ %.4f: %@, the same picture for at most %.2f s, %.0f %% shown, %d decoders, %d broke, %d left behind, %d damaged, %d left out, %d in grey, at most %.3f loud", name, id, how, many, seen.text, seen.still, share * 100, now.made - was.made, now.broke - was.broke, PhoneDecoder.hangs, f?.damagedPictures ?? -1, f?.skipped ?? -1, CVPixelBuffer.greyShown, h.top))
        }
        Apple.manner = .init(); PhoneDecoder.fresh()
    }
    // Put together from pieces: something seems to be missing before every key picture, and nothing is.
    for id in [35, 21] where wanted("a channel in pieces") {
        PhoneDecoder.fresh(); Apple.manner.mild = true; set("recount=1"); SoundTap.shared.listen(true, long: true); open(e, "/live/u/p/\(id).ts", live: true); let t = await until(25) { e.isPlaying }, from = hostNow(); await sleep(16)
        let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: 440), f = e.facts; SoundTap.shared.listen(false); Apple.manner = .init(); plain()
        check(t != nil && t! < 5 && seen.stops == 0 && seen.still < 0.12 && seen.silent < 0.1 && h.holes == 0 && f?.skipped == 0 && f?.damagedPictures == 0, String(format: "a channel in pieces, %d: begins after %.1f s, %@, the same picture for at most %.2f s, %d damaged, %d left out, %d holes, %d pieces of sound damaged", id, t ?? -1, seen.text, seen.still, f?.damagedPictures ?? -1, f?.skipped ?? -1, h.holes, f?.damagedSound ?? -1))
    }
    if wanted("a phone that doesn't know HEVC") {
        Apple.manner.strange = true; open(e, "/live/u/p/21.ts", live: true); let t = await until(25) { e.isPlaying }, from = hostNow(); await sleep(5); let seen = look(from: from, to: hostNow()); Apple.manner = .init()
        check(t != nil && t! < 5 && seen.stops == 0 && seen.still < 0.2 && e.facts?.byPhone == false, String(format: "a phone that doesn't know HEVC: begins after %.1f s, %@, the same picture for at most %.2f s", t ?? -1, seen.text, seen.still))
    }
    if wanted("the decoder is never there") {
        PhoneDecoder.fresh(); Apple.manner.gone = true; open(e, "/live/u/p/35.ts", live: true); let t = await until(25) { e.isPlaying }; await sleep(12)
        let from = hostNow(); await sleep(8); let seen = look(from: from, to: hostNow()); Apple.manner = .init()
        check(t != nil && seen.stops == 0 && seen.still < 0.2 && e.facts?.byPhone == false, String(format: "the decoder is never there: begins after %.1f s, twelve seconds later %@, the same picture for at most %.2f s, %d new decoders", t ?? -1, seen.text, seen.still, e.facts?.renewed ?? -1))
    }
    if wanted("the decoder is taken away") {
        open(e, "/live/u/p/35.ts", live: true); _ = await until(25) { e.isPlaying }; await sleep(3)
        Apple.manner.gone = true; await sleep(1.2); Apple.manner.gone = false
        let from = hostNow(); await sleep(8); let seen = look(from: from, to: hostNow())
        check(seen.stops == 0 && seen.silent < 0.1 && seen.still < 2.4 && e.facts?.byPhone == true, String(format: "the decoder is taken away for a second: %@, the same picture for at most %.2f s", seen.text, seen.still))
    }
    if wanted("the decoder is gone for long") {
        open(e, "/live/u/p/35.ts", live: true); _ = await until(25) { e.isPlaying }; await sleep(3)
        Apple.manner.gone = true; Apple.endAll(); await sleep(20); let without = e.facts?.byPhone; Apple.manner.gone = false
        let back = hostNow(), t = await until(60) { e.facts?.byPhone == true }; await sleep(3); let seen = look(from: back, to: hostNow())
        check(without == false && t != nil && t! < 40 && seen.stops == 0 && seen.silent < 0.1 && seen.still < 2.2, String(format: "the decoder is gone for long: %.0f s after it came back it's used again, %@, the same picture for at most %.2f s", t ?? -1, seen.text, seen.still))
    }
    // Something else has the sound for a moment, and the clock stands with nobody telling the app; and iOS throws away what was handed over.
    if wanted("the clock is stopped") {
        open(e, "/live/u/p/1.ts", live: true); _ = await until(25) { e.isPlaying }; await sleep(3)
        e.trip(); let t = hostNow(); await sleep(8); let seen = look(from: t + 3.2, to: hostNow())
        check(seen.stops == 0 && seen.ran > 4.5 && seen.silent < 0.2 && seen.still < 0.2 && e.facts?.woken == 1, String(format: "the clock is stopped: three seconds later %@, the same picture for at most %.2f s, set going again %d times", seen.text, seen.still, e.facts?.woken ?? -1))
        e.pause(); await sleep(4); e.play(); await sleep(3); check(e.facts?.woken == 1, "it isn't set going while it's paused (\(e.facts?.woken ?? -1))")
    }
    if wanted("iOS throws the sound away") {
        open(e, "/live/u/p/1.ts", live: true); _ = await until(25) { e.isPlaying }; await sleep(3)
        let from = hostNow(); e.loseSound(); await sleep(5); let seen = look(from: from, to: hostNow())
        check(seen.stops == 0 && seen.silent < 0.1 && seen.still < 0.2 && e.facts?.woken == 0, "iOS throws the sound away: \(seen.text)")
        // It's told late: something else is on by now, and its clock hasn't been started yet.
        for back in [false, true] {
            if back { open(e, "/movie/u/p/101.mkv", live: false); _ = await until(25) { e.isPlaying }; e.seek(toMs: 60_000); await sleep(1); _ = await until(25) { e.isPlaying }; await sleep(3); e.seek(toMs: 20_000) } else { open(e, "/live/u/p/2.ts", live: true) }
            var playing: Double?; let t = hostNow()
            for _ in 0..<400 { if e.isPlaying, hostNow() - t > 0.3 { playing = hostNow() - t; break }; if e.state == .playing { e.loseSound(at: 61) }; await sleep(0.05) }
            let from = hostNow(); await sleep(4); let seen = look(from: from, to: hostNow())
            check(playing != nil && playing! < 8 && seen.ran > 3.8 && seen.silent < 0.15 && e.facts?.woken == 0, String(format: "iOS throws the sound away, and says so when %@: plays after %.1f s, then %@", back ? "a film is at another place" : "another channel is on", playing ?? -1, seen.text))
            if ProcessInfo.processInfo.environment["WHY"] != nil, let sound = AVSampleBufferAudioRenderer.last { let g = sound.given.sorted { $0.at < $1.at }; print("given", g.count, g.suffix(12).map { ($0.at, $0.lasts, $0.came - from) }, "around", g.filter { $0.at > 20 && $0.at < 21 }.prefix(12).map { ($0.at, $0.lasts, $0.came - from) }, "silent", seen.when.prefix(3)) }
        }
    }
    if wanted("a skip that takes long") {
        open(e, "/movie/u/p/101.mkv", live: false); _ = await until(25) { e.isPlaying }; await sleep(4); set("linger=6")
        let from = hostNow(); e.seek(toMs: 300_000); await sleep(4.5); let seen = look(from: from + 0.5, to: hostNow()); let t = await until(20) { e.isPlaying }; set("linger=1"); await sleep(2)
        check(seen.ran < 0.1 && t != nil && e.facts?.woken == 0 && abs(e.timeMs - 302_000) < 3_000, "a skip that takes long: the picture holds meanwhile (\(seen.text)), then it's at \(e.timeMs)")
    }
    // The app is put away and comes back: what it had ahead of its time may be lost, and the decoder is.
    for (id, name) in [(35, "HEVC"), (32, "H.264")] where wanted("back in the app") {
        RiggyEngine.asPhone = id == 32; open(e, "/live/u/p/\(id).ts", live: true); _ = await until(25) { e.isPlaying }; await sleep(3.3)
        for emptied in [false, true] {
            e.pause(); e.setBackgrounded(true); await sleep(1.5); Apple.endAll()
            if emptied { e.view.displayLayer.status = .failed }
            let from = hostNow(); e.setBackgrounded(false); e.view.displayLayer.status = .rendering; e.play()
            await sleep(6); let seen = look(from: from, to: hostNow()), f = e.facts
            check(e.isPlaying && seen.stops == 0 && seen.silent < 0.15 && seen.still < 0.6 && f?.damagedPictures == 0, String(format: "back in the app, %@%@: %@, the same picture for at most %.2f s, %d damaged", name, emptied ? ", the screen was emptied" : "", seen.text, seen.still, f?.damagedPictures ?? -1))
        }
        RiggyEngine.asPhone = false
    }
    // The phone is locked: nobody sees the picture, and its decoder isn't to be had. The sound goes on; when it's opened the picture is there again.
    func given(since: Double) -> Int { e.view.displayLayer.given.lazy.filter { $0.came > since }.count }
    for (path, name) in [("/live/u/p/35.ts", "HEVC"), ("/live/u/p/32.ts", "H.264"), ("/live/u/p/23.ts", "MPEG-2"), ("/movie/u/p/101.mkv", "a film")] where wanted("the phone is locked") {
        RiggyEngine.asPhone = ["H.264", "a film"].contains(name); open(e, path, live: path.hasPrefix("/live")); _ = await until(25) { e.isPlaying }; await sleep(3.3)
        let own = e.facts?.byPhone, anew = e.facts?.renewed ?? 0
        for skips in [false, true] where !skips || name == "a film" {
            e.setAway(true, seen: false); Apple.manner.gone = true; Apple.endAll(); if name == "a film" { RiggyEngine.asPhone = false }
            let from = hostNow(); if skips { await sleep(2); e.seek(toMs: 200_000); _ = await until(20) { e.isPlaying } }
            let on = hostNow(); await sleep(12); let dark = look(from: on, to: hostNow()), made = given(since: from + 0.7)
            Apple.manner.gone = false; RiggyEngine.asPhone = ["H.264", "a film"].contains(name)
            let back = hostNow(); e.setAway(false); await sleep(6); let seen = look(from: back, to: hostNow()), later = look(from: back + 1.6, to: hostNow()), f = e.facts
            check(dark.stops == 0 && dark.silent < 0.1 && dark.ran > 11.5 && made == 0, "the phone is locked, \(name)\(skips ? ", at another place" : ""): the sound goes on (\(dark.text)), and \(made) pictures are made")
            check(seen.stops == 0 && seen.silent < 0.1 && later.still < 0.2 && later.ran > 4 && f?.byPhone == own && (f?.renewed ?? 9) == anew, String(format: "and opened again: %@, the same picture for at most %.2f s, later %.2f, %d new decoders, by the phone's %@", seen.text, seen.still, later.still, (f?.renewed ?? 0) - anew, f?.byPhone == own ? "as before" : "not any more"))
        }
        RiggyEngine.asPhone = false
    }
    if wanted("the phone is locked") {
        // While the small window is there: the phone's decoder is asked for again and again, and FFmpeg's never.
        open(e, "/live/u/p/35.ts", live: true); _ = await until(25) { e.isPlaying }; await sleep(3.3)
        e.setAway(true, seen: true); Apple.manner.gone = true; Apple.endAll(); var from = hostNow(); await sleep(15); var seen = look(from: from, to: hostNow())
        check(seen.stops == 0 && seen.silent < 0.1 && given(since: from + 0.7) == 0, "with the small window, and no decoder: \(seen.text), \(given(since: from + 0.7)) pictures")
        Apple.manner.gone = false; from = hostNow(); await sleep(9); seen = look(from: from + 4, to: hostNow())
        check(seen.stops == 0 && seen.silent < 0.1 && seen.still < 0.2 && e.facts?.byPhone == true, String(format: "it's there again: four seconds later %@, the same picture for at most %.2f s", seen.text, seen.still)); e.setAway(false)
        // The next channel, from the lock screen.
        for id in [32, 35, 23] {
            RiggyEngine.asPhone = id == 32
            e.setAway(true, seen: false); open(e, "/live/u/p/\(id).ts", live: true); let t = await until(25) { e.isPlaying }; from = hostNow(); await sleep(5); let dark = look(from: from, to: hostNow()), made = given(since: 0)
            let back = hostNow(); e.setAway(false); await sleep(6); seen = look(from: back + 2.5, to: hostNow())
            check(t != nil && t! < 8 && dark.stops == 0 && dark.silent < 0.1 && made == 0 && seen.stops == 0 && seen.silent < 0.1 && seen.still < 0.2 && seen.ran > 3, String(format: "another channel while it's locked (%d): heard after %.1f s, %@, %d pictures; opened again, 2.5 s later %@, the same picture for at most %.2f s", id, t ?? -1, dark.text, made, seen.text, seen.still))
        }
        RiggyEngine.asPhone = false
    }
    // A phone that takes longer for a picture than there is: the sound goes on all the same, and the picture as well as it can.
    if wanted("a slow phone") {
        for (toll, still) in [(0.026, 0.1), (0.09, 2.2)] where ProcessInfo.processInfo.environment["TOLL"].map { Double($0) == toll } ?? true {
            for id in [32, 35] {
                RiggyEngine.toll = toll; SoundTap.shared.listen(true, long: true); open(e, "/live/u/p/\(id).ts", live: true); let t = await until(25) { e.isPlaying }
                let from = hostNow(); await sleep(30); let seen = look(from: from, to: hostNow()), h = SoundTap.shared.heard(tone: 440), f = e.facts; SoundTap.shared.listen(false); RiggyEngine.toll = 0
                check(t != nil && seen.stops == 0 && seen.silent < 0.1 && h.holes == 0 && seen.still < still, String(format: "a slow phone, %.0f ms for each of fifty a second in %@: %@, the same picture for at most %.2f s, %d left out", toll * 1000, id == 35 ? "HEVC" : "H.264", seen.text, seen.still, f?.skipped ?? -1))
            }
        }
    }
}

/// Channels and films as HLS: a list of pieces, which are fetched one after another.
@MainActor func inPieces(_ e: RiggyEngine, _ anew: () -> Void) async {
    struct Told: Decodable { var hls: [String: Int]; var log: [String]; var strangers: Int }
    func told() -> Told { (try? Data(contentsOf: URL(string: base + "/_stats")!)).flatMap { try? JSONDecoder().decode(Told.self, from: $0) } ?? Told(hls: [:], log: [], strangers: -1) }
    func fresh() { _ = try? Data(contentsOf: URL(string: base + "/_reset")!) }
    set("hlsrate=0"); fresh()
    await watch(e, "HLS", "/hls/catchup/live.m3u8", tone: 330, secs: 40)
    if wanted("HLS") { let t = told(); check(t.strangers == 0 && t.hls["0", default: 0] > 3_000_000, "HLS: every piece was asked for in the app's name and with the server's cookie, \(t.hls)") }
    // Where its film begins again the clock in it jumps back, which its list says; and that's where the tone breaks off.
    await watch(e, "HLS from a provider", "/live/u/p/1.m3u8", secs: 80, quiet: 0.5, holes: 2, frozen: 0.5, purity: 0.2)
    if wanted("HLS in three qualities") {
        fresh(); await watch(e, "HLS in three qualities", "/hls/catchup/master.m3u8", tone: 330, secs: 20)
        var t = told(); check(Array(t.hls.keys) == ["3"] && t.strangers == 0, "HLS in three qualities: only the best is fetched: \(t.hls), \(t.strangers)")
        e.careful = true; fresh(); await watch(e, "HLS in three qualities, over mobile data", "/hls/catchup/master.m3u8", tone: 330); e.careful = false
        t = told(); check(Array(t.hls.keys) == ["2"], "HLS in three qualities, over mobile data: the middle one: \(t.hls)")
        fresh(); await watch(e, "HLS in three qualities, a film", "/hls/catchup/master.m3u8?of=film", live: false, tone: 330)
        t = told(); check(Array(t.hls.keys) == ["3"] && abs(e.durationMs - 600_000) < 1_000, "HLS in three qualities, a film: \(t.hls), \(e.durationMs / 1000) s long")
    }
    // The best one needs more than what comes in; the smallest doesn't. It changes to that one by itself, also for the next channel from there.
    for film in [false, true] where wanted("HLS over a thin line") {
        fresh(); set("hlsrate=80000"); open(e, "/hls/catchup/master.m3u8" + (film ? "?of=film" : ""), live: !film); _ = await until(25) { e.isPlaying }
        if film { e.seek(toMs: 200_000) }
        let from = hostNow(); let t = await until(90) { e.pump(); return told().hls["1", default: 0] > 0 }, at = e.timeMs
        _ = await until(20) { e.isPlaying }; await sleep(2); let then = hostNow(); await sleep(15); let seen = look(from: then, to: hostNow())
        check(t != nil && seen.stops == 0 && seen.silent < 0.12 && seen.frozen < 0.35 && (!film || abs(Double(e.timeMs - at) / 1000 - (hostNow() - from - (t ?? 0))) < 5), String(format: "HLS over a thin line%@: after %.0f s in the smallest quality, there %@; from %d to %d s", film ? ", a film" : "", t ?? -1, seen.text, at / 1000, e.timeMs / 1000))
        if !film { fresh(); open(e, "/hls/live/master.m3u8", live: true); let t = await until(25) { e.isPlaying }; await sleep(3); check(t != nil && Array(told().hls.keys) == ["1"], "HLS over a thin line: the next channel begins in it: \(told().hls)") }
        set("hlsrate=0"); RiggyEngine.forget()
    }
    for (name, path) in [("HLS with another name", "/hls/catchup/live"), ("HLS with pieces of another name", "/hls/catchup/live.m3u8?ext=jpg"), ("no HLS, by the name of it", "/hls/live/none.m3u8"), ("HLS with locked pieces", "/hls/catchup/live.m3u8?key=1")] {
        anew(); await watch(e, name, path, tone: path.contains("none") ? 440 : 330, secs: 8)
    }
    // As the large stations have it: pieces of MP4, HEVC or not, and the sound in a list of its own, in two languages (made by pieces.sh here).
    for (name, tone) in [("beside", 440.0), ("hevc", 440)] where wanted("HLS in MP4, \(name)") {
        fresh(); await watch(e, "HLS in MP4, \(name)", "/files/\(name)/master.m3u8", live: false, tone: tone, secs: 10)
        let t = told(); print("      \(t.hls), \(e.audioTracks.map(\.name))")
        if name == "beside" {
            check(t.hls.keys.filter { $0.contains("v") }.count == 1 && e.audioTracks.count == 2, "HLS in MP4, beside: one picture of the two, and both languages")
            if e.audioTracks.count == 2 { e.selectAudio(id: e.audioTracks[1].id); await sleep(1.5); SoundTap.shared.listen(true); await sleep(4); let h = SoundTap.shared.heard(tone: 660); SoundTap.shared.listen(false); check(h.rest < 0.05 && h.seconds > 2, String(format: "HLS in MP4, beside: the other language is heard, %.1f %% that isn't it", h.rest * 100)) }
        }
        e.seek(toMs: 30_000); await sleep(0.3); let s = await until(12) { !e.isBuffering && e.isPlaying && abs(e.timeMs - 30_000) < 8_000 }, from = hostNow(); await sleep(3); let seen = look(from: from, to: hostNow())
        check(s != nil && s! < 3 && seen.stops == 0 && seen.silent < 0.2 && seen.still < 0.3, String(format: "HLS in MP4, %@: at 30 s after %.1f s, %@", name, s ?? -1, seen.text))
    }
    if wanted("HLS from a busy provider") {
        set("hlsrefuse=2"); open(e, "/hls/catchup/live.m3u8", live: true); let t = await until(25) { e.isPlaying }; set("hlsrefuse=0")
        check(t != nil && t! < 5, String(format: "HLS from a busy provider: begins after %.1f s", t ?? -1))
    }
    // The certificate is nobody's: the phone's list of those that can be trusted isn't there for FFmpeg anyway.
    if wanted("HLS over https") {
        let port = URL(string: base)!.port! + 1; fresh(); SoundTap.shared.listen(true)
        AVSampleBufferRenderSynchronizer.last?.fresh(); AVSampleBufferAudioRenderer.last?.fresh(); e.view.displayLayer.fresh(); RiggyVideoViewShown.last = e.view.displayLayer
        e.open(URL(string: "https://127.0.0.1:\(port)/hls/catchup/live.m3u8")!, userAgent: "RiggyIPTV", referrer: "", live: true)
        let began = hostNow(); var gaveUp = -1.0
        let t = await until(25) { if gaveUp < 0, case .failed = e.state { gaveUp = hostNow() - began }; return e.isPlaying }, from = hostNow()
        if t == nil { print(String(format: "      gave up after %.1f s", gaveUp)) } else { await sleep(15) }
        let seen = look(from: from, to: hostNow()); SoundTap.shared.listen(false)
        check(t != nil && seen.stops == 0 && seen.silent < 0.12 && seen.frozen < 0.35, String(format: "HLS over https: begins after %.1f s, %@ (%@)", t ?? -1, seen.text, e.lastError))
    }
    await watch(e, "HLS film", "/hls/catchup/film.m3u8", live: false, tone: 330, secs: 12)
    if wanted("HLS film") {
        for to in [300, 37, 580, 100] {
            e.seek(toMs: to * 1000); await sleep(0.3)
            let t = await until(12) { !e.isBuffering && e.isPlaying && abs(e.timeMs - to * 1000) < 8_000 }, from = hostNow(); await sleep(3); let seen = look(from: from, to: hostNow())
            check(t != nil && t! < 3 && seen.stops == 0 && seen.still < 0.3 && seen.silent < 0.2, String(format: "HLS film: at %d s after %.1f s (it says %d), %@", to, t ?? -1, e.timeMs / 1000, seen.text))
        }
        check(abs(e.durationMs - 600_000) < 1_000, "HLS film: it knows how long it is, \(e.durationMs / 1000) s")
    }
}

/// "monkey SEED SECONDS": everything that can be done with it, in any order and at any moment. Afterwards it still has to play.
@MainActor func monkey(_ seed: UInt64, _ secs: Double) async {
    var x = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    func r(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x % UInt64(n)) }
    set("linger=0.4&drop=0&livedrop=0&limit=1&hold=0")
    let e = RiggyEngine(), end = hostNow() + secs, from = hostNow()
    var did: [String] = [], steps = 0
    func opens() {
        let live = r(3) > 0, path = live ? "/live/u/p/\([1, 2, 3, 5, 21, 23, 24, 25, 26, 27, 28, 29, 30, 32, 33, 99, 35, 35, 22][r(19)]).ts" : ["/movie/u/p/100.mp4", "/movie/u/p/101.mkv", "/movie/u/p/901.mkv", "/movie/u/p/902.mkv", "/movie/u/p/930.mkv", "/movie/u/p/930.mp4"][r(6)]
        did.append(path); e.speaks = ["", "el", "fr"][r(3)]; e.open(URL(string: base + path)!, userAgent: "RiggyIPTV", referrer: "", live: live)
    }
    opens()
    while hostNow() < end {
        steps += 1
        switch r(21) {
        case 20: let (b, s) = (r(2) == 0, r(2) == 0); did.append(b ? "locked, \(s ? "seen" : "dark")" : "opened"); e.setAway(b, seen: s); if b, r(2) == 0 { VTDecompressionSession.endAll() }
        case 19:
            let m: [VTDecompressionSession.Manner] = [.init(), .init(), .init(silent: true), .init(silent: true, blocks: true, back: false), .init(gone: true), .init(lenient: true), .init(dies: true), .init(mild: true), .init(mild: true, grey: true), .init(strange: true), .init(cost: 0.03)]
            VTDecompressionSession.manner = m[r(m.count)]; if r(2) == 0 { PhoneDecoder.fresh() }; did.append("decoder \(VTDecompressionSession.manner)")
        case 17: let q = ["lose=0.004", "lose=0&spoil=0&recount=0", "line=0.6", "line=0", "parts=4&uneven=2", "parts=0", "hold=3", "hold=0", "livedrop=3", "livedrop=0"][r(10)]; did.append(q); set(q)
        case 18: RiggyEngine.toll = [0, 0, 0.03][r(3)]; did.append("toll \(RiggyEngine.toll)")
        case 0, 1, 2, 3: opens()
        case 4, 5, 6: let to = r(900) * 1000; did.append("seek \(to)"); e.seek(toMs: to)
        case 7: did.append("pause"); e.pause()
        case 8, 9: did.append("play"); e.play()
        case 10: e.rate = [1, 1, 1.5, 2, 0.5][r(5)]; did.append("rate \(e.rate)")
        case 11: if let t = e.audioTracks.randomElement() { did.append("sound \(t.id)"); e.selectAudio(id: t.id) }
        case 12: did.append("words"); e.selectSubtitle(id: r(3) == 0 ? nil : e.subtitleTracks.randomElement()?.id)
        case 13: did.append("even"); e.evens.toggle()
        case 14: did.append("lips"); e.close = r(2) == 0; e.later = Double(r(9) - 4) * 0.25
        case 15: did.append("away"); let b = r(2) == 0; e.setBackgrounded(b); if b, r(2) == 0 { VTDecompressionSession.endAll() }; if r(4) == 0 { RiggyEngine.asPhone.toggle() }
        default: if r(3) == 0 { did.append("stop"); e.stop() }
        }
        _ = (e.facts, e.subtitleText, e.timeMs, e.durationMs, e.isPlaying, e.state)
        await sleep([0, 0.01, 0.05, 0.2, 0.7, 2.5][r(6)])
        if did.count > 40 { did.removeFirst(did.count - 40) }
    }
    set("limit=1&lose=0&spoil=0&recount=0&line=0&parts=0&hold=0&livedrop=0"); RiggyEngine.toll = 0; VTDecompressionSession.manner = .init(); RiggyEngine.asPhone = false; e.setBackgrounded(false); e.setAway(false); e.rate = 1; e.evens = false; e.later = 0; e.close = false; e.speaks = ""
    e.stop(); await sleep(1.5); SoundTap.shared.listen(true); open(e, "/movie/u/p/101.mkv", live: false)
    let t = await until(25) { e.isPlaying }, a = hostNow(); await sleep(5)
    let seen = look(from: a, to: hostNow()), h = SoundTap.shared.heard(tone: 660); SoundTap.shared.listen(false)
    check(t != nil && seen.silent < 0.15 && seen.stops == 0 && h.holes == 0 && h.rest < 0.1, String(format: "monkey \(seed): \(steps) things in %.0f s, and it still plays: %@, %.2f %% that isn't the tone%@", a - from, seen.text, h.rest * 100, t == nil ? " (\(e.state), \(e.lastError)) after " + did.suffix(25).joined(separator: ", ") : ""))
    e.stop(); await sleep(0.5)
}

/// Loudspeakers that take a little or a lot ahead.
@MainActor func everything() async {
    if only == "monkey" {
        let a = CommandLine.arguments
        await monkey(a.count > 3 ? UInt64(a[3]) ?? 1 : 1, a.count > 4 ? Double(a[4]) ?? 60 : 60)
        return
    }
    // As it is with a real one: a little over a second of sound. It says that it has enough after six pictures, and takes more all the same.
    var rooms: [(sound: Double, pictures: Int)] = [(1.4, 6)]
    if !only.isEmpty, ProcessInfo.processInfo.environment["ONCE"] == nil { rooms.insert((0.4, 3), at: 0); rooms.append((4.0, 60)) }
    for r in rooms {
        AVSampleBufferAudioRenderer.room = r.sound; AVSampleBufferDisplayLayer.room = r.pictures
        print("== the phone takes \(r.sound) s of sound and \(r.pictures) pictures ahead"); await all()
    }
}
Task { @MainActor in
    await everything()
    print("failed: \(fails)"); exit(fails == 0 ? 0 : 1)
}
RunLoop.main.run()
