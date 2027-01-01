#if DEBUG && os(iOS)
import AVFoundation
import SwiftUI

/// What the engine says it does, from whichever thread.
private final class Said: @unchecked Sendable {
    private let lock = NSLock(), from = Date()
    private var lines: [String] = []
    var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
    func add(_ s: String) { lock.lock(); if lines.count < 400 { lines.append(String(format: "%.2f ", Date().timeIntervalSince(from)) + s) }; lock.unlock() }
}

/// Looks whether the main thread still answers. If not, what every thread is doing is written down (Documents/threads.txt).
private final class Whereabouts: @unchecked Sendable {
    static let shared = Whereabouts()
    private let lock = NSLock(), path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("threads.txt").path
    private var beat = Date(), why: String?, worst = 0.0, place = "", there = ""
    @MainActor weak var model: AppModel?
    /// The longest that it hasn't answered, and what was on the screen.
    var longest: (Double, String) { lock.lock(); defer { lock.unlock() }; return (worst, there) }
    @MainActor private func looks() -> String {
        guard let m = model else { return "" }
        var s = ["\(m.settings.layout)", "\(m.section)"]
        if m.player != nil { s.append(m.playerMini ? "a small player" : "the player") }
        let more: [(Bool, String)] = [(m.channelPage != nil, "a channel's page"), (m.tvHelp, "the TV's help"), (m.checking, "the check"), (m.sorting, "the order"), (m.choosingLands, "countries"), (m.sending != nil, "sending"),
                                      (m.visiting != nil, "a visit"), (m.pinPrompt != nil, "a PIN"), (m.opening != nil, "the opening"), (m.toast != nil, "a message")]
        s += more.filter(\.0).map(\.1)
        var c = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController, sheets = 0
        while let v = c?.presentedViewController { c = v; sheets += 1 }
        if sheets > 0 { s.append("sheets: \(sheets)") }
        return s.joined(separator: ", ")
    }
    func start() {
        peek_start()
        let t = Thread { [self] in
            var told = 0, spent = Self.spent(), since = Date(), busy = 0
            while true {
                let before = Date()
                Thread.sleep(forTimeInterval: 1)
                // There's a lot of work going on for a while: which threads do it.
                if Date().timeIntervalSince(since) > 30 {
                    let s = Self.spent(), share = (s - spent) / Date().timeIntervalSince(since); spent = s; since = Date()
                    if share > 0.8, busy < 12 { busy += 1; lock.lock(); let at = place; lock.unlock(); peek_all(path, String(format: "%.0f %% of the last half a minute was work (%@)", share * 100, at)) }
                }
                // If the whole app was asleep in the background that says nothing about the main thread.
                if Date().timeIntervalSince(before) > 4 { lock.lock(); beat = Date(); lock.unlock() }
                DispatchQueue.main.async { [self] in MainActor.assumeIsolated { let p = looks(); lock.lock(); beat = Date(); place = p; lock.unlock() } }
                lock.lock(); let still = Date().timeIntervalSince(beat), asked = why, at = place; why = nil; if still > worst { worst = still; there = at }; lock.unlock()
                if let asked { peek_all(path, asked) }
                if still < 3 { told = 0 } else if still > Double(15 + 30 * told), told < 4 {
                    told += 1; peek_all(path, String(format: "the main thread hasn't answered for %.0f s (%@)", still, at))
                    // What it goes round in.
                    let p = Profile(); p.start(); Thread.sleep(forTimeInterval: 4); let l = p.stop()
                    if let f = FileHandle(forWritingAtPath: path) { f.seekToEndOfFile(); f.write(Data(("\n" + l.joined(separator: "\n") + "\n").utf8)); try? f.close() }
                }
            }
        }
        t.name = "whereabouts"; t.start()
    }
    func note(_ s: String) { lock.lock(); why = s; lock.unlock() }
    /// How many seconds of work the app has done.
    static func spent() -> Double { var t = timespec(); clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
}

/// Drives the real app against the pretend provider (Tests/engine/mock_provider.py), the way a person would,
/// and writes what happened to Documents/selftest.txt. Only in Debug builds. Launch argument: -selfTest URL
@MainActor
enum SelfTest {
    static var server: String? { DemoMode.value("-selfTest") }
    static weak var player: PlayerController?
    private static var lines: [String] = []
    private static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest.txt")

    private static func note(_ s: String) {
        lines.append(s)
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    private static func check(_ ok: Bool, _ what: String) { note((ok ? "ok    " : "FAIL  ") + what + (ok ? "" : "   [" + state + "]")) }
    private static func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    private static func until(_ limit: Double, _ f: () -> Bool) async -> Double? {
        let t = Date()
        while Date().timeIntervalSince(t) < limit { if f() { return Date().timeIntervalSince(t) }; await sleep(0.05) }
        return nil
    }
    private static var state: String {
        guard let c = player else { return "no player" }
        return "thrown \(RiggyEngine.thrown) woken \(RiggyEngine.wakes) pos \(c.positionMs) len \(c.durationMs) playing \(c.playing) buffering \(c.buffering) alt \(c.usingAlt) engine \(c.riggy.state) error \(c.error ?? "-") \(c.errorDetail)"
    }
    /// The picture is moving: the clock goes forward by itself.
    private static func moving(_ what: String, within limit: Double = 20) async {
        let t0 = Date()
        // Let the action take effect first: the player's state is refreshed twice a second.
        await sleep(0.8)
        guard await until(limit, { (player?.playing ?? false) && player?.buffering == false && (player?.riggy.hasVideo ?? false) && player?.error == nil }) != nil, let c = player else { check(false, what); return }
        let started = Date().timeIntervalSince(t0)
        if started > 4, let d = try? await Http.data(server! + "/_stats"), let j = try? J.parse(d) { note("      slow: provider said busy \(j["refused"].int(0)) times so far, \(j["connections"].int(0)) connections") }
        let a = c.positionMs
        await sleep(1.6)
        let b = c.positionMs, went = "\(what) (\(String(format: "%.1f", started)) s, clock +\(b - a) ms"
        if b - a > 700 && b - a < 3500 && c.error == nil && c.usingAlt { return check(true, went + ")") }
        // A Mac with far too much to do stops for seconds. It's looked at once more, and that is said.
        await sleep(3); let d = c.positionMs; await sleep(3); let more = c.positionMs - d
        if more > 1800 && more < 5500 && c.error == nil && c.usingAlt { late += 1 }
        check(more > 1800 && more < 5500 && c.error == nil && c.usingAlt, went + ", LATE, then +\(more) ms)")
    }
    /// How often it had to be looked at twice.
    private static var late = 0
    private static func over() {
        let (s, at) = Whereabouts.shared.longest
        note("      \(peek_threads()) threads, \(peek_memory()) MB, and there's \(Living.told)")
        // Now nothing plays and nothing is fetched: then there's nothing to do.
        let quiet = player == nil && !DownloadManager.shared.isBusy, a = Whereabouts.spent(), from = Date()
        if quiet {
            Thread.sleep(forTimeInterval: 2); let share = (Whereabouts.spent() - a) / Date().timeIntervalSince(from)
            note("      at the end it has \(String(format: "%.0f", share * 100)) % of a core to do"); if share > 0.4 { Whereabouts.shared.note("at the end, with nothing to do"); Thread.sleep(forTimeInterval: 3) }
        }
        check(s < 20, "the app always answers: the longest it didn't was \(String(format: "%.0f", s)) s (\(at))")
        if late > 0 { note("      late \(late) times: the Mac had too much to do") }; note("done")
    }
    /// Players are opened and closed again and again, and channels changed in them: what's left of it all afterwards.
    private static func leaves(_ model: AppModel, _ chans: [Channel], _ films: [Movie]) async {
        let plays = { (player?.playing ?? false) && player?.buffering == false && (player?.riggy.hasVideo ?? false) }
        for round in 0..<3 {
            let before = (Int(peek_threads()), Int(peek_memory()))
            for i in 0..<8 {
                if i % 4 == 3 { model.playMovie(films[i % films.count]) } else { model.playChannel(chans[(round + i) % chans.count], context: chans) }
                await sleep(0.6); _ = await until(15, plays); await sleep(0.5)
                if i % 4 == 1 { player?.next(); await sleep(0.6); _ = await until(15, plays); await sleep(0.5) }
                model.closePlayer(); await sleep(1)
            }
            await sleep(6)
            note("      after \(8 * (round + 1)) players there's \(Living.told); \(peek_threads()) threads, \(before.0) before; \(peek_memory()) MB, \(before.1) before")
        }
        let left = Living.counts
        check(left["PlayerController", default: 0] == 0 && left["Session", default: 0] <= 1 && left["RiggyVideoView", default: 0] == 0, "nothing is left of a player that was closed: \(Living.told)")
        Whereabouts.shared.note("what's left"); await sleep(4)
        // And of pages: every one of them, in each look, with a film's and a channel's on top.
        for look in [AppLayout.modern, .classic, .list, .modern] {
            model.setLayout(look); await sleep(1.5)
            let before = (Int(peek_threads()), Int(peek_memory()))
            for _ in 0..<4 {
                for s in AppSection.allCases { model.section = s; await sleep(0.7); if s == .live { model.channelPage = .init(channel: chans[2], catchup: true); await sleep(0.8); model.channelPage = nil; await sleep(0.6) } }
            }
            model.section = .home; await sleep(3)
            note("      four times through every page (\(look)): there's \(Living.told); \(peek_threads()) threads, \(before.0) before; \(peek_memory()) MB, \(before.1) before")
        }
        check(Living.counts["LivingPictureView", default: 0] <= 24, "nor of a page that was left: \(Living.told)")
    }

    /// The sound itself: one unbroken line, never louder than there's room for, and nothing in it but what's in the film.
    private static func sound(_ what: String, _ hz: Double) async {
        _ = await until(12) { SoundTap.shared.heard(tone: hz).seconds > 6 }
        let h = SoundTap.shared.heard(tone: hz); SoundTap.shared.listen(false)
        let good = h.seconds > 4 && h.holes == 0 && h.top <= 0.981 && h.rest < 0.05 && h.late < 0.1
        if !good { for l in RiggyEngine.story(clock: { _ in "now" }).split(separator: "\n").suffix(16) { note("      \(l)") } }
        check(good, "the sound of \(what): \(String(format: "%.1f s, %d holes, at most %.3f, %.2f %% that isn't the tone, %.2f s too late", h.seconds, h.holes, h.top, h.rest * 100, h.late))")
    }
    private static func set(_ q: String) async { _ = try? await Http.data(server! + "/_set?" + q) }

    /// Damaged on their way, as channels in 4K often are: they go on, and nothing that's left of a piece of sound becomes a beep.
    private static func damaged(_ model: AppModel, _ chans: [Channel]) async {
        for (id, kind, how, share) in [(21, "HEVC", "lose", 0.004), (22, "HEVC with ten bits", "lose", 0.004), (35, "HEVC, fifty in a second", "lose", 0.0003), (21, "HEVC, with something else in it", "spoil", 0.004), (25, "E-AC-3 sound", "lose", 0.004)] {
            await set("\(how)=\(share)")
            var c = chans[0]; c.ref.id = "\(id)"; c.name = kind
            let said = Said(); RiggyEngine.diary = { said.add($0) }
            SoundTap.shared.listen(true, long: true)
            model.playChannel(c, context: [c]); await moving("a damaged channel in \(kind)")
            let a = player?.riggy.facts?.shown ?? 0
            var last = a, since = Date(), still = 0.0, told = false; let from = Date()
            for _ in 0..<100 {
                await sleep(0.2)
                let now = player?.riggy.facts?.shown ?? 0
                if now != last { last = now; since = Date() }
                still = max(still, Date().timeIntervalSince(since))
                // Whoever runs this has a look at what every thread is doing.
                if still > 5, !told { told = true; note("STUCK at \(String(format: "%.2f", last))"); Whereabouts.shared.note("STUCK, \(kind)"); await sleep(12) }
            }
            let f = player?.riggy.facts ?? .init(), h = SoundTap.shared.heard(tone: 440), went = f.shown - a, real = Date().timeIntervalSince(from)
            SoundTap.shared.listen(false); RiggyEngine.diary = nil
            // Where nothing says that it's damaged, the simulator's own decoder (a program, there's no chip for it) stands still at each of them.
            let blind = how == "spoil"
            check(player?.error == nil && h.top < 0.25 && (f.damagedSound > 1 || share < 0.001) && went > real - (blind || share < 0.001 ? 10 : 6) && went < real + 5 && (f.greys == 0 || blind), "a damaged channel in \(kind): \(String(format: "%.1f s of pictures went by in %.0f, never the same for longer than %.1f s, made by %@, %d damaged, %d left out, %d shown in grey, %d new decoders, %d stops, %d pieces of sound damaged, at most %.3f loud", went, real, still, f.byPhone ? "the phone" : "the app", f.damagedPictures, f.skipped, f.greys, f.renewed, f.stops, f.damagedSound, h.top))")
            for l in said.all.prefix(60) { note("      " + l) }
            await set("lose=0&spoil=0")
        }
    }

    /// Everything that can be opened, closed and changed, in any order and at any moment, for some minutes. It isn't looked at what becomes of it,
    /// only that the app always answers: SwiftUI can go round in circles over where things belong.
    private static func anything(_ model: AppModel, _ chans: [Channel], _ films: [Movie]) async {
        var x = UInt64(DemoMode.value("-seed") ?? "") ?? 0x9E37_79B9_7F4A_7C15, did: [String] = [], steps = 0, open: Int?
        func r(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x % UInt64(n)) }
        let pages: [AppSection] = [.home, .home, .home, .live, .guide, .catchup, .movies, .series, .favourites, .downloads, .search, .settings, .playlists, .recent, .vpn]
        let sheets: [(name: String, shows: (Bool) -> Void)] = [
            ("news", { NotificationCenter.default.post(name: .demoTap, object: $0 ? "news" : "nonews") }), ("news", { NotificationCenter.default.post(name: .demoTap, object: $0 ? "news" : "nonews") }),
            ("the TV's help", { model.tvHelp = $0 }), ("the connection check", { model.checking = $0 }), ("their order", { model.sorting = $0 }), ("countries", { model.choosingLands = $0 })]
        let minutes = Double(DemoMode.value("-minutes") ?? "") ?? 5, end = Date().addingTimeInterval(minutes * 60)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }
        func item(_ f: Movie) -> PlayItem { PlayItem(ref: f.ref, title: f.name, image: f.poster) }
        while Date() < end {
            steps += 1
            // With a sheet over everything there's only what happens by itself, and its end.
            switch open == nil ? r(26) : [11, 11, 17, 10][r(4)] {
            case 0...4: let p = pages[r(pages.count)]; did.append("\(p)"); model.section = p
            case 5, 6: did.append("a channel"); model.playChannel(chans[r(chans.count)], context: chans)
            case 7: did.append("a film"); model.playMovie(films[r(films.count)])
            case 8: if model.player != nil { did.append("small or large"); model.playerMini.toggle() }
            case 9, 10: if model.player != nil { did.append("closed"); if r(2) == 0 { withAnimation(.easeOut(duration: 0.25)) { model.closePlayer() } } else { model.closePlayer() } }
            case 11, 12, 13:
                if let o = open { sheets[o].shows(false); did.append("away with it"); open = nil } else if model.player == nil || model.playerMini { let n = r(sheets.count); sheets[n].shows(true); did.append(sheets[n].name); open = n }
            case 14: let l: AppLayout = [.modern, .modern, .modern, .classic, .list][r(5)]; did.append("\(l)"); model.setLayout(l)
            case 15: did.append("a channel's page"); model.section = .live; model.channelPage = r(3) == 0 ? nil : .init(channel: chans[r(chans.count)], catchup: r(2) == 0)
            case 16: did.append("a favourite"); model.toggleFavourite(chans[r(chans.count)])
            case 18: did.append("a download"); model.download(item(films[r(films.count)]))
            case 19: did.append("no downloads"); DownloadManager.shared.deleteAll()
            case 20: let wide = r(2) == 0; did.append(wide ? "turned" : "upright"); scene?.requestGeometryUpdate(.iOS(interfaceOrientations: wide ? .landscapeRight : .portrait))
            case 21:
                did.append("away"); NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil); await sleep(Double(r(20)) / 10)
                did.append("and back"); NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
            case 22: let t = ["", "a", "sport", "the"][r(4)]; did.append("typed “\(t)”"); model.looking = t
            case 23, 24:
                // It did once, after this.
                did.append("a channel, then a download and its end"); if r(2) == 0 { model.section = .home }
                model.playChannel(chans[r(chans.count)], context: chans); await sleep(0.5 + Double(r(25)) / 10); model.download(item(films[r(films.count)])); await sleep(1.5 + Double(r(30)) / 10); model.closePlayer(); await sleep(Double(r(40)) / 10)
            default: did.append("a message"); model.show("Something was done")
            }
            let wait = [0, 0.02, 0.1, 0.3, 0.6, 1.2, 1.8][r(7)], from = Date(); await sleep(wait)
            let late = Date().timeIntervalSince(from) - wait
            if late > 10 { note("FAIL  it didn't answer for \(Int(late)) s after \(did.suffix(8).joined(separator: ", "))") }
            if steps % 40 == 0 { note("      \(steps): \(did.suffix(5).joined(separator: ", "))") }
        }
        if let open { sheets[open].shows(false) }
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)); DownloadManager.shared.deleteAll()
        model.closePlayer(); note("ok    \(steps) things in \(Int(minutes)) minutes")
    }

    /// The Simple list is opened and its pages are asked for from elsewhere, again and again: once its bar went round in circles there, for two minutes.
    private static func lists(_ model: AppModel, _ chans: [Channel]) async {
        var x = UInt64(DemoMode.value("-seed") ?? "") ?? 0x9E37_79B9_7F4A_7C15, rounds = 0, did: [String] = [], times: [String: (n: Int, sum: Double, worst: Double)] = [:]
        func r(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x % UInt64(n)) }
        func step(_ what: String, _ kind: String = "", _ f: () -> Void) async {
            did.append(what); f(); let wait = [0.05, 0.3, 0.8, 1.5, 1.5][r(5)], from = Date(); await sleep(wait)
            let late = max(0, Date().timeIntervalSince(from) - wait)
            if !kind.isEmpty { let t = times[kind] ?? (0, 0, 0); times[kind] = (t.n + 1, t.sum + late, max(t.worst, late)) }
            if late > 8 { note("FAIL  it didn't answer for \(Int(late)) s after \(did.suffix(8).joined(separator: ", "))") }
        }
        let minutes = Double(DemoMode.value("-minutes") ?? "") ?? 5, end = Date().addingTimeInterval(minutes * 60)
        while Date() < end {
            rounds += 1
            if r(3) > 0 { await step("another look") { model.setLayout([.classic, .modern][r(2)]) }; if r(2) == 0 { await step("live") { model.section = .live } } }
            await step("the list") { model.setLayout(.list); model.section = .home }
            for _ in 0..<(1 + r(5)) {
                switch r(8) {
                case 0...3: let s = [AppSection.live, .live, .live, .movies, .series, .catchup, .settings, .favourites, .guide][r(9)]; await step("\(s)", model.section == s ? "" : model.section == .home ? "from the menu" : "over another page") { model.section = s }
                case 4: let s = model.section; if [.live, .movies, .series].contains(s) { await step("a category") { model.lastGroup[s] = s == .live ? chans[r(chans.count)].group : AppModel.all; model.within = s } }
                case 5: if r(2) == 0 { await step("a message") { model.show("Something was done") } }; await step("a channel") { model.tapChannel(chans[r(chans.count)], context: chans, beside: r(2) == 0) }
                case 6: if model.player != nil { await step("closed") { model.closePlayer() } }
                default: await step("the menu", model.section == .home ? "" : "back to the menu") { model.section = .home }
                }
            }
            if rounds % 15 == 0 { note("      \(rounds): \(did.suffix(6).joined(separator: ", "))") }
        }
        for (k, t) in times.sorted(by: { $0.key < $1.key }) { note("      \(k): \(t.n) times, \(String(format: "%.2f s on average, %.1f s at worst", t.sum / Double(t.n), t.worst))") }
        model.closePlayer(); note("ok    \(rounds) rounds, \(did.count) steps")
    }

    /// Films that are saved: one waits while something plays, one comes in several pieces, and both play afterwards.
    private static func downloads(_ model: AppModel, _ films: [Movie]) async {
        let film = films[0]
        let item = PlayItem(ref: film.ref, title: film.name, image: film.poster)
        model.download(item); await sleep(3)
        check(DownloadManager.shared.record(film.ref)?.isQueued == true, "download waits while watching")
        await moving("watching isn't disturbed by the download")
        model.closePlayer()
        let dl = DownloadManager.shared
        // What's said about it meanwhile, every five seconds.
        var said: [String] = [], last = Date()
        func says(_ r: MediaRef) { if Date().timeIntervalSince(last) > 5 { last = Date(); said.append(dl.saying(r.key)) } }
        let alone = await until(90) { says(film.ref); return dl.record(film.ref)?.isDone == true }
        check(alone != nil, "download finishes after \(String(format: "%.0f", alone ?? -1)) s (\(dl.record(film.ref)?.failure ?? "") {\(dl.lastFailure)}) \(said)"); said = []
        // Several connections, where the subscription has them. The app is left in the middle of it, and comes back.
        await set("limit=4&linger=0.3&rate=6e6")
        let other = films[1], whole = dl.record(film.ref)?.bytes ?? 0
        model.download(PlayItem(ref: other.ref, title: other.name, image: other.poster))
        var most = 0, fastest = 0.0; let began = Date()
        func look() { if let h = dl.haste[other.ref.key] { most = max(most, h.lanes); fastest = max(fastest, h.speed) } }
        _ = await until(5) { look(); return false }
        let half = dl.progress[other.ref.key] ?? -1
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil); await sleep(2.5)
        let there = dl.progress[other.ref.key] ?? -1, failure = dl.lastFailure
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        let done = await until(60) { look(); says(other.ref); return dl.record(other.ref)?.isDone == true } != nil
        // (How far it is after five seconds is up to the Mac.)
        check(done && most >= 3 && fastest > 1.1e7 && abs((dl.record(other.ref)?.bytes ?? 0) - whole) < whole / 10, "a download with several connections: \(String(format: "%d of them, %.0f MB/s, %.0f %% there after five seconds, %.0f %% while the app was away, done after %.0f s", most, fastest / 1e6, half * 100, there * 100, Date().timeIntervalSince(began))) (\(dl.record(other.ref)?.failure ?? "") {\(failure)}) \(said)")
        await set("limit=1&linger=100000&rate=0")
        model.playMovie(other); await moving("what came in several pieces plays")
        player?.seek(toFraction: 0.7); await moving("skip in it")
        model.closePlayer()
        await set("limit=1&linger=100000")
        model.playMovie(film); await moving("download plays offline")
        player?.seek(toFraction: 0.6); await moving("skip in a download")
        model.closePlayer()
        await offline(model)
        await set("linger=1")
    }
    /// A channel in 4K over a line that's too thin for it, and the same channel in HD.
    private static func lighter(_ model: AppModel) async {
        await set("limit=1&linger=0.3")
        guard let all = model.live.value?.channels, let big = all.first(where: { $0.name.hasPrefix("Wild Earth ") }) else { return check(false, "a channel that's there three times") }
        model.playChannel(big, context: [big, all[0]]); await moving("a channel that's there three times")
        let found = await until(10) { player?.versions.isEmpty == false }
        check(found != nil && player?.versions.map(\.called) == ["4K", "Normal", "HD"], "its versions: \((player?.versions ?? []).map(\.called))")
        await set("line=0.7")
        let slow = await until(120) { player?.lighter != nil }
        let said = "\(player?.struggle?.words ?? "-"): \(player?.lighter?.called ?? "-")"
        await set("line=0")
        check(slow != nil && player?.lighter?.called == "HD", "it comes in too slowly, and a lighter one is offered after \(Int(slow ?? -1)) s: \(said)")
        if let v = player?.lighter, let i = model.panelItems([v.channel]).first { player?.playInstead(i) }
        await moving("the lighter one")
        check(player?.current?.title == "Wild Earth HD" && player?.versions.count == 3 && player?.struggle == nil && player?.items.count == 2, "it's in the other's place (\(player?.current?.title ?? "-"), \(player?.items.count ?? 0))")
        model.closePlayer()
        await set("linger=1")
    }
    /// What comes next: the episode after the one that's over, a new one when it comes out, and the next ones downloaded by themselves.
    private static func following(_ model: AppModel) async {
        let dl = DownloadManager.shared
        guard let s = model.series.value?.series.first else { return check(false, "a series") }
        await set("limit=1&linger=0.3&rate=0&more=0")
        model.closePlayer(); model.history = []; model.nexts = [:]
        model.ensureSeasons(s, force: true); _ = await until(20) { model.seasons[s.id]?.value != nil }
        let all = (model.seasons[s.id]?.value ?? []).flatMap(\.episodes)
        guard all.count > 3 else { return check(false, "its episodes") }
        func first() -> String { model.goingOn.first.map { "\($0.why) \($0.entry.ref.id)" } ?? "-" }
        func watched(_ i: Int) async {
            model.playEpisode(s, all: model.seasons[s.id]?.value ?? [], all[i]); await moving("episode \(i + 1)")
            player?.seek(toFraction: 0.97); await sleep(4); model.closePlayer()
        }
        await watched(0)
        check(await until(10) { first() == "next \(all[1].ref.id)" } != nil, "the next episode is under Continue watching (\(first()))")
        if let g = model.goingOn.first { model.playEntry(g.entry); await moving("it plays from there"); check(player?.current?.ref.id == all[1].ref.id, "and it's the right one"); model.closePlayer() }
        await watched(all.count - 1)
        check(await until(10) { model.nexts[s.id]?.after == all.last?.ref.key } != nil && model.goingOn.isEmpty, "after the last one there's nothing (\(first()))")
        await set("more=1"); model.updateContent()
        check(await until(60) { first().hasPrefix("new ") } != nil && model.goingOn.first?.entry.subtitle.hasSuffix("S2 E4") == true, "a new one has come out (\(first()), \(model.goingOn.first?.entry.subtitle ?? "-"))")
        _ = await until(30) { !model.updating && model.opening == nil }
        if let g = model.goingOn.first { model.setAside(g) }; check(model.goingOn.isEmpty, "taken away")
        // The next one is downloaded while this one plays from the phone.
        dl.deleteAll(); model.setKeepsNext(1); model.download(s, [all[0]])
        check(await until(90) { dl.record(all[0].ref)?.isDone == true } != nil, "an episode is downloaded")
        model.playEpisode(s, all: model.seasons[s.id]?.value ?? [], all[0]); await moving("it plays from the phone")
        let took = await until(150) { dl.record(all[1].ref)?.isDone == true }
        check(took != nil && dl.records.count == 2, "meanwhile the next one is downloaded, and no more: after \(Int(took ?? -1)) s (\(dl.records.map { "\($0.title) \($0.isDone ? "done" : $0.isQueued ? "queued" : "\(Int((dl.progress[$0.id] ?? -1) * 100)) %") \($0.failure)" }) {\(dl.lastFailure)})")
        model.closePlayer(); model.setKeepsNext(0); dl.deleteAll()
        await set("more=0&linger=1")
    }

    /// The first and the third episode of a series are downloaded, and then there's no internet: one follows the other.
    private static func offline(_ model: AppModel) async {
        let dl = DownloadManager.shared
        guard let s = model.series.value?.series.first else { return check(false, "a series") }
        await set("limit=1&linger=0.3&rate=0")
        model.ensureSeasons(s); _ = await until(20) { model.seasons[s.id]?.value != nil }
        let all = (model.seasons[s.id]?.value ?? []).flatMap(\.episodes)
        guard all.count > 2 else { return check(false, "its episodes") }
        model.download(s, [all[0], all[2]])
        let there = await until(90) { [all[0], all[2]].allSatisfy { dl.record($0.ref)?.isDone == true } }
        let line = Kept.lines(dl.records).first { $0.id == s.id }
        check(there != nil && line?.records.map(\.id) == [all[0].ref.key, all[2].ref.key], "two episodes are downloaded, and together on the page (\(dl.records.map { $0.failure }) {\(dl.lastFailure)})")
        await set("down=1"); model.seasons = [:]
        guard let first = dl.record(all[0].ref) else { return }
        model.playDownload(first); await moving("a downloaded episode without internet")
        let known = await until(45) { player?.items.count == 2 }
        player?.seek(toFraction: 0.97)
        let next = await until(60) { player?.current?.ref.key == all[2].ref.key }
        await moving("the next downloaded episode follows by itself, without internet")
        check(known != nil && next != nil && Kept.watched(dl.records, model.history).map(\.id) == [all[0].ref.key], "it was the third, and the first counts as watched")
        model.closePlayer()
        await set("down=0")
        dl.delete([all[0].ref, all[2].ref])
        check(!dl.records.contains { $0.parentId == s.id }, "both are deleted at once")
    }

    /// How big films are, before any of them is fetched.
    private static func sizes(_ model: AppModel, _ films: [Movie]) async {
        let dl = DownloadManager.shared; dl.deleteAll(); model.closePlayer()
        await set("limit=1&linger=0.3&rate=2e7")
        guard let p = model.activePlaylist, let f = films.first(where: { $0.ref.id == "100" }), let quiet = films.first(where: { $0.ref.id == "101" }) else { return check(false, "films to look at") }
        _ = try? await model.repo.auth(p, .fresh)
        model.ensureMovieInfo(f); model.ensureMovieInfo(quiet)
        _ = await until(10) { model.weight(f) > 0 && model.movieInfo[quiet.id]?.extras.genre.isEmpty == false }
        check(Weight.words(model.weight(f)) == "3.5 GB" && model.weight(quiet) == 0, "the provider says how big one film is (\(Weight.words(model.weight(f)))), and of another it doesn't")
        await model.weigh(quiet)
        check(model.weight(quiet) == 0 && model.connections == 1, "with a single connection the server isn't asked")
        await set("limit=4"); _ = try? await model.repo.auth(p, .fresh)
        await model.weigh(quiet); let asked = model.weight(quiet)
        check(asked > 5_000_000, "with one to spare it is: \(asked) bytes")
        model.download(PlayItem(ref: quiet.ref, title: quiet.name, image: quiet.poster))
        _ = await until(60) { dl.record(quiet.ref)?.isDone == true }
        check(dl.record(quiet.ref)?.bytes == asked, "and that's how big it is: \(dl.record(quiet.ref)?.bytes ?? -1)")
        // One that nothing is known of: it's said as soon as the first of it is there.
        guard let other = films.first(where: { $0.ref.id == "102" }) else { return }
        await set("rate=1e6"); model.toast = nil
        model.download(PlayItem(ref: other.ref, title: other.name, image: other.poster))
        let said = await until(6) { model.toast != nil }
        check(said != nil && model.weight(other) > 5_000_000 && model.toast?.text.contains(Weight.words(model.weight(other))) == true, "how big another is is said after \(String(format: "%.1f", said ?? -1)) s: \(model.toast?.text ?? "")")
        dl.cancel(other.ref); await sleep(0.5)
        model.weighs(f.ref.key, 900_000_000_000_000); model.toast = nil
        model.download(PlayItem(ref: f.ref, title: f.name, image: f.poster)); await sleep(0.3)
        check(model.toast?.isError == true && dl.record(f.ref) == nil, "one that there's no room for isn't begun: \(model.toast?.text ?? "")")
        // Watched, and then it's known too.
        await set("rate=0"); dl.deleteAll()
        guard let seen = films.first(where: { $0.ref.id == "103" }) else { return }
        model.playMovie(seen); await moving("a film whose size isn't known")
        let n = await until(20) { model.weights[seen.ref.key] != nil }
        check(n != nil && (model.weights[seen.ref.key] ?? 0) > 5_000_000, "it's known from playing it: \(model.weights[seen.ref.key] ?? -1) bytes, and the details say \(Weight.words(player?.riggy.facts?.whole ?? 0))")
        model.closePlayer()
    }

    /// Only some countries of a huge playlist.
    private static func lands(_ model: AppModel) async {
        await set("big=1&vip=1&limit=4&linger=0.3&rate=0")
        guard let p = model.activePlaylist else { return }
        model.refreshPlaylist(p)
        let there = await until(90) { (model.liveShown.value?.channels.count ?? 0) > 50_000 }
        guard there != nil, let all = model.live.value else { return check(false, "a huge playlist") }
        model.ensureMovies(); model.ensureSeries()
        _ = await until(90) { (model.moviesShown.value?.movies.count ?? 0) > 50_000 && (model.seriesShown.value?.series.count ?? 0) > 10_000 && model.manyLands != nil }
        check((model.manyLands?.lands ?? 0) >= 6, "\(model.manyLands?.channels ?? 0) channels from \(model.manyLands?.lands ?? 0) countries: it's asked which of them are wanted")
        var t = Date(); let lands = await model.landsThere()
        let uk = lands.first { $0.code == "GB" }?.channels ?? 0
        check(uk > 100, "counted in \(String(format: "%.2f", Date().timeIntervalSince(t))) s: \(lands.filter { !$0.along }.prefix(8).map { "\(Lands.name($0.code)) \($0.channels)" }), along \(lands.filter(\.along).map(\.code))")
        t = Date(); model.setLands(["GB", ""]); let held = Date().timeIntervalSince(t)
        let shown = await until(20) { (model.liveShown.value?.channels.count ?? .max) < all.channels.count && (model.moviesShown.value?.movies.count ?? .max) < (model.movies.value?.movies.count ?? 0) }
        let some = model.liveShown.value, films = model.moviesShown.value
        check(shown != nil && some?.groups.allSatisfy { ["GB", "~EN", ""].contains(Lands.of($0)) } == true && (some?.channels.count ?? 0) >= uk, "the United Kingdom's: \(some?.channels.count ?? 0) channels in \(some?.groups.count ?? 0) of \(all.groups.count) categories, after \(String(format: "%.2f", shown ?? -1)) s, and the screen stood still for \(Int(held * 1000)) ms")
        check(films?.groups.isEmpty == false && films?.groups.contains { ["DE", "FR", "NL"].contains(Lands.of($0)) } == false, "and films in English: \(films?.movies.count ?? 0) in \(films?.groups.count ?? 0) categories")
        check(model.manyLands == nil && model.repo.loadSettings().landsOf[p.id] == ["GB", ""], "it's kept, and not asked again")
        let before = some?.channels.count
        model.refreshPlaylist(p)
        let again = await until(90) { model.liveShown.value != nil && !model.live.isLoading }
        check(again != nil && model.liveShown.value?.channels.count == before, "the same after the lists were fetched anew: \(model.liveShown.value?.channels.count ?? 0)")
        model.setLands(nil)
        let whole = await until(20) { model.liveShown.value?.channels.count == model.live.value?.channels.count }
        check(whole != nil, "all of them again")
        await set("big=0&vip=0"); model.refreshPlaylist(p)
        _ = await until(60) { (model.live.value?.channels.count ?? 0) < 100 && model.live.value != nil }
    }

    /// Three films are begun, and the app is left with one of them half done. Then whoever runs this ends the app (see `closed` in Tests/engine/run_ios.py).
    private static func leaving(_ model: AppModel, _ films: [Movie]) async {
        await set("limit=4&linger=0.3&rate=5e6")
        let dl = DownloadManager.shared
        for f in films[1...3] { model.download(PlayItem(ref: f.ref, title: f.name, image: f.poster)) }
        let half = await until(40) { (dl.progress[films[1].ref.key] ?? 0) > 0.3 }
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil); await sleep(4)
        check(half != nil && dl.isBusy && films[1...3].allSatisfy { dl.record($0.ref)?.isDone == false }, "three films are begun, and the app is left with \(Int((dl.progress[films[1].ref.key] ?? 0) * 100)) % of the first")
    }
    /// The same with a single connection, and somebody uses another app until they're there. (Whoever runs this opens one at "GO".)
    private static func away(_ model: AppModel, _ films: [Movie]) async {
        await set("limit=1&linger=0.3&rate=6e6")
        let dl = DownloadManager.shared, three = films[1...3]
        for f in three { model.download(PlayItem(ref: f.ref, title: f.name, image: f.poster)) }
        _ = await until(40) { (dl.progress[films[1].ref.key] ?? 0) > 0.3 }
        func there() -> Int { three.filter { dl.record($0.ref)?.isDone == true }.count }
        note("GO")
        let went = await until(60) { UIApplication.shared.applicationState == .background }, t = Date()
        while UIApplication.shared.applicationState == .background { await sleep(0.2) }
        let gone = Date().timeIntervalSince(t), before = there()
        note("      \(before) of them were there when the app was opened again after \(Int(gone)) s, going on was \(Continued.shared.isOn ? "still" : "not") allowed")
        let rest = await until(90) { there() == 3 }
        check(went != nil && before > 0 && rest != nil, "three films while another app is used: \(before) there after \(Int(gone)) s, all \(String(format: "%.0f", rest ?? -1)) s later (\(dl.records.map { $0.failure }) {\(dl.lastFailure)})")
    }
    /// The app is opened again after iOS has fetched the rest.
    private static func returning(_ model: AppModel) async {
        let dl = DownloadManager.shared, t = Date()
        let all = await until(90) { dl.records.count == 3 && dl.records.allSatisfy { $0.isDone } }
        let took = Date().timeIntervalSince(t)
        _ = await until(20) { model.movies.value != nil }
        var had = 0
        if let d = try? await Http.data(server! + "/_stats"), let j = try? J.parse(d) { had = j["films"].int(0) }
        let whole = Int(dl.totalBytes)
        check(all != nil && had < whole * 11 / 10, "what iOS fetched while the app was closed is there: \(dl.records.filter { $0.isDone }.count) of \(dl.records.count) films after \(String(format: "%.1f", took)) s, \(had / 1_000_000) MB fetched for \(whole / 1_000_000) (\(dl.records.map { $0.failure }) {\(dl.lastFailure)})")
        await set("limit=1&rate=0")
        guard let r = dl.records.last else { return }
        model.playDownload(r); await moving("a film that iOS finished plays")
        player?.seek(toFraction: 0.8); await moving("skip near its end")
        model.closePlayer()
    }

    /// Channels as HLS: from the provider, and from a list of somebody's own, in several qualities and over https. And Apple's player, which
    /// takes over where ours can't.
    private static func inPieces(_ model: AppModel, _ chans: [Channel]) async {
        struct Told: Decodable { var hls: [String: Int]; var strangers: Int }
        func told() async -> Told { ((try? await Http.data(server! + "/_stats")).flatMap { try? JSONDecoder().decode(Told.self, from: $0) }) ?? Told(hls: [:], strangers: -1) }
        func own(_ address: String, _ name: String) -> Channel { var c = chans[0]; c.name = name; c.ref.id = name; c.ref.directUrl = address; return c }
        let safe = server!.replacingOccurrences(of: "http://", with: "https://").replacingOccurrences(of: ":8799", with: ":8800")
        _ = try? await Http.data(server! + "/_reset")
        model.setLiveFormat(.hls)
        _ = await until(20) { model.live.value != nil }
        model.playChannel(chans[1], context: chans); await moving("HLS: a channel of the provider's")
        check(player?.riggy.facts?.format == "hls", "HLS: \(player?.riggy.facts?.format ?? "-")")
        model.playChannel(chans[2], context: chans); await moving("HLS: the next one")
        model.setLiveFormat(.auto)
        _ = await until(20) { model.live.value != nil }
        for (a, name) in [(safe + "/hls/catchup/live.m3u8", "over https"), (safe + "/hls/catchup/master.m3u8", "over https in three qualities")] {
            _ = try? await Http.data(server! + "/_reset")
            let c = own(a, name); model.playChannel(c, context: [c]); await moving("HLS: \(name)")
            let t = await told(); check(t.hls.count == 1 && t.strangers == 0 && player?.usingAlt == true, "HLS: one quality is fetched, \(t.hls), \(t.strangers) without a name")
        }
        // By Apple's own, large and small. (Whoever runs this takes a picture at "GO".)
        func look() async { note("GO"); await sleep(5) }
        model.setPlayerEngine(.standard)
        let c = own(server! + "/hls/catchup/master.m3u8", "Apple's player"); model.playChannel(c, context: [c])
        let on = await until(25) { player?.usingAV == true && player?.playing == true && (player?.positionMs ?? 0) > 0 }, a = player?.positionMs ?? 0; await sleep(3); let went = (player?.positionMs ?? 0) - a
        check(on != nil && went > 1500 && went < 4500, "HLS: Apple's player plays it as well (\(String(format: "%.1f", on ?? -1)) s, clock +\(went) ms, \(player?.errorDetail ?? ""))")
        await look(); model.playerMini = true; await sleep(1); await look(); model.playerMini = false
        // For AirPlay it takes over in the middle of a film, and goes on where it was.
        model.setPlayerEngine(.riggy)
        if let f = model.movies.value?.movies.first(where: { $0.ref.ext == "mp4" }), let mkv = model.movies.value?.movies.first(where: { $0.ref.ext == "mkv" }) {
            model.playMovie(mkv); await moving("a film in MKV"); check(player?.fitsAirPlay == false, "that's nothing for AirPlay")
            model.playMovie(f); await moving("a film in MP4"); player?.seek(toFraction: 0.4); await moving("skip in it")
            // (Apple's player would like several connections. Where there's only one it's tried again, and if it still can't, ours goes on.)
            var was = player?.positionMs ?? 0; check(player?.fitsAirPlay == true, "that can go to a TV"); player?.forAirPlay()
            await sleep(3); let back = await until(60) { player?.playing == true && player?.buffering == false }, there = player?.positionMs ?? 0
            check(back != nil && abs(there - was) < 12_000, "a provider that allows one connection: \(player?.usingAV == true ? "Apple's" : "ours") goes on after \(String(format: "%.0f", back ?? -1)) s, from \(was / 1000) to \(there / 1000) s")
            await set("limit=4&linger=0.3"); model.closePlayer(); await sleep(1); model.playMovie(f); await moving("the film again"); player?.seek(toFraction: 0.4); await moving("skip in it")
            was = player?.positionMs ?? 0; player?.forAirPlay()
            let on = await until(25) { player?.usingAV == true && player?.playing == true && player?.buffering == false }; await sleep(2); let a = player?.positionMs ?? 0; await sleep(3); let went = (player?.positionMs ?? 0) - a
            check(on != nil && went > 1500 && went < 4500 && abs(a - was) < 9_000 && player?.fitsAirPlay == false, "for AirPlay it goes on in Apple's player: from \(was / 1000) to \(a / 1000) s, clock +\(went) ms"); await look()
            model.playMovie(mkv); await moving("the next film is ours again"); await set("limit=1&linger=1")
        }
        model.setPlayerEngine(.standard)
        // And what neither it nor ours is asked for: VLC. (It gives up at once where another connection isn't over yet.)
        await set("limit=4&linger=0.3"); model.closePlayer(); await sleep(1)
        model.playChannel(chans[1], context: chans)
        func byVlc() -> Bool { player?.usingAlt == false && player?.usingAV == false && player?.playing == true && player?.buffering == false && player?.error == nil }
        let live = await until(25, byVlc); await sleep(3)
        check(live != nil && byVlc(), "the standard player: a channel (\(String(format: "%.1f", live ?? -1)) s, \(player?.errorDetail ?? ""))"); await look()
        if let f = model.movies.value?.movies.first(where: { $0.ref.ext == "mkv" }) {
            model.playMovie(f)
            let film = await until(25) { byVlc() && (player?.durationMs ?? 0) > 0 }; await sleep(2)
            player?.seek(toFraction: 0.5); await sleep(5); let b = player?.positionMs ?? 0; await sleep(3); let went = (player?.positionMs ?? 0) - b, half = (player?.durationMs ?? 0) / 2
            check(film != nil && byVlc() && went > 1500 && went < 4500 && abs(b - half) < 30_000, "the standard player: a film (\(String(format: "%.1f", film ?? -1)) s), at \(b / 1000) s of \(half / 500), clock +\(went) ms"); await look()
        }
        model.setPlayerEngine(.riggy); model.closePlayer(); await set("limit=1&linger=1")
    }

    /// A programme from catch-up is kept on the phone, and is a film like any other from then on.
    private static func tape(_ model: AppModel, _ chans: [Channel]) async {
        await set("limit=1&linger=0.5&rate=2e7")
        guard let c = chans.first(where: \.hasCatchup) else { return check(false, "a channel with catch-up") }
        model.ensureCatchup(c); _ = await until(20) { model.catchup(for: c).value != nil }
        // (The pretend provider's recordings are ten minutes long, from every full ten minutes.)
        let all = (model.catchup(for: c).value ?? []).filter { $0.stop < nowMs() }.sorted { $0.start > $1.start }
        guard let p = all.first(where: { $0.start % 600_000 == 0 && Catchup.durationMinutes($0) <= 30 }) ?? all.first, var item = model.catchupItem(c, p) else { return check(false, "one of its recordings") }
        var parts = item.ref.id.components(separatedBy: "|"); if parts.count > 2 { parts[2] = "10" }; item.ref.id = parts.joined(separator: "|")
        let dl = DownloadManager.shared; dl.deleteAll()
        check(model.keepsTapes(c), "\(model.shownName(c))'s recordings can be kept: \(item.title), \(item.ref.id)")
        model.download(item)
        var said: [String] = []
        let t = await until(60) { if dl.progress[item.ref.key] ?? -1 > 0, said.last != dl.saying(item.ref.key) { said.append(dl.saying(item.ref.key)) }; return dl.record(item.ref)?.isDone == true || dl.record(item.ref)?.failure.isEmpty == false }
        guard let r = dl.record(item.ref), r.isDone else { return check(false, "it's kept: \(dl.record(item.ref)?.failure ?? "-")") }
        check(t != nil && r.bytes > 10_000_000, "it's kept after \(Int(t ?? -1)) s, \(r.bytes / 1_000_000) MB\(r.minutes.map { ", \($0) min" } ?? ""): \(said.prefix(2)) … \(said.last ?? "-")")
        _ = try? await Http.data(server! + "/_reset")
        model.playDownload(r); await moving("it plays from the phone"); check(player?.isCatchup == false && player?.canSeek == true && abs((player?.durationMs ?? 0) - 600_000) < 60_000, "like a film: \((player?.durationMs ?? 0) / 1000) s long")
        player?.seek(toFraction: 0.5); await moving("a skip in it"); check(abs((player?.positionMs ?? 0) - (player?.durationMs ?? 0) / 2) < 12_000, "to its middle: \((player?.positionMs ?? 0) / 1000) s")
        player?.seek(bySeconds: 30); await moving("half a minute on")
        struct Told: Decodable { var connections: Int }
        let n = (try? await Http.data(server! + "/_stats")).flatMap { try? JSONDecoder().decode(Told.self, from: $0) }?.connections ?? -1; check(n == 0, "and the provider isn't asked for anything (\(n))")
        model.closePlayer(); model.section = .downloads; await sleep(2); note("GO"); await sleep(4)
        dl.deleteAll(); model.section = .home; await set("limit=1&linger=1&rate=0")
    }

    /// What Siri, a shortcut or the iPhone's search asks for.
    private static func asked(_ model: AppModel, _ chans: [Channel], _ films: [Movie]) async {
        note("      its shortcuts: \(RiggyShortcuts.appShortcuts.count), what's said about them: \(FileManager.default.fileExists(atPath: Bundle.main.bundlePath + "/Metadata.appintents/extract.actionsdata") ? "there" : "MISSING")")
        model.clearFavourites(); Speech.shared.forget()
        for i in [4, 2] { model.toggleFavourite(chans[i]) }
        let group = chans.first { $0.group != chans[2].group && $0.group != chans[4].group }?.group ?? ""
        model.setPin(Belongings.code); model.setLocked(.live, group, true)
        let there = await until(20) { Speech.shared.names().contains { $0.key == chans[2].ref.key && $0.mine > 0 } }
        let names = Speech.shared.names(), locked = chans.filter { $0.group == group }
        check(there != nil && names.count > 5, "\(names.count) of \(chans.count) channels are known to Siri after \(String(format: "%.1f", there ?? -1)) s")
        check(!locked.isEmpty && locked.allSatisfy { c in !names.contains { $0.key == c.ref.key } }, "none of the \(locked.count) that are locked")
        let q = ChannelQuery(), mine = (try? await q.suggestedEntities()) ?? [], c = chans.first { !$0.isIn(group) && !Names.isHeading($0.name) && $0.id != chans[2].id } ?? chans[2]
        check(mine.count >= 2 && Set(mine.prefix(2).map(\.name)) == Set([4, 2].map { model.shownName(chans[$0]) }), "the favourites come first: \(mine.prefix(3).map(\.name))")
        let hits = (try? await q.entities(matching: model.shownName(c).lowercased())) ?? []
        check(hits.first?.name == model.shownName(c), "“\(model.shownName(c).lowercased())” is \(hits.first.map { "\($0.name) (\($0.group))" } ?? "nothing")")
        guard let e = hits.first else { return }
        let back = (try? await q.entities(for: [e.id]))?.first; check(back?.name == e.name && back?.id == e.id, "a shortcut that was made with it still knows it")
        Wish.make("watch\n" + e.id); await moving("asked for a channel"); check(player?.current?.ref.key == c.ref.key, "it's that one: \(player?.current?.title ?? "-")")
        model.closePlayer(); await sleep(1)
        Wish.make("watch\n\(c.ref.playlistId)|live|987654\n" + e.name); await moving("the provider gave it another number"); check(player?.current.map { model.shownName(chans.first { $0.ref.key == player?.current?.ref.key } ?? chans[0]) == e.name || $0.ref.key == c.ref.key } == true, "it's found by its name")
        model.closePlayer(); await sleep(1)
        Wish.make("resume"); await moving("carry on"); check(player?.current?.ref.key == c.ref.key, "with what was on last"); model.closePlayer(); await sleep(1)
        Wish.make("look\nnews"); await sleep(3); check(model.section == .search && model.lookUp == nil, "the Search page is open"); note("GO"); await sleep(4)
        if let f = films.first { Wish.make("item\nmovie\n" + f.ref.key); await sleep(2); check(model.visiting?.id == f.ref.key, "a film from the iPhone's search opens its page"); note("GO"); await sleep(4); model.playMovie(f); await moving("which plays"); check(model.visiting == nil, "and gives way to the player"); model.closePlayer() }
        model.section = .home; model.parentalUnlocked = true; model.setLocked(.live, group, false); model.removePin(); await sleep(1)
    }

    /// A playlist that's on another device of the same person is offered here, and what's here is offered there.
    private static func others(_ model: AppModel) async {
        guard let here = model.playlists.first else { return check(false, "a playlist") }
        func said() -> [Offer] { PlaylistCloud.all() ?? [] }
        model.meetOthers()
        check(await until(8) { said().contains { $0.by == AppModel.myName && $0.id == here.id } } != nil, "what's here is told to the other devices")
        var same = here; same.id = "pad0"; model.pretendOther(same); model.meetOthers(); await sleep(2)
        check(model.offers.isEmpty, "the same login on the iPad isn't offered")
        model.pretendOther(Playlist(id: "pad", name: "Cabin TV", type: .m3uUrl, source: server! + "/art/list.m3u")); model.section = .playlists; model.meetOthers()
        check(await until(8) { model.offers.count == 1 } != nil, "another one is: \(model.offers.map { "\($0.playlist?.name ?? "?") on your \($0.on)" })"); await sleep(1); note("GO"); await sleep(3)
        if let o = model.offers.first { await model.take(o) }
        guard let new = model.playlists.first(where: { $0.name == "Cabin TV" }) else { return check(false, "one touch, and it's here: \(model.toast?.text ?? "-")") }
        await sleep(1.5); check(model.offers.isEmpty && model.playlists.count == 2 && model.activePlaylist?.id == here.id, "one touch, and it's here too; what was in use still is")
        model.selectPlaylist(new); check(await until(12) { model.live.value?.channels.count == 5 } != nil, "its channels: \(model.live.value?.channels.count ?? 0)")
        model.selectPlaylist(here); _ = await until(20) { (model.live.value?.channels.count ?? 0) > 8 }
        model.deletePlaylist(new); await sleep(1.5); model.meetOthers(); await sleep(2)
        check(model.offers.isEmpty && !said().contains { $0.playlist?.name == "Cabin TV" }, "deleted, it isn't offered here or there any more")
        model.setWithOthers(false); await sleep(1.5); check(!said().contains { $0.by == AppModel.myName }, "turned off, nothing of this device is there")
        model.setWithOthers(true); check(await until(8) { said().contains { $0.by == AppModel.myName } } != nil, "and on again it is")
        model.section = .home; model.ensureMovies(); model.ensureSeries()
        _ = await until(20) { model.movies.value != nil && model.series.value != nil && model.epg.value != nil }
        // Something that was begun on the iPad.
        if let f = model.movies.value?.movies.last {
            var e = PlayItem(ref: f.ref, title: f.name, subtitle: f.year, image: f.poster).entry; e.positionMs = 240_000; e.durationMs = 900_000
            model.pretendOther(watched: e, of: here); model.meetOthers()
            check(await until(8) { model.goingOn.first?.entry.ref.key == f.ref.key } != nil, "a film that was begun on the iPad stands first under Continue watching: \(model.goingOn.first?.entry.title ?? "-")")
            if let g = model.goingOn.first { model.playEntry(g.entry); await moving("it goes on here"); check((player?.positionMs ?? 0) > 235_000 && (player?.positionMs ?? 0) < 300_000, "from where it was there: \((player?.positionMs ?? 0) / 1000) s"); await sleep(3); model.closePlayer() }
            check(await until(12) { PlaylistCloud.midway().contains { $0.by == AppModel.myName && $0.all.first?.entry.ref.id == f.ref.id && ($0.all.first?.entry.positionMs ?? 0) > 240_000 } } != nil, "and how far it is now is told to the iPad")
            // In a locked category it's nobody else's business.
            func shown() -> Bool { model.visibleHistory.contains { $0.ref.key == f.ref.key } }
            model.setPin(Belongings.code); model.setLocked(.movie, f.group, true); await sleep(1)
            check(!shown(), "in a locked category it isn't shown here any more"); let all = model.movies; model.movies = .loading; await sleep(0.5)
            check(!shown() && model.history.contains { $0.ref.key == f.ref.key }, "not before the list has come either"); model.movies = all; model.meetOthers()
            check(await until(10) { !PlaylistCloud.midway().contains { $0.by == AppModel.myName && $0.all.contains { $0.entry.ref.id == f.ref.id } } } != nil, "nor is it told to the iPad")
            model.setLocked(.movie, f.group, false); model.removePin(); await sleep(1); check(shown(), "unlocked, it's there again")
            if let e = model.history.first(where: { $0.ref.key == f.ref.key }) { model.forget(e) }
            await sleep(3); check(!shown(), "taken out of the list, the iPad doesn't bring it back")
        }
        model.pretendOther(nil)
    }

    /// The phone's screen is on a television: the picture goes there and comes back, and nothing stops because of it.
    private static func television(_ model: AppModel, _ chans: [Channel], _ films: [Movie]) async {
        let tv = Television.shared
        func here() -> Bool { player.map { $0.riggy.view.window != nil && !tv.showsPicture && tv.player == nil } ?? false }
        func there() -> Bool { tv.showsPicture && tv.player === player }
        /// It goes on by itself: the clock runs, and nobody had to wait.
        func goesOn(_ what: String) async {
            let x = player?.riggy.timeMs ?? 0, stops = player?.riggy.facts?.stops ?? 0; await sleep(3)
            let went = (player?.riggy.timeMs ?? 0) - x
            check(went > 2300 && went < 4200 && player?.buffering == false && player?.riggy.facts?.stops == stops, "\(what): it goes on, clock +\(went) ms, \((player?.riggy.facts?.stops ?? 0) - stops) stops")
        }
        _ = try? await Http.data(server! + "/_reset")
        model.setFillsTv(true); tv.pretend(false)
        model.playChannel(chans[1], context: chans); await moving("a channel"); await sleep(3)
        check(here(), "without a television the picture is on the phone")
        tv.pretend(true); await sleep(0.3); check(there(), "it's on the television"); await goesOn("on the way there"); note("GO"); await sleep(4)
        player?.next(); await moving("the next channel"); check(there(), "the next channel is there too")
        model.playerMini = true; await sleep(1); check(there(), "also while the phone shows something else"); await goesOn("while the phone shows something else"); note("GO"); await sleep(4)
        model.playerMini = false; await sleep(1)
        player?.togglePause(); await sleep(2); check(player?.playing == false && there(), "it stands still"); player?.togglePause(); await moving("and goes on")
        tv.pretend(false); await sleep(0.3); check(here(), "without the television the picture is back on the phone"); await goesOn("on the way back"); note("GO"); await sleep(4)
        // While it stands still.
        player?.togglePause(); await sleep(1); tv.pretend(true); await sleep(1.5); check(there() && player?.playing == false, "it goes there while it stands still"); note("GO"); await sleep(4)
        player?.togglePause(); await moving("and plays there")
        // A film, with skips; and one after the other.
        if let f = films.first(where: { $0.ref.ext == "mkv" }) ?? films.first, let g = films.first(where: { $0.ref.key != f.ref.key }) {
            model.playMovie(f); await moving("a film"); check(there(), "a film goes there at once")
            player?.seek(toFraction: 0.5); await moving("a skip in it"); check(there(), "and stays there")
            tv.pretend(false); await sleep(0.3); check(here(), "the film comes back"); await goesOn("the film")
            tv.pretend(true); await sleep(0.3); model.playMovie(g); await moving("another film"); check(there(), "another film is there too")
        }
        model.setFillsTv(false); await sleep(1.2); check(here(), "when it isn't wanted there it's on the phone")
        model.setFillsTv(true); await sleep(1); check(there(), "and there again when it is")
        model.closePlayer(); await sleep(2); check(tv.player == nil && !tv.showsPicture, "with nothing on, the television shows the phone")
        model.playChannel(chans[0], context: chans); await moving("a channel again"); check(there(), "and is filled again")
        model.closePlayer(); tv.pretend(false); await sleep(1)
        struct Told: Decodable { var refused: Int }
        let t = (try? await Http.data(server! + "/_stats")).flatMap { try? JSONDecoder().decode(Told.self, from: $0) }
        // (It notices late that a connection is over, and later still on a busy Mac.)
        check((t?.refused ?? 99) < 30, "the provider had to refuse \(t?.refused ?? -1)")
    }

    /// The version that's in the App Store was used for a while, and this one was installed over it (see `update` in Tests/engine/run_ios.py).
    private static func updated(_ model: AppModel) async {
        Belongings(model).write("kept-new.json")
        if DemoMode.value("-provider") == "down" {
            // What there is to see comes from what the version before had saved.
            model.ensureMovies(); model.ensureSeries()
            let all = await until(15) { model.live.value != nil && model.movies.value != nil && model.series.value != nil }
            check(all != nil, "the provider doesn't answer, and its lists are there after \(String(format: "%.1f", all ?? -1)) s: \(model.live.value?.channels.count ?? 0) channels, \(model.movies.value?.movies.count ?? 0) films, \(model.series.value?.series.count ?? 0) series")
        }
        await set("limit=4&linger=0.3&rate=2e7&down=0")
        let dl = DownloadManager.shared
        note("      keychain \(Belongings(model).keychain), \(model.playlists.count) playlists, \(model.favourites.count) favourites, \(model.history.count) watched, layout \(model.settings.layout)")
        guard let p = model.activePlaylist, p.type == .xtream else { check(false, "the provider is still in use"); return }
        _ = await until(30) { model.live.value != nil }
        model.ensureMovies(); model.ensureSeries()
        _ = await until(30) { model.movies.value != nil && model.series.value != nil }
        guard let live = model.live.value, let films = model.movies.value, let shows = model.series.value else { check(false, "its lists come in"); return }

        // What was hidden and locked is still called the same.
        func group(_ key: String, _ kind: CategoryKind) -> String? { let a = "\(p.id)|\(kind.rawValue)|"; return key.hasPrefix(a) ? String(key.dropFirst(a.count)) : nil }
        let hidden = model.settings.hiddenGroups.compactMap { group($0, .live) }, locked = model.settings.lockedGroups.compactMap { group($0, .movie) }
        check(hidden.count == 1 && hidden.allSatisfy { live.groups.contains($0) && model.liveShown.value?.groups.contains($0) == false }, "a hidden category stays hidden: \(hidden)")
        check(locked.count == 1 && locked.allSatisfy { films.groups.contains($0) && model.moviesShown.value?.groups.contains($0) == false }, "a locked one stays locked: \(locked)")
        check(model.checkPin(Belongings.code) && !model.checkPin("1357"), "with the same PIN")
        model.parentalUnlocked = true
        check(locked.allSatisfy { model.moviesShown.value?.groups.contains($0) == true }, "which opens it")

        // Everything that was liked and watched is found in the new lists.
        let there = Set(live.channels.map(\.ref.key) + films.movies.map(\.ref.key) + shows.series.map(\.ref.key))
        let mine = model.favourites.filter { $0.ref.playlistId == p.id }, seen = model.history.filter { $0.ref.playlistId == p.id }
        check(mine.count == 6 && mine.allSatisfy { there.contains($0.ref.key) }, "\(mine.count) favourites are in the lists")
        check(seen.count == 4 && seen.filter { ![.episode, .catchup].contains($0.ref.kind) }.allSatisfy { there.contains($0.ref.key) }, "\(seen.count) that were watched are, too")
        if let e = seen.first(where: { $0.ref.kind == .live }) { model.playEntry(e); await moving("the channel that was on last") }
        if let e = seen.first(where: { $0.ref.kind == .movie }) {
            model.playEntry(e); await moving("the film that was begun")
            check(abs((player?.positionMs ?? 0) - 95_000) < 15_000, "goes on where it was: at \((player?.positionMs ?? 0) / 1000) s, it was at 95")
        }
        if let e = seen.first(where: { $0.ref.kind == .episode }) {
            model.playEntry(e); await moving("the episode that was begun")
            check(abs((player?.positionMs ?? 0) - 61_000) < 15_000 && shows.series.contains { $0.id == e.parentId }, "goes on where it was: at \((player?.positionMs ?? 0) / 1000) s, it was at 61")
        }
        if let e = seen.first(where: { $0.ref.kind == .catchup }) {
            model.playEntry(e); await moving("the recording that was begun")
            check(abs((player?.positionMs ?? 0) - 125_000) < 15_000, "goes on where it was: at \((player?.positionMs ?? 0) / 1000) s, it was at 125")
        }
        model.closePlayer()

        // One film had been saved, one was half there, and others may have waited.
        let begun = DemoMode.value("-begun").flatMap { Int($0) } ?? 1
        check(dl.records.count == 1 + begun, "\(dl.records.count) downloads: \(dl.records.map { "\($0.title) \($0.isDone ? "done" : "\(Int((dl.progress[$0.ref.key] ?? 0) * 100)) % \($0.failure)")" })")
        let t = Date(), all = await until(120) { dl.records.allSatisfy(\.isDone) }
        check(all != nil, "what was half there is finished after \(Int(Date().timeIntervalSince(t))) s (\(dl.records.map { $0.failure }) {\(dl.lastFailure)})")
        for r in dl.records where r.isDone { check(dl.localURL(r.ref) != nil, "\(r.title) is there, \(r.bytes / 1_000_000) MB"); model.playDownload(r); await moving("it plays") }
        model.closePlayer()

        // The lists of their own.
        for q in model.playlists where q.id != p.id {
            model.selectPlaylist(q)
            _ = await until(30) { model.live.value != nil }
            let c = model.live.value?.channels ?? [], f = model.favourites.filter { $0.ref.playlistId == q.id }
            check(c.count > 1 && f.count == 1 && f.allSatisfy { x in c.contains { $0.ref.key == x.ref.key } }, "\(q.name): \(c.count) channels, its favourite is one of them")
            if let e = f.first, let k = model.channel(for: e.ref) { model.playChannel(k, context: c); await moving("which plays"); model.closePlayer() }
        }
    }

    /// Somebody uses the app on one phone …
    private static func filled(_ model: AppModel) async {
        await set("limit=4&linger=0.3&dated=1")
        let e = await model.saveXtream(editing: nil, name: "My TV", server: server!, username: "u", password: "p", epgUrl: "")
        _ = await until(30) { model.live.value != nil }
        model.ensureMovies(); model.ensureSeries()
        _ = await until(30) { model.movies.value != nil && model.series.value != nil }
        guard let c = model.live.value?.channels, let f = model.movies.value?.movies, c.count > 8, f.count > 5 else { check(false, "a provider \(e ?? "")"); return }
        for x in c[1...3] { model.toggleFavourite(x) }
        model.toggleFavourite(f[1])
        for (x, at) in [(f[2], 95_000), (f[3], 200_000)] { let i = PlayItem(ref: x.ref, title: x.name, subtitle: x.year, image: x.poster); model.onStarted(i); model.onProgress(i, positionMs: at, durationMs: 600_000, final: true) }
        model.setPin(Belongings.code); model.setLayout(.classic); model.setUse24h(false)
        await sleep(2)
        check(model.playlists.count == 1 && model.favourites.count == 4 && model.history.count == 2, "a playlist, \(model.favourites.count) favourites, \(model.history.count) films that were begun")
        note("      \(SecureStore.report())")
        Belongings(model).write("kept-old.json")
    }
    /// … and opens it on the next (see `moved` in Tests/engine/run_ios.py).
    private static func moved(_ model: AppModel) async {
        if DemoMode.value("-nextPhone") == "late" {
            check(model.playlists.isEmpty && model.comesLater && model.section == .playlists, "the key isn't there yet: the app is as new, and says what's on its way")
            await sleep(2); note("GO"); await sleep(4)
            model.setRoomLight(false); await sleep(1)
            SecureStore.hides = false
            let t = await until(15) { !model.playlists.isEmpty }
            check(t != nil && !model.comesLater, "it comes, and \(String(format: "%.1f", t ?? -1)) s later everything is there")
        }
        note("      \(SecureStore.report()), \(model.playlists.count) playlists, \(model.favourites.count) favourites, \(model.history.count) watched, layout \(model.settings.layout)")
        Belongings(model).write("kept-new.json")
        let on = await until(30) { model.live.value != nil }
        check(on != nil && model.section == .home, "its channels are there after \(String(format: "%.1f", on ?? -1)) s"); await sleep(3); note("GO"); await sleep(4)
        if let e = model.history.first(where: { $0.ref.kind == .movie }) { model.playEntry(e); await moving("a film goes on"); check(abs((player?.positionMs ?? 0) - e.positionMs) < 15_000, "from where it was: \((player?.positionMs ?? 0) / 1000) s"); model.closePlayer() }
    }

    static func run(_ model: AppModel) async {
        guard let server else { return }
        Whereabouts.shared.model = model; Whereabouts.shared.start()
        if DemoMode.value("-testOnly") == "returning" { await returning(model); over(); return }
        if DemoMode.value("-testOnly") == "updated" { await updated(model); over(); return }
        if DemoMode.value("-testOnly") == "filled" { await filled(model); over(); return }
        if DemoMode.value("-testOnly") == "moved" { await moved(model); over(); return }
        note("engine: \(model.settings.playerEngine)")
        riggy_log_to(file.deletingLastPathComponent().appendingPathComponent("ffmpeg.log").path)
        if let e = await model.saveXtream(editing: nil, name: "Test TV", server: server.replacingOccurrences(of: "http://", with: "Http://"), username: "u", password: "p", epgUrl: "") { note("FAIL  login: \(e)"); over(); return }
        _ = await until(20) { model.live.value != nil }
        model.ensureMovies(); model.ensureSeries()
        _ = await until(20) { model.movies.value != nil && model.series.value != nil && model.epg.value != nil }
        guard let chans = model.live.value?.channels, let films = model.movies.value?.movies, chans.count > 8, films.count > 5 else { note("FAIL  catalogue"); over(); return }

        if DemoMode.value("-testOnly") == "damaged" { await damaged(model, chans); over(); return }
        if DemoMode.value("-testOnly") == "leaves" { await leaves(model, chans, films); over(); return }
        if DemoMode.value("-testOnly") == "anything" { await anything(model, chans, films); over(); return }
        // ("lists ": the same with UIKit looking for circles.)
        if DemoMode.value("-testOnly")?.hasPrefix("lists") == true { await lists(model, chans); over(); return }
        if DemoMode.value("-testOnly") == "lighter" { await lighter(model); over(); return }
        if DemoMode.value("-testOnly") == "following" { await following(model); over(); return }
        if DemoMode.value("-testOnly") == "hls" { await inPieces(model, chans); over(); return }
        if DemoMode.value("-testOnly") == "looks" { await looks(model, chans, films); over(); return }
        if DemoMode.value("-testOnly") == "simple" { await simple(model, chans, films); over(); return }
        if DemoMode.value("-testOnly") == "more" { await sizes(model, films); await lands(model); await others(model); await asked(model, chans, films); await tape(model, chans); await television(model, chans, films); over(); return }
        if DemoMode.value("-testOnly") == "tape" { await tape(model, chans); over(); return }
        if DemoMode.value("-testOnly") == "others" { await others(model); over(); return }
        if DemoMode.value("-testOnly") == "asked" { await asked(model, chans, films); over(); return }
        if DemoMode.value("-testOnly") == "television" { await television(model, chans, films); over(); return }
        if DemoMode.value("-testOnly") == "leaving" { await leaving(model, films); over(); return }
        if DemoMode.value("-testOnly") == "away" { await away(model, films); over(); return }
        if DemoMode.value("-testOnly") == "downloads" {
            model.playChannel(chans[0], context: chans); await moving("a channel")
            await downloads(model, films); over(); return
        }

        // Lists saved for the next start
        if let p = model.activePlaylist {
            check(CategoryKind.allCases.allSatisfy { model.repo.savedAge(p, $0) != nil }, "lists are saved")
            let again = Repository()
            let live = try? await again.live(p, format: .auto, from: .saved), vod = try? await again.movies(p, from: .saved), shows = try? await again.series(p, from: .saved)
            check(live?.channels == chans && vod?.movies == films && shows?.series == model.series.value?.series, "saved lists open the same as the provider's")
            check(live?.groups == model.live.value?.groups, "saved categories match")
            check(p.source.hasPrefix("http://"), "a capital H in the address is put right")
        }

        // A playlist saved by an older version, with the capital letter still in its addresses
        let old = MediaRef(playlistId: chans[0].ref.playlistId, kind: .live, id: "old", ext: "ts", directUrl: server.replacingOccurrences(of: "http://", with: "Http://") + "/live/u/p/\(chans[0].ref.id).ts")
        model.player = PlayerRequest(items: [PlayItem(ref: old, title: "Old address")], index: 0, startAtMs: 0)
        await moving("an address with a capital H plays in our engine")
        model.closePlayer()

        // The same provider over https (the port after)
        if var c = URLComponents(string: server) {
            c.scheme = "https"; c.port = (c.port ?? 0) + 1
            let base = c.string ?? ""
            func secure(_ path: String, _ kind: ContentKind, _ ext: String) -> PlayItem {
                PlayItem(ref: MediaRef(playlistId: chans[0].ref.playlistId, kind: kind, id: "s" + path, ext: ext, directUrl: base + path), title: "https")
            }
            model.player = PlayerRequest(items: (1...3).map { secure("/live/u/p/\($0).ts", .live, "ts") }, index: 0, startAtMs: 0)
            await moving("an https channel plays in our engine")
            player?.next(); await moving("the next https channel")
            model.closePlayer()
            model.player = PlayerRequest(items: [secure("/movie/u/p/101.mkv", .movie, "mkv")], index: 0, startAtMs: 0)
            await moving("an https film plays in our engine")
            player?.seek(bySeconds: 300); await moving("skipping in an https film")
            model.closePlayer()
        }

        // Channels
        model.playChannel(chans[0], context: chans)
        await moving("a channel starts")
        // A call comes, and an alarm that nobody tells the app about, and headphones go
        let audio = AVAudioSession.sharedInstance()
        func call(_ kind: AVAudioSession.InterruptionType, _ more: [AnyHashable: Any] = [:]) { NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: audio, userInfo: [AVAudioSessionInterruptionTypeKey: kind.rawValue].merging(more.map { ($0.key as! String, $0.value as! UInt) }) { a, _ in a }) }
        call(.began); await sleep(1.5); check(player?.playing == false, "a call pauses")
        call(.ended, [AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue]); await moving("and after it it goes on")
        player?.riggy.trip(); await sleep(4); await moving("the clock was stopped by something else"); check(player?.riggy.facts?.woken == 1, "it was set going again once (\(player?.riggy.facts?.woken ?? -1))")
        SoundTap.shared.listen(true); player?.riggy.loseSound(); await moving("iOS threw the sound away")
        model.setListens(false); player?.enteredBackground(); await sleep(3); check(player?.playing == false, "it waits while the app isn't on the screen"); player?.enteredForeground(); await moving("back after a moment")
        player?.enteredBackground(); await sleep(17); player?.enteredForeground(); await moving("back after a while")
        player?.enteredBackground(); await sleep(2); player?.togglePause(); await sleep(6); check(player?.playing == true && player?.riggy.isAway == true && player?.riggy.facts?.stops == 0, "from the lock screen it goes on, without pictures"); player?.enteredForeground(); await moving("and in the app with them")
        // The phone is locked: only the sound.
        model.setListens(true); player?.enteredBackground(); await sleep(3); let still = player?.riggy.facts?.shown ?? 0, heard = player?.riggy.timeMs ?? 0; SoundTap.shared.fresh(); await sleep(6)
        let ear = SoundTap.shared.heard(tone: 440); check(player?.playing == true && player?.riggy.facts?.shown == still && (player?.riggy.timeMs ?? 0) - heard > 5000 && ear.top > 0.05, "locked, it's heard and no pictures are made (+\((player?.riggy.timeMs ?? 0) - heard) ms, \(String(format: "%.2f", ear.top)) loud)")
        player?.next(); await sleep(8); check(player?.playing == true && player?.riggy.hasVideo == false, "the next channel too")
        player?.enteredForeground(); await moving("opened again"); check(player?.riggy.facts?.stops == 0 && player?.riggy.hasVideo == true, "with its picture, and it never stopped"); player?.previous(); await moving("and back to the first")
        for i in 1...3 { player?.next(); await moving("next channel \(i)") }
        for _ in 0..<7 { player?.next(); await sleep(0.15) }
        check(player?.index == 10, "seven quick presses end on the right channel")
        await moving("quick channel changes")
        player?.togglePause(); await sleep(0.8)
        let held = player?.positionMs ?? 0; await sleep(1)
        check(abs((player?.positionMs ?? -9999) - held) < 60, "pause holds the picture")
        player?.togglePause(); await moving("play carries on")
        // Back and forth between two channels
        let one = player?.current?.ref.key; player?.next(); await moving("the channel after it"); let two = player?.current?.ref.key
        func back() { if let s = model.lastSeat() { player?.playFromList(s.items, index: s.index) } }
        back(); await moving("the last channel again"); check(player?.current?.ref.key == one && one != nil, "it's the one from before")
        back(); await moving("and back"); check(player?.current?.ref.key == two && one != two, "back at the other one")
        model.playerMini = true; await sleep(1)
        await moving("mini player keeps playing")
        model.playChannel(chans[4], context: chans)
        await moving("another channel opened from the mini player")
        check(!model.playerMini, "a new channel opens full screen")

        // Every kind of picture and sound that channels come in
        for (id, kind) in [(21, "HEVC"), (22, "HEVC with ten bits"), (23, "MPEG-2 with MP2 sound"), (24, "AC-3 sound"), (25, "E-AC-3 sound"), (26, "surround sound as loud as it can be"), (30, "HE-AAC sound"), (31, "HE-AAC v2 sound")] {
            var c = chans[0]; c.ref.id = "\(id)"; c.name = kind
            SoundTap.shared.listen(true)
            model.playChannel(c, context: [c]); await moving("a channel in \(kind)")
            if let f = player?.riggy.facts { note(String(format: "      made by %@, %.0f ms each", f.byPhone ? "the phone" : "the app", f.each * 1000)) }
            await sound("a channel in \(kind)", 440)
        }
        // Channels as they really come: the sound much later than its picture and nothing in store, a part lost on its way, a loop.
        for (id, kind) in [(27, "whose sound comes much later than its picture"), (28, "that lost four seconds on its way"), (29, "that plays in a loop")] {
            var c = chans[0]; c.ref.id = "\(id)"; c.name = kind
            SoundTap.shared.listen(true)
            model.playChannel(c, context: [c]); await moving("a channel \(kind)")
            let a = player?.riggy.timeMs ?? 0, t = Date()
            await sleep(id == 29 ? 16 : 11)
            let went = Double((player?.riggy.timeMs ?? 0) - a) / 1000, real = Date().timeIntervalSince(t), h = SoundTap.shared.heard(tone: 440)
            SoundTap.shared.listen(false)
            // Picture and sound of the loop aren't equally long, so the sound may have to be put right once. Where it took long to begin,
            // the four seconds, which are missing after eight, were over before anyone looked.
            let holes = id == 28 ? h.holes == 1 : id == 29 ? h.holes <= 1 : h.holes == 0, far = went - real - (id == 28 && a < 7_800 ? 4 : 0)
            check(h.seconds > real - 1 && holes && h.late < 0.3 && abs(far) < 1.6,
                  "a channel \(kind): \(String(format: "%.1f s went by in %.1f s, %.1f s of sound, %d holes, %.2f s too late", went, real, h.seconds, h.holes, h.late))")
        }
        // (On the newer Macs the simulator's own decoder goes round for ever at a damaged picture and writes about it all the time: everything
        // else is starved from then on. There `damaged` is a run of its own.)
        #if !arch(arm64)
        await damaged(model, chans)
        #endif
        // Loud and quiet evened out, while it plays and when it comes on again
        SoundTap.shared.listen(true, long: true)
        model.playChannel(chans[0], context: chans); await moving("a channel as loud as it's sent"); await sleep(4)
        let sent = SoundTap.shared.loudness()
        player?.setEven(true); await moving("it goes on with even volume"); await sleep(12)
        let evened = SoundTap.shared.loudness(), wanted = sent + min(Evener.most, max(Evener.least, Evener.target - sent))
        check(abs(evened - wanted) < 1.5, String(format: "even volume: %.1f LUFS becomes %.1f", sent, evened))
        check(model.repo.loadSettings().evenSound, "even volume is kept")
        player?.next(); await moving("the next channel"); player?.previous(); await moving("and that one again")
        let again = Double(player?.riggy.facts?.louder ?? 1)
        check(abs(20 * log10(again) - (wanted - sent)) < 1.5, String(format: "it's remembered how loud that one is: %.2f", again))
        player?.setEven(false); await moving("and without it"); await sleep(9)
        check(abs(SoundTap.shared.loudness() - sent) < 0.6 && player?.riggy.facts?.louder == nil, String(format: "as it's sent again: %.1f", SoundTap.shared.loudness()))
        SoundTap.shared.listen(false)

        // What the details say. (A busy Mac leaves pictures out, and then there are fewer for a while.)
        _ = await until(20) { (player?.riggy.facts?.perSecond ?? 0) > 22 }
        if let f = player?.riggy.facts {
            let picture = Details.picture(width: f.width, height: f.height, interlaced: f.interlaced, perSecond: f.perSecond, codec: f.picture), heard = Details.sound(codec: f.sound, channels: f.channels, hz: f.hz)
            let kinds = f.format == "mpegts" && f.picture == "h264" && !f.sound.isEmpty
            let sizes = f.width > 100 && f.hz > 30_000 && f.channels > 0 && f.bytes > 100_000
            let pace = f.perSecond > 22 && f.perSecond < 28
            check(kinds && sizes && pace && f.inStore >= 0, "details of a channel: \(picture); \(heard); \(Details.sentAs(f.format)); \(f.bytes / 1000) KB; \(Int(f.inStore)) s; \(f.byPhone)")
        } else { check(false, "details of a channel") }

        model.playChannel(chans[5], context: chans); await moving("an ordinary channel after that")

        // A channel that keeps dropping
        await set("livedrop=5")
        player?.next(); await moving("a channel with drops starts")
        var stops = 0
        for _ in 0..<30 { await sleep(0.5); if player?.error != nil { stops += 1 } }
        check(stops == 0, "dropping channel never shows an error")
        await set("livedrop=0")
        await moving("dropping channel still plays")

        // Straight from a channel to films
        for (i, name) in ["MP4 film", "MKV film", "next film straight away"].enumerated() {
            if i > 0 { model.closePlayer() }
            SoundTap.shared.listen(true)
            model.playMovie(films[i])
            await moving(name + " starts")
            if i < 2 { await sound(name, i == 0 ? 550 : 660) }
        }
        model.closePlayer(); model.playMovie(films[1]); await moving("MKV film again")
        guard let c = player else { note("FAIL  no player"); over(); return }
        check(abs(c.durationMs - 900_000) < 5000, "film length known (\(c.durationMs))")
        var p = c.positionMs
        c.seek(bySeconds: 30); await moving("forward 30")
        check(c.positionMs - p > 29_000 && c.positionMs - p < 45_000, "forward 30 landed (\(p) → \(c.positionMs))")
        p = c.positionMs
        c.seek(bySeconds: -10); await moving("back 10")
        check(p - c.positionMs > 2000 && p - c.positionMs < 11_000, "back 10 landed (\(p) → \(c.positionMs))")
        p = c.positionMs
        for _ in 0..<4 { c.seek(bySeconds: 30); await sleep(0.2) }
        await moving("four quick skips")
        check(c.positionMs - p > 118_000 && c.positionMs - p < 140_000, "four quick skips landed (\(p) → \(c.positionMs))")
        c.seek(toFraction: 0.8); await moving("drag to 80%")
        check(abs(c.positionMs - 722_000) < 12_000, "drag landed (\(c.positionMs))")
        c.seek(toFraction: 0.985); await moving("drag near the end")
        c.seek(toFraction: 0.002); await moving("drag back to the start")
        check(!c.subtitleTracks.isEmpty, "subtitles listed")
        if let s = c.subtitleTracks.first { c.selectSubtitle(s.id) }
        check(await until(9) { c.riggy.subtitleText.contains("Hello") } != nil, "subtitles show")
        // Words and lips: the pictures are moved, the sound stays whole
        SoundTap.shared.listen(true)
        c.moveSound(by: 400, everything: false); await moving("the sound later than the picture"); await sleep(2)
        if let f = c.riggy.facts {
            let by = f.meant - f.shown, kept = model.repo.loadSettings()
            check(abs(by - 0.4) < 0.001 && c.soundLater == 400, "the sound is 400 ms later (\(by))"); check(kept.lips == 0 && kept.lipsOf.count == 1, "only for this film")
        }
        c.moveSound(by: -400, everything: false); c.moveSound(by: -250, everything: true); await moving("and sooner"); await sleep(2)
        if let f = c.riggy.facts {
            let by = f.meant - f.shown
            check(abs(by + 0.25) < 0.001, "250 ms sooner (\(by))"); check(model.settings.lipsOf.isEmpty && model.settings.lips == -250, "for everything")
        }
        check(SoundTap.shared.heard(tone: 660).holes == 0, "the sound doesn't break"); SoundTap.shared.listen(false)
        c.moveSound(by: 250, everything: true); await moving("as it comes again")
        await set("drop=6000000")
        c.seek(toFraction: 0.5); await moving("film on a connection that keeps dropping")
        await sleep(8); check(c.error == nil, "still no error")
        await set("drop=0")
        c.seek(toFraction: 0.99); await moving("the last seconds of a film")
        check(await until(30) { model.player == nil } != nil, "a film that's over closes the player")

        // An episode opened by itself, as from "Continue watching"
        if let s = model.series.value?.series.first {
            model.ensureSeasons(s); _ = await until(15) { model.seasons[s.id]?.value != nil }
            let all = (model.seasons[s.id]?.value ?? []).flatMap(\.episodes)
            if all.count > 2 {
                model.playEntry(WatchEntry(ref: all[1].ref, title: all[1].title, subtitle: "\(s.name), S1 E2", image: s.poster, parentId: s.id))
                await moving("an episode from Continue watching")
                check(await until(20) { player?.items.count == all.count } != nil && player?.current?.ref.key == all[1].ref.key && player?.index == 1, "the other episodes are around it (\(player?.items.count ?? 0) of \(all.count))")
                player?.next(); await moving("the next episode"); check(player?.current?.ref.key == all[2].ref.key, "it's the right one")
            } else { check(false, "a series with episodes") }
        } else { check(false, "a series") }

        // Catch-up
        let ch = chans[0]
        model.ensureCatchup(ch)
        _ = await until(15) { model.catchupLists[ch.id]?.value != nil }
        let now = nowMs()
        if let prog = model.catchupLists[ch.id]?.value?.last(where: { $0.hasArchive && $0.stop < now && $0.stop - $0.start >= 3_000_000 }) {
            model.closePlayer(); model.playCatchup(ch, prog)
            await moving("catch-up starts")
            if let c = player {
                check(c.durationMs == prog.stop - prog.start, "catch-up length known")
                c.seek(bySeconds: 60); await moving("catch-up forward")
                check(c.positionMs >= 60_000 && c.positionMs < 75_000, "catch-up forward landed (\(c.positionMs))")
                c.seek(toFraction: 0.5); await moving("catch-up drag to the middle")
                check(abs(c.positionMs - c.durationMs / 2) < 75_000, "catch-up drag landed (\(c.positionMs) of \(c.durationMs))")
                c.seek(bySeconds: -60); await moving("catch-up back")
            }
        } else { check(false, "catch-up list") }
        model.closePlayer(); model.playChannel(ch, context: chans); await moving("live after catch-up")
        if player?.canStartOver == true {
            player?.startOver(); await moving("start over"); check(player?.behindLive == true, "shows it's behind live")
            player?.goLive(); await moving("go live")
        } else { check(false, "start over offered") }

        await downloads(model, films)
        await following(model)
        await inPieces(model, chans)

        await looks(model, chans, films)
        model.setLayout(.modern); model.section = .live; await sleep(1)
        model.playChannel(chans[1], context: chans); await moving("back in the modern layout")
        model.closePlayer()

        await lighter(model)

        // Packages made of channels that have a category of their own too, as four kinds of panels tell it
        func update() async -> Bool { model.updateContent(); return await until(60) { !model.updating } != nil }
        let sport = "VIP| UK: SPORTS"
        for (mode, how) in [(1, "a list of categories"), (2, "a line for each"), (3, "only when asked for"), (4, "nowhere")] {
            await set("vip=\(mode)")
            _ = await update()
            let lib = model.liveShown.value, told = mode < 4, n = lib?.channels.filter { $0.isIn(sport) }.count ?? 0
            check(lib?.groups.contains(sport) == told && (n > 0) == told && lib?.channels.count == chans.count, "VIP packages, told by \(how): \(n) of \(lib?.channels.count ?? 0) channels")
            check(model.movies.value?.groups.contains("VIP| NEW FILMS") == told && model.series.value?.groups.contains("VIP| BOX SETS") == told, "VIP films and series, told by \(how)")
            check(lib?.groups.contains("VIP| NOTHING IN IT") == false, "an empty package isn't listed")
        }
        await set("vip=3"); _ = await update()
        check(model.liveShown.value?.groups.first == sport, "categories come in the provider's order")
        if let p = model.activePlaylist, let again = try? await Repository().live(p, format: .auto, from: .saved) {
            check(again.groups == model.live.value?.groups && again.channels == model.live.value?.channels, "saved packages open the same")
        }
        model.setHidden(.live, sport, true); await sleep(0.5)
        check(model.liveShown.value?.groups.contains(sport) == false && model.liveShown.value?.channels.count == chans.count, "hiding a package leaves its channels in their own category")
        model.setHidden(.live, sport, false)

        // The provider is out of reach while everything is fetched anew
        await set("down=1")
        check(await update() && model.live.value?.channels.count == chans.count && model.movies.value?.movies.count == films.count && model.live.value?.groups.contains(sport) == true, "an update that fails leaves everything as it was: \(model.toast?.text ?? "-")")
        await set("down=0")
        check(await update() && model.toast?.isError == false, "the next update works: \(model.toast?.text ?? "-")")
        await set("vip=0"); _ = await update()

        // The guide, an hour later than the provider says
        _ = await until(40) { model.epg.value != nil }
        if let c = chans.first(where: { model.programmes(for: $0).count > 4 }), let p = model.activePlaylist {
            let was = model.programmes(for: c), one = was[was.count / 2], hour = 3_600_000
            func there(_ by: Int) -> Bool { model.programmes(for: c).contains { $0.title == one.title && $0.start == one.start + by && $0.stop == one.stop + by } }
            model.moveGuide(to: 60)
            check(await until(10) { there(hour) } != nil, "the guide moves an hour later at once")
            check(model.repo.loadPlaylists().first { $0.id == p.id }?.guideShift == 60 && Fmt.shift(60) == "1 h later", "and that's kept")
            check(await until(40) { model.epg.value.map { $0.madeAt > nowMs() - 30_000 } == true } != nil && there(hour), "a newer guide is moved as well")
            model.ensureCatchup(chans[0], force: true); _ = await until(15) { model.catchupLists[chans[0].id]?.value != nil }
            if let r = model.catchupLists[chans[0].id]?.value?.first(where: { !$0.serverStart.isEmpty }) {
                let zone = model.activePlaylist.map { model.repo.serverTimezone($0) } ?? ""
                check(Catchup.xtreamStart(for: r.start, timeZoneId: zone).prefix(16) == r.serverStart.prefix(16), "recordings are asked for an hour later too: \(r.serverStart)")
            } else { note("      no recordings with the provider's own time") }
            model.moveGuide(to: 0)
            check(await until(10) { there(0) } != nil && model.activePlaylist?.guideMinutes == nil, "and back")
        } else { check(false, "a guide") }

        // The channel that was on last, when the app opens
        model.closePlayer(); model.section = .home
        model.playChannel(chans[3], context: chans); await moving("a channel, the last one watched"); model.closePlayer(); await sleep(1)
        SceneDelegate.waiting = "channel"; NotificationCenter.default.post(name: SceneDelegate.went, object: nil)
        check(await until(5) { player?.current?.ref.key == chans[3].ref.key && model.player != nil } != nil, "it opens with the last channel")
        await moving("and that plays"); model.closePlayer()

        // A playlist for the TV, all the way through the relay: this device stands in for the TV
        if let p = model.activePlaylist, let tv = Pairing.television(model.pairingLink) {
            check(tv.code == model.pairing.deviceCode, "the TV's code is shown")
            if model.favourites(in: p).isEmpty { model.toggleFavourite(chans[2]); model.toggleFavourite(films[1]) }
            if let wrong = await model.send(p, to: tv, favourites: true) { note("      the relay can't be reached from here: \(wrong)") } else {
                var got: RemotePlaylist?
                for _ in 0..<10 where got == nil {
                    await sleep(1.5)
                    got = (try? await PairingRelay.poll(topic: tv.topic, since: "10m"))?.compactMap { try? Pairing.parsePlaylist(Pairing.decrypt(model.pairing, message: $0.text)) }.last
                }
                check(got?.name == p.name && got?.server == p.source && got?.username == p.username && got?.password == p.password, "a playlist arrives at the TV as it was")
                check(got?.favourites[.live] == [chans[2].ref.id] && got?.favourites[.movie] == [films[1].ref.id], "and its favourites (\(got?.favourites ?? [:]))")
                // The same one arrives here: it's known already, and brings what isn't a favourite any more
                model.toggleFavourite(chans[2]); model.checkPhonePlaylists(force: true)
                check(await until(25) { model.isFavourite(chans[2].ref) } != nil && model.playlists.count == 1, "favourites come along: \(model.toast?.text ?? "-")")
            }
            model.opened(URL(string: "riggyiptv://tv" + model.pairingLink[model.pairingLink.firstIndex(of: "#")!...])!)
            check(model.sending?.tv == tv, "a link to a TV opens the page for sending")
            await sleep(1.5); model.sending = nil; await sleep(1)
        }

        // Films and series are found by name on their own page
        model.section = .movies; await sleep(1)
        let finder = NameFinder<Movie>(), name = films[2].name
        finder.look(for: String(name.prefix(5)), in: films, stamp: "a") { $0.name }
        check(await until(5) { finder.found?.contains { $0.id == films[2].id } == true } != nil, "a film is found by its name")
        finder.look(for: "zzzzqq", in: films, stamp: "a") { $0.name }
        check(await until(5) { finder.found?.isEmpty == true } != nil, "nothing is found where nothing is")
        finder.look(for: "", in: films, stamp: "a") { $0.name }
        check(finder.found == nil, "an empty search shows everything")
        model.looking = "a"; model.section = .series
        check(model.looking.isEmpty, "another page starts with everything")
        over()
    }

    /// The Classic box, and from that to the Simple list.
    private static func looks(_ model: AppModel, _ chans: [Channel], _ films: [Movie]) async {
        model.setLayout(.classic); model.section = .home; await sleep(1)
        check(["lens", "reel", "tv", "guide", "clock", "heart", "search", "download", "gear"].allSatisfy { Bundle.main.url(forResource: $0, withExtension: "mp4") != nil }, "the films are in the app")
        model.section = .live; await sleep(1.5)
        check((model.liveDock?.width ?? 0) > 100, "classic box: the page has a place for the picture")
        model.playChannel(chans[2], context: chans); model.playerMini = true
        await moving("classic box: a channel plays beside the list")
        model.playerMini = false; await sleep(1)
        await moving("classic box: and fills the screen")
        let numbered = chans.first { $0.number > 0 && $0.id != chans[2].id }
        check(numbered != nil && model.channel(numbered: numbered!.number, in: chans)?.number == numbered!.number, "classic box: a channel is found by its number")
        check(model.channel(numbered: 999_999, in: chans) == nil, "classic box: a wrong number finds nothing")
        check(model.repo.loadSettings().layout == .classic, "classic box: the choice is kept")
        model.closePlayer()
        await simple(model, chans, films)
    }
    /// The Simple list layout: the picture on top of every page.
    private static func simple(_ model: AppModel, _ chans: [Channel], _ films: [Movie]) async {
        model.setLayout(.list); model.section = .home; await sleep(1.5)
        check(model.repo.loadSettings().layout == .list, "simple list: the choice is kept")
        check(model.liveDock == nil, "simple list: while nothing plays the lists have the whole page")
        model.section = .live; await sleep(1.5)
        model.tapChannel(chans[2], context: chans, beside: false)
        await moving("simple list: a channel plays on top")
        await sleep(1)
        let top = model.liveDock, wide = UIScreen.main.bounds.width
        check(model.playerMini && top.map { abs($0.width - wide) < 1 && abs($0.height - wide * 9 / 16) < 1 } == true, "simple list: from edge to edge (\(top.map { "\($0)" } ?? "-"))")
        model.lastGroup[.live] = chans[2].group; model.within = .live; await sleep(1.5)
        check(model.within == .live && model.liveDock == top, "simple list: it stays there while a category opens")
        model.lastGroup[.live] = AppModel.recent; await sleep(1.5)
        check(model.recentChannels.first?.id == chans[2].id && Set(model.recentChannels.map(\.id)).count == model.recentChannels.count, "simple list: the channels that were watched last (\(model.recentChannels.count)), the one that's on first")
        model.section = .movies; await sleep(1.5); model.within = .movies; await sleep(1.5)
        check(model.within == .movies && model.liveDock == top && model.player != nil, "simple list: and while films are looked through")
        model.section = .home; await sleep(1.5)
        check(model.within == nil && model.liveDock == top, "simple list: and in the menu")
        await moving("simple list: it has gone on playing")
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil); await sleep(1.5)
        check((model.liveDock?.width ?? 999) < 200, "simple list: it makes room for the keyboard")
        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil); await sleep(1.5)
        check(model.liveDock == top, "simple list: and is back when that has gone")
        model.section = .live; await sleep(1); model.looking = String(chans[3].name.prefix(4)); await sleep(1)
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil); await sleep(1)
        NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil); await sleep(1.5)
        check((model.liveDock?.width ?? 999) < 200, "simple list: it stays small while there's something to choose from")
        model.tapChannel(chans[3], context: [chans[3]], beside: true); await sleep(1.5)
        check(model.liveDock == top && model.looking.count == 4, "simple list: until something is chosen"); await moving("simple list: and that plays there")
        model.tapChannel(chans[2], context: chans, beside: true); await moving("simple list: the one from before")
        model.tapChannel(chans[2], context: chans, beside: false); await sleep(1)
        check(!model.playerMini, "simple list: the second touch fills the screen"); model.playerMini = true; await sleep(1)
        if UIDevice.current.userInterfaceIdiom == .phone, let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            check(await until(8) { !model.playerMini } != nil, "simple list: turned sideways it fills the screen")
            await sleep(1); scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            check(await until(8) { model.playerMini } != nil, "simple list: and turned back it's on top again")
            await sleep(1.5); check(model.liveDock == top, "simple list: in the same place (\(model.liveDock.map { "\($0)" } ?? "-"))")
        }
        model.closePlayer(); await sleep(1.5)
        check(model.liveDock == nil, "simple list: closed, the lists have the page to themselves")
        model.playMovie(films[0]); model.playerMini = true
        await moving("simple list: a film on top"); check(model.liveDock == top, "simple list: in the same place as a channel"); model.closePlayer()
        // It opens with the last channel
        model.section = .home; await sleep(1)
        model.playChannel(chans[3], context: chans); await moving("simple list: a channel, the last one watched"); model.closePlayer(); await sleep(1)
        SceneDelegate.waiting = "channel"; NotificationCenter.default.post(name: SceneDelegate.went, object: nil)
        check(await until(5) { player?.current?.ref.key == chans[3].ref.key && model.player != nil } != nil && model.playerMini && model.section == .live && model.within == .live && model.lastGroup[.live] == chans[3].group, "simple list: it opens with the last channel on top and its category below")
        await moving("simple list: and that plays"); model.closePlayer(); model.section = .home; await sleep(1)
    }
}
#endif
