#if DEBUG && os(iOS)
import SwiftUI
import UIKit

/// Uses the app with a very large playlist (58,000 channels, 90,000 films) and notes how long the screen
/// couldn't be drawn at each step. Written to Documents/perftest.txt. Launch argument: -perfTest URL
@MainActor
enum PerfTest {
    static var server: String? { DemoMode.value("-perfTest") }
    private static var lines: [String] = []
    private static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("perftest.txt")
    private static let watch = MainWatch()

    private static func note(_ s: String) {
        lines.append(s)
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    private static func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    private static func until(_ limit: Double, _ f: () -> Bool) async -> Bool {
        let t = Date()
        while Date().timeIntervalSince(t) < limit { if f() { return true }; await sleep(0.05) }
        return false
    }
    private static var port: thread_act_t = 0
    /// How long the main thread has worked so far. Unlike the clock, this doesn't go on while a busy Mac does other things.
    private static func worked() -> Double {
        var i = thread_basic_info(), n = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { thread_info(port, thread_flavor_t(THREAD_BASIC_INFO), $0, &n) } }
        guard r == KERN_SUCCESS else { return 0 }
        return Double(i.user_time.seconds + i.system_time.seconds) + Double(i.user_time.microseconds + i.system_time.microseconds) / 1e6
    }
    /// The same for the whole app, and how much memory it takes.
    private static func used() -> (work: Double, megabytes: Int) {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        var v = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &v) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return (Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6, Int(v.phys_footprint >> 20))
    }
    /// Does something and reports the longest time the screen stood still, and how much in all.
    private static func step(_ what: String, settle: Double = 1.5, _ f: () async -> Void) async {
        _ = watch.take()
        await sleep(0.05); _ = watch.take()
        let t = Date(), before = worked(), all = used().work
        await f()
        let took = Date().timeIntervalSince(t)
        await sleep(settle)
        let r = watch.take(), now = used()
        note(String(format: "%@  work %5.0f ms (app %5.0f), longest %4.0f ms, %5.0f ms in all in %d stops, took %.1f s, %d MB", what.padding(toLength: 28, withPad: " ", startingAt: 0), (worked() - before) * 1000, (now.work - all) * 1000,
                    r.worst * 1000, r.total * 1000, r.stops, took, now.megabytes))
        // Finding the names takes a while; not on the main thread, which is what's being watched.
        let seen = r.seen
        for l in await Task.detached(operation: { MainWatch.names(seen) }).value { note("          " + l) }
    }

    /// The page's own scrolling view: the tallest one showing.
    static func tallest() -> UIScrollView? {
        var best: UIScrollView?
        func look(_ v: UIView) {
            if v.isHidden || v.alpha < 0.01 { return }
            if let s = v as? UIScrollView, s.bounds.height > 200, s.contentSize.height > s.bounds.height + 50, s.contentSize.height * s.bounds.width > (best.map { $0.contentSize.height * $0.bounds.width } ?? 0) { best = s }
            v.subviews.forEach(look)
        }
        for w in (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows ?? [] { look(w) }
        return best
    }
    private static func scroll(_ what: String, by dy: CGFloat = 70, steps: Int = 240) async {
        guard let s = tallest() else { note("\(what): nothing to scroll"); return }
        await step(what, settle: 0.3) {
            for _ in 0..<steps {
                s.contentOffset.y = min(s.contentSize.height - s.bounds.height, s.contentOffset.y + dy)
                await sleep(1.0 / 60)
            }
        }
    }

    static func run(_ model: AppModel) async {
        guard let server else { return }
        port = pthread_mach_thread_np(pthread_self())
        try? FileManager.default.removeItem(at: file)
        _ = try? await Http.data(server + "/_set?big=1")
        peek_start()
        watch.start()
        await step("sign in and load everything", settle: 6) {
            if let e = await model.saveXtream(editing: nil, name: "Big TV", server: server, username: "u", password: "p", epgUrl: "") { note("FAIL  login \(e)") }
            model.ensureMovies(); model.ensureSeries(); model.ensureEpg()
            if !(await until(120, { model.live.value != nil && model.movies.value != nil && model.series.value != nil && model.epg.value != nil })) { note("FAIL  loading") }
        }
        note("      \(model.live.value?.channels.count ?? 0) channels, \(model.movies.value?.movies.count ?? 0) films, \(model.series.value?.series.count ?? 0) series, \(model.epg.value?.programmeCount ?? 0) programmes for \(model.epgMatch.count) channels")
        // What's saved opens again, as when the app starts.
        if let p = model.activePlaylist {
            await step("everything that was saved", settle: 3) {
                let r = model.repo
                let t = Date()
                _ = await Task.detached { (try? await r.live(p, format: .auto, from: .saved), try? await r.movies(p, from: .saved), try? await r.series(p, from: .saved)) }.value
                let lists = Date().timeIntervalSince(t)
                let g = await Task.detached { r.savedGuide(p) }.value
                note(String(format: "      lists %.1f s, guide %.1f s (%d programmes)", lists, Date().timeIntervalSince(t) - lists, g?.programmeCount ?? 0))
            }
        }
        if let c = model.live.value?.channels {
            model.history = c.suffix(6).enumerated().map { WatchEntry(ref: $1.ref, title: $1.name, subtitle: $1.group, image: $1.logo, updatedAt: nowMs() - $0 * 1000) }
        }
        for layout in AppLayout.allCases {
            note("--- \(layout.label)")
            model.settings.layout = layout
            await step("Home") { model.section = .home }
            await scroll("  scrolling")
            await step("Live TV") { model.section = .live }
            await scroll("  scrolling")
            // The simple list has them on a page of their own.
            if layout == .list {
                await step("  by country") { model.setGroupOrder(.country) }
                await step("  and as they came") { model.setGroupOrder(.sent) }
                for q in ["s", "sp", "spo"] { await step("  typing \(q)", settle: 0.8) { model.looking = q } }
                await step("  nothing typed") { model.looking = "" }
            }
            for i in [3, 40, 120] { await step("  category \(i)") { model.lastGroup[.live] = model.live.value?.groups[i]; if layout == .list { model.within = .live } } }
            await step("  all channels") { model.lastGroup[.live] = AppModel.all }
            if layout == .list {
                await scroll("  scrolling")
                await step("  from A to Z") { model.setChannelsByName(true) }
                await step("  and as they came") { model.setChannelsByName(false) }
            }
            await step("  a favourite", settle: 1) { if let c = model.live.value?.channels[500] { model.toggleFavourite(c) } }
            await step("  a message", settle: 1) { model.show("A message") }
            await step("  playing", settle: 6) { if let c = model.live.value?.channels { model.playChannel(c[5], context: c); model.playerMini = true } }
            await step("  next channel", settle: 4) { if let c = model.live.value?.channels { model.playChannel(c[6], context: c); model.playerMini = true } }
            await step("  full screen", settle: 3) { model.playerMini = false }
            await step("  closed", settle: 1) { model.closePlayer() }
            if layout == .modern {
                await step("Guide") { model.section = .guide }
                await scroll("  scrolling")
                await step("Movies") { model.section = .movies }
                await scroll("  scrolling")
                await step("  by name") { model.vodSort = .name }
                await step("  newest first") { model.vodSort = .newest }
                await step("  category") { model.lastGroup[.movies] = model.movies.value?.groups[5] }
                await step("Series") { model.section = .series }
                await step("Search") { model.section = .search }
                for q in ["s", "si", "sil", "silent"] { await step("  typing \(q)", settle: 0.8) { typed(q, model) } }
            }
            if layout == .list {
                await step("Movies") { model.section = .movies }
                await step("  category") { model.lastGroup[.movies] = model.movies.value?.groups[5]; model.within = .movies }
                await step("  all of them") { model.lastGroup[.movies] = AppModel.all }
                await scroll("  scrolling")
                await step("Series") { model.section = .series }
                await step("Search") { model.section = .search }
            }
            await step("Settings") { model.section = .settings }
        }
        _ = try? await Http.data(server + "/_set?big=0")
        note("done")
    }

    private static func typed(_ q: String, _ model: AppModel) { NotificationCenter.default.post(name: .demoTyping, object: q) }
}

extension Notification.Name { static let demoTyping = Notification.Name("demoTyping") }

/// Measures how long the main thread is busy at a time, from another thread.
final class MainWatch {
    private let lock = NSLock()
    private var worst = 0.0, total = 0.0, stops = 0
    /// Where the main thread was, every now and then during a stop.
    private var stacks: [[UnsafeMutableRawPointer]] = []
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        let t = Thread { [self] in
            while true {
                let from = CACurrentMediaTime(), s = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { s.signal() }
                while s.wait(timeout: .now() + 0.045) == .timedOut {
                    var a = [UnsafeMutableRawPointer?](repeating: nil, count: 160)
                    let n = Int(peek(&a, 160))
                    if n > 3 { lock.lock(); if stacks.count < 400 { stacks.append(a.prefix(n).compactMap { $0 }) }; lock.unlock() }
                }
                let d = CACurrentMediaTime() - from
                lock.lock()
                worst = max(worst, d)
                if d > 0.034 { stops += 1; total += d }
                lock.unlock()
                usleep(3000)
            }
        }
        t.qualityOfService = .userInteractive
        t.start()
    }
    func take() -> (worst: Double, total: Double, stops: Int, seen: [[UnsafeMutableRawPointer]]) {
        lock.lock(); defer { lock.unlock(); worst = 0; total = 0; stops = 0; stacks = [] }
        return (worst, total, stops, stacks)
    }
    static func names(_ seen: [[UnsafeMutableRawPointer]]) -> [String] {
        // Our own functions among the callers, innermost first, and what the system was doing for them.
        var times: [String: Int] = [:]
        for st in seen {
            var ours: [String] = [], theirs: [String] = []
            for p in st {
                var i = Dl_info()
                guard dladdr(p, &i) != 0, let f = i.dli_fname, let n = i.dli_sname else { continue }
                let name = String(cString: n), lib = (String(cString: f) as NSString).lastPathComponent
                if lib.hasPrefix("RiggyIPTV") { if !name.contains("peek"), !name.contains("on_signal"), ours.count < 5 { ours.append(name) } }
                else if ours.isEmpty, theirs.count < 60 { theirs.append(lib + ":" + name) }
            }
            let line = (theirs.dropFirst(2).prefix(3).joined(separator: " < ")) + " <<< " + (theirs.count > 8 ? theirs.suffix(3).joined(separator: " < ") + " <<< " : "") + ours.joined(separator: " < ")
            times[line, default: 0] += 1
        }
        return times.sorted { $0.value > $1.value }.prefix(7).map { "\($0.value)× \($0.key)" }
    }
}
#endif
