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
        await rows(model)
        note("--- What a step costs that brings no new row")
        for layout in AppLayout.allCases {
            model.settings.layout = layout; model.section = .live; model.lastGroup[.live] = AppModel.all; await sleep(2)
            await steps(layout.label)
            guard layout == .list else { continue }
            await steps("  without the bar", with: .hidden)
            await steps("  the bar doesn't look at it", with: .elsewhere)
            await steps("  and as it was")
            model.within = .live; await sleep(2)
            await steps("  its channels")
            await steps("  without the bar", with: .hidden)
            await steps("  the bar doesn't look at it", with: .elsewhere)
        }
        note("--- The channels fly by: everything on a row made anew, and kept")
        for layout in AppLayout.allCases {
            for usual in [true, false, true, false] {
                model.section = .home; model.settings.layout = layout; RowCell.usual = usual; await sleep(1)
                model.section = .live; model.lastGroup[.live] = AppModel.all; if layout == .list { await sleep(1); model.within = .live }; await sleep(2)
                await scroll("  \(layout.label), \(usual ? "anew" : "kept")")
            }
        }
        model.section = .home; RowCell.usual = false; await sleep(1)
        note("--- Where the time goes")
        for layout in [AppLayout.modern, .list] {
            model.settings.layout = layout; model.section = .live; model.lastGroup[.live] = AppModel.all; if layout == .list { await sleep(1); model.within = .live }; await sleep(2)
            let p = Profile(); p.start()
            await scroll("  " + layout.label)
            for l in await Task.detached(operation: { p.stop() }).value { note("      " + l) }
        }
        if DemoMode.value("-perfOnly") == "rows" { _ = try? await Http.data(server + "/_set?big=0"); note("done"); return }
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

    /// What a row costs, and what each of its parts does: a hundred and twenty of them one after another in cells that are used
    /// again and again, as a table does it.
    private static func rows(_ model: AppModel) async {
        guard let all = model.live.value?.channels.filter({ !Names.isHeading($0.name) }), all.count > 900, let groups = model.live.value?.groups, !groups.isEmpty,
              let w = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first else { return }
        let page = UIView(frame: CGRect(x: 0, y: 60, width: w.bounds.width, height: 700)); page.backgroundColor = .black; w.addSubview(page)
        defer { page.removeFromSuperview() }
        note("--- What a row costs")
        var from = 0
        func cost<V: View>(_ what: String, _ h: CGFloat = 61, known: Bool = true, @ViewBuilder _ make: @escaping (Channel, Int) -> V) async {
            let cells = (0..<10).map { i -> UITableViewCell in
                let c = UITableViewCell(style: .default, reuseIdentifier: nil)
                c.frame = CGRect(x: 0, y: CGFloat(i) * 69, width: page.bounds.width, height: h); c.backgroundColor = .clear; c.selectionStyle = .none
                page.addSubview(c); return c
            }
            var best = Double.infinity
            for _ in 0..<3 {
                let before = worked()
                for i in 0..<120 {
                    let c = cells[i % 10], n = from + i
                    c.contentConfiguration = UIHostingConfiguration { make(all[n % all.count], n).environment(\.rowWidth, known ? page.bounds.width : 0) }.margins(.all, 0).minSize(width: 0, height: 0)
                    c.setNeedsLayout(); c.layoutIfNeeded()
                    if i % 2 == 1 { CATransaction.flush(); await sleep(0.012) }
                }
                best = min(best, (worked() - before) / 120); from += 120
            }
            cells.forEach { $0.removeFromSuperview() }
            note(String(format: "  %@ %5.2f ms", what.padding(toLength: 34, withPad: " ", startingAt: 0), best * 1000))
        }
        await cost("nothing") { _, _ in Color.clear }
        await cost("simple list") { c, _ in ChannelLine(model: model, channel: c, context: all, beside: true, boxed: true) }
        await cost("simple list, no dots") { c, _ in ChannelLine(model: model, channel: c, context: all, beside: true, dots: false, boxed: true) }
        await cost("iPad") { c, _ in ChannelLine(model: model, channel: c, context: all, beside: true) }
        await cost("modern") { c, _ in ChannelLine(model: model, channel: c, context: all, beside: true, dots: false) }
        await cost("modern, sizes tried out", known: false) { c, _ in ChannelLine(model: model, channel: c, context: all, beside: true, dots: false) }
        await cost("classic box") { c, n in ClassicRow(model: model, channel: c, number: n, context: all) }
        await cost("simple list, a category") { _, n in GroupLine(title: groups[n % groups.count], pin: "UK", count: n) {} }
        await cost("  a text") { c, _ in Text(c.name).font(.system(size: 15.5)).foregroundColor(.white).lineLimit(1) }
        await cost("  the name") { c, _ in ChannelName(name: c.name, size: 15.5) }
        await cost("  the name in two lines") { c, _ in ChannelName(name: c.name, size: 15.5, tags: 0, lines: 2) }
        await cost("  the line under it") { c, _ in UnderName(name: c.name, text: c.group) }
        await cost("  the logo") { c, _ in LogoPlate(url: c.logo, name: c.name, size: 44) }
        await cost("  letters for a logo") { c, _ in LogoPlate(url: "", name: c.name, size: 44) }
        await cost("  how far through") { _, n in Meter(value: Double(n % 100) / 100, height: 2.5) }
        await cost("  a button") { _, _ in Button {} label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(RowPress()) }
        await cost("  a menu when it's held") { c, _ in Color.clear.contextMenu { ChannelActions(model: model, channel: c, context: all) } }
        await cost("  the three dots") { c, _ in
            Menu { ChannelActions(model: model, channel: c, context: all) } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.dim).frame(width: 38, height: 52).contentShape(Rectangle()) }
        }
        await cost("  only the picture of them") { _, _ in Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundColor(Theme.dim).frame(width: 38, height: 52) }
        await cost("  a box") { _, _ in ListBox() }
        await cost("  a flag") { _, n in PlacePin(place: n % 2 == 0 ? "UK" : "FR", size: 21) }
    }

    private enum Bar { case hidden, elsewhere }
    /// What it costs to move the list on the page by a third of a point, a hundred and twenty times.
    private static func steps(_ what: String, with bar: Bar? = nil) async {
        guard let s = tallest() else { note("  \(what): nothing to scroll"); return }
        var pages: [UIViewController] = [], r: UIResponder? = s
        while let n = r { if let c = n as? UIViewController { pages.append(c) }; r = n.next }
        let way = pages.lazy.compactMap { $0 as? UINavigationController }.first, other = UIScrollView()
        if bar == .hidden { way?.setNavigationBarHidden(true, animated: false) }
        if bar == .elsewhere { pages.forEach { $0.setContentScrollView(other, for: .all) } }
        s.contentOffset.y = 400; await sleep(0.8)
        let y = s.contentOffset.y, before = worked(), all = used().work
        for i in 0..<120 { s.contentOffset.y = y + CGFloat(i % 60) / 3; await sleep(1.0 / 60) }
        note(String(format: "  %@ %5.2f ms (the whole app %5.2f), %@", what.padding(toLength: 34, withPad: " ", startingAt: 0), (worked() - before) / 120 * 1000, (used().work - all) / 120 * 1000,
                    way == nil ? "no way back" : way!.isNavigationBarHidden ? "no bar" : "with a bar"))
        if bar == .hidden { way?.setNavigationBarHidden(false, animated: false); await sleep(0.5) }
        if bar == .elsewhere { pages.forEach { $0.setContentScrollView(nil, for: .all) } }
    }

    private static func typed(_ q: String, _ model: AppModel) { NotificationCenter.default.post(name: .demoTyping, object: q) }
}

extension Notification.Name { static let demoTyping = Notification.Name("demoTyping") }

/// Where the main thread spends its time: it's looked at every few milliseconds, and each function it's in counts once a look.
final class Profile: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false, seen: [[UnsafeMutableRawPointer]] = []
    func start() {
        on = true
        let t = Thread { [self] in
            while on {
                var a = [UnsafeMutableRawPointer?](repeating: nil, count: 512)
                let n = Int(peek(&a, 512))
                if n > 3 { lock.lock(); seen.append(a.prefix(n).compactMap { $0 }); lock.unlock() }
                usleep(4000)
            }
        }
        t.qualityOfService = .userInteractive; t.start()
    }
    func stop() -> [String] {
        on = false; usleep(20_000); lock.lock(); defer { lock.unlock() }
        var names: [UnsafeMutableRawPointer: String] = [:], times: [String: Int] = [:], tops: [String: Int] = [:], busy = 0
        for st in seen {
            var of: [String] = []
            for p in st.dropFirst(2) {
                if names[p] == nil {
                    var i = Dl_info(); let ok = dladdr(p, &i) != 0
                    names[p] = ok ? ((i.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?") + ":" + (i.dli_sname.map { String(cString: $0) } ?? "?")) : "?"
                }
                of.append(names[p]!)
            }
            // It waits for something to do.
            if of.prefix(6).contains(where: { $0.contains("__CFRunLoopServiceMachPort") }) { continue }
            busy += 1
            for n in Set(of) { times[n, default: 0] += 1 }
            if let t = of.first { tops[t, default: 0] += 1 }
        }
        func share(_ n: Int) -> String { String(format: "%4.1f %%", Double(n) * 100 / Double(max(1, busy))) }
        return ["looked \(seen.count) times, busy \(busy)"] + times.sorted { $0.value > $1.value }.prefix(230).map { "\(share($0.value)) \($0.key.prefix(230))" }
            + ["innermost:"] + tops.sorted { $0.value > $1.value }.prefix(25).map { "\(share($0.value)) \($0.key.prefix(160))" }
    }
}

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
