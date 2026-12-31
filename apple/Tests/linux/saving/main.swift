// Downloads as people have them: saving BASE_URL MEDIA_DIR [part of a test's name]
import Foundation
import FoundationNetworking

setvbuf(stdout, nil, _IOLBF, 0)
let base = CommandLine.arguments[1], media = CommandLine.arguments[2], only = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : ""
nonisolated(unsafe) var fails = 0
func get(_ q: String) -> [String: Any] {
    let d = try? Data(contentsOf: URL(string: base + q)!)
    return d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
}
// (Everything about one film at a time is in Tests/linux/fetch.)
let plain = "limit=1&linger=0.2&drop=0&rate=5e7&first=0&full=0&whole=0&size=0&refuse=no&busy=0"
let whole = try! Data(contentsOf: URL(fileURLWithPath: media + "/movie.mkv")), MB = Int64(whole.count) / 1_000_000
@discardableResult func turn(_ secs: Double, until f: () -> Bool = { false }) -> Double { let t = Date(); while !f(), Date().timeIntervalSince(t) < secs { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }; return Date().timeIntervalSince(t) }
let diary = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("downloads.txt")
try? FileManager.default.createDirectory(at: diary.deletingLastPathComponent(), withIntermediateDirectories: true)

/// The app, from its opening to its closing.
final class App {
    var m: DownloadManager!, allowed = 1, mobile = true
    init(allowed: Int = 1, inBackground: Bool = false) {
        self.allowed = allowed
        UIApplication.shared.applicationState = .background
        Continued.shared.register()
        m = DownloadManager()
        m.addressFor = { URL(string: "\(base)/movie/u/p/\($0.id).mkv") }
        m.connections = { [weak self] _ in (self?.allowed ?? 1, get("/_stats")["active"] as? Int ?? 0) }
        m.startNext()
        if !inBackground { turn(0.3); back() }
    }
    func back() { UIApplication.shared.applicationState = .active; NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil) }
    func leave() { UIApplication.shared.applicationState = .inactive; NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil); UIApplication.shared.applicationState = .background }
    /// By iOS, which goes on with its own downloads, or by somebody who swipes it away, which ends them.
    func close(swiped: Bool = false) {
        m.own?.fetcher.stop(); m = nil
        for s in PhoneSession.all { s.open = false }; PhoneSession.all = []
        Continued.shared.end("", ""); BGTaskScheduler.shared.now = nil
        if swiped { for j in Job.all where !j.over { j.end(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)) } }
    }
    func start(_ ids: [Int]) { for i in ids { try! m.start(PlayItem(ref: ref(i), title: "Film \(i)"), urls: ["\(base)/movie/u/p/\(i).mkv"]) } }
    func ref(_ i: Int) -> MediaRef { MediaRef(playlistId: "p", kind: .movie, id: "\(i)", ext: "mkv") }
    var there: Int { m.records.filter(\.isDone).count }
    func share(_ i: Int) -> Double { m.progress[ref(i).key] ?? 0 }
    func lanes(_ i: Int) -> Int { m.haste[ref(i).key]?.lanes ?? 0 }
    /// All of them are there, each of them is the film, and nothing else is left lying about.
    func good(_ n: Int) -> String? {
        if there != n || m.records.count != n { return "\(there) of \(m.records.count) are there" }
        for r in m.records { guard let u = m.localURL(r.ref), let d = try? Data(contentsOf: u, options: .mappedIfSafe), d == whole else { return "\(r.title) isn't the same" } }
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: DownloadManager.folder.path)) ?? []).filter { !$0.hasSuffix(".mkv") && $0 != "downloads.json" }
        return left.isEmpty ? nil : "left over: \(left)"
    }
}
func fetched() -> Int64 { (get("/_stats")["films"] as? Int).map { Int64($0) / 1_000_000 } ?? -1 }
func most() -> Int { get("/_stats")["most"] as? Int ?? -1 }
func test(_ name: String, _ q: String = "", _ f: () -> (Bool, String)) {
    guard only.isEmpty || name.contains(only) else { return }
    for j in Job.all { j.told = true; j.end(nil) }; Job.all = []
    try? FileManager.default.removeItem(at: DownloadManager.folder); try? FileManager.default.removeItem(at: diary)
    PhoneSession.tellsFirst = true; PhoneSession.namesThoseOver = false; NWPathMonitor.now = NWPath(); BGTaskScheduler.shared.allowed = false; Continued.shared.notBefore = .distantPast; Continued.shared.asked = nil; UNUserNotificationCenter.center.said = []
    _ = get("/_set?" + plain); if !q.isEmpty { _ = get("/_set?" + q) }; turn(0.5); _ = get("/_reset")
    let t = Date(), (ok, what) = f()
    print("\(ok ? "ok    " : "FAIL  ")\(name): \(what), \(String(format: "%.1f", Date().timeIntervalSince(t))) s, \(fetched()) MB from the provider, \(most()) at a time")
    if !ok { fails += 1 }
    if !ok || ProcessInfo.processInfo.environment["DIARY"] != nil { for l in ((try? String(contentsOf: diary, encoding: .utf8)) ?? "").split(separator: "\n") { print("      " + l) } }
}
func said(_ s: String?) -> String { s ?? "all there" }

test("one film") {
    let a = App(); a.start([101]); turn(30) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil && fetched() <= MB + 5, said(g))
}
// Recordings from catch-up: they come as one piece, and nobody says how large it is.
let tape = (try? Data(contentsOf: URL(fileURLWithPath: media + "/catchup.ts"))) ?? Data()
func recording(_ a: App, _ minutes: Int, _ starts: [String] = ["2026-12-30:20-00"]) -> MediaRef {
    let r = MediaRef(playlistId: "p", kind: .catchup, id: "1|\(starts[0])|\(minutes)" + (starts.count > 1 ? "|\(starts[1])" : ""), ext: "ts")
    let urls = starts.map { "\(base)/timeshift/u/p/\(minutes)/\($0)/1.ts" }
    a.m.addressFor = { _ in URL(string: urls[0]) }
    try! a.m.start(PlayItem(ref: r, title: "The News", subtitle: "One, yesterday"), urls: ["\(base)/timeshift/u/p/\(minutes)/\(starts[0])/1.m3u8"] + urls)
    return r
}
func same(_ a: App, _ r: MediaRef) -> Bool { a.m.localURL(r).flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } == tape }
test("a recording of ten minutes", "rate=1.2e7") {
    let a = App(), r = recording(a, 10); var all: [Double] = [], left: [Int64] = [], text = ""
    turn(30) { if let p = a.m.progress[r.key], p >= 0, p != all.last { all.append(p) }; if let h = a.m.haste[r.key], h.left > 0 { left.append(h.left) }; if all.count == 3, text.isEmpty { text = a.m.saying(r.key) }; return a.there == 1 }
    let ok = same(a, r) && a.m.records[0].minutes == nil && a.m.records[0].fileName.hasSuffix(".ts"); a.close()
    return (ok && all.count > 4 && (all.first ?? 1) < 0.5 && all.allSatisfy { $0 <= 0.99 } && zip(all, all.dropFirst()).allSatisfy { $1 > $0 - 0.08 }, "\(ok ? "all there" : "not the same"), it said \(all.prefix(3).map { Int($0 * 100) })… \(all.suffix(2).map { Int($0 * 100) }) %, “\(text)”")
}
test("a recording that's called by another time") {
    let a = App(), r = recording(a, 10, ["2001-01-01:20-00", "2026-12-30:20-00"]); turn(30) { a.there == 1 }
    let ok = same(a, r); a.close(); return (ok, ok ? "all there" : a.m == nil ? "not the same" : "")
}
test("a recording that isn't there") {
    let a = App(); _ = recording(a, 10, ["2001-01-01:20-00", "2001-01-01:19-00"]); turn(30) { a.m.records[0].failure.isEmpty == false }
    let f = a.m.records[0].failure; a.close(); return (f.contains("doesn't have this recording"), f)
}
test("a recording of which only a part comes") {
    // (Twenty minutes were asked for, and ten are there; and then an hour.)
    let a = App(), r = recording(a, 20); turn(30) { a.there == 1 }; let n = a.m.records[0].minutes, ok = same(a, r)
    a.m.deleteAll(); _ = recording(a, 60); turn(30) { a.m.records[0].failure.isEmpty == false }
    let f = a.m.records.first?.failure ?? "-", left = ((try? FileManager.default.contentsOfDirectory(atPath: DownloadManager.folder.path)) ?? []).filter { $0 != "downloads.json" }; a.close()
    return (ok && (n == 9 || n == 10) && f.contains("only the first") && left.isEmpty, "\(n ?? -1) minutes are kept, and of an hour: \(f) \(left)")
}
test("a recording, and the app is left", "rate=1.2e7") {
    let a = App(), r = recording(a, 10); turn(2); a.leave(); turn(40) { a.there == 1 }
    let ok = same(a, r); a.back(); turn(0.5); a.close(); return (ok, ok ? "all there" : "not the same")
}
test("three films, four connections", "limit=4&rate=8e6") {
    let a = App(allowed: 4); a.start([101, 103, 105]); turn(40) { a.there == 3 }
    let g = a.good(3), n = most(); a.close(); return (g == nil && n >= 3 && fetched() <= 3 * MB + 9, said(g))
}
// iOS says that it's finished before it's known what it had, or after that; and what's finished is among those that it still names, or isn't.
for (first, names) in [(true, false), (true, true), (false, false), (false, true)] {
    test("closed while iOS goes on, \(first ? "told at once" : "told later")\(names ? ", still named" : "")", "limit=4&rate=8e6") {
        PhoneSession.tellsFirst = first; PhoneSession.namesThoseOver = names
        var a = App(allowed: 4); a.start([101]); turn(20) { a.lanes(101) == 3 }; turn(1)
        // (The provider still counts the app's own connections for a moment: iOS gets them all only after that.)
        a.leave(); turn(6); let n = Job.all.count + (a.m.isBusy ? 1 : 0); a.close()
        turn(30) { Job.all.allSatisfy(\.over) }; let had = fetched()
        a = App(allowed: 4); let took = turn(20) { a.there == 1 }, g = a.good(1)
        a.close(); return (g == nil && n > 1 && fetched() == had && had <= MB + 9 && took < 4, "\(said(g)) \(String(format: "%.1f", took)) s after it was opened again, iOS had \(n) parts")
    }
}
test("closed and opened while iOS is still at it", "limit=4&rate=8e6") {
    var a = App(allowed: 4); a.start([101]); turn(20) { a.lanes(101) == 3 }
    a.leave(); turn(0.4); a.close(); turn(0.4)
    a = App(allowed: 4); turn(30) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil, said(g))
}
test("iOS opens it in the background when they're there", "limit=1") {
    var a = App(); a.start([101, 103]); turn(20) { a.share(101) > 0.2 }
    a.leave(); turn(0.4); a.close(); turn(30) { Job.all.allSatisfy(\.over) }
    a = App(inBackground: true); var done = false; a.m.backgroundCompletion = { done = true }
    turn(6) { a.there == 1 }; turn(3) { done }; let one = a.there, asleep = done
    turn(30) { a.there == 2 }; let g = a.good(2), words = UNUserNotificationCenter.center.said
    a.close(); return (g == nil && one >= 1 && asleep && words.count == 1, "\(said(g)), \(one) at first, said \(words), \(asleep ? "" : "DIDN'T SAY that it's done")")
}
test("swiped away in the middle", "limit=4&rate=8e6") {
    var a = App(allowed: 4); a.start([101, 103]); turn(20) { a.lanes(101) == 3 }; turn(1)
    a.leave(); turn(0.3); a.close(swiped: true); turn(1)
    a = App(allowed: 4); turn(30) { a.there == 2 }
    let g = a.good(2); a.close(); return (g == nil && fetched() < 2 * MB + 90, said(g))
}
test("ends in the middle while it's open") {
    var a = App(); a.start([101]); turn(20) { a.share(101) > 0.4 }; a.close(); turn(0.5)
    a = App(); turn(30) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil && fetched() < MB + 30, said(g))
}
test("somebody looks at another app now and then", "limit=2&rate=3e7") {
    let a = App(allowed: 2); a.start([101, 103])
    for _ in 0..<5 { turn(0.6); a.leave(); turn(0.3); a.back() }
    turn(40) { a.there == 2 }
    let g = a.good(2); a.close(); return (g == nil && fetched() < 2 * MB + 120, said(g))
}
test("another app for a while, one connection") {
    let a = App(); a.start([101, 103, 105]); turn(20) { a.share(101) > 0.2 }
    a.leave(); turn(40) { a.there == 3 }
    let g = a.good(3), words = UNUserNotificationCenter.center.said; a.back(); turn(1)
    a.close(); return (g == nil && words == ["Ready to watch offline: Film 105 and 2 more"], "\(said(g)), said \(words)")
}
test("the app may go on after it's left") {
    BGTaskScheduler.shared.allowed = true
    let a = App(); a.start([101, 103, 105]); turn(20) { a.share(101) > 0.2 }
    let t = BGTaskScheduler.shared.now
    a.leave(); var own = false, back = false, last: Int64 = 0
    turn(40) { if a.m.own != nil { own = true }; if let n = t?.progress.completedUnitCount { if n < last { back = true }; last = n }; return a.there == 3 }; turn(0.5)
    let g = a.good(3), titles = t?.titles ?? []; a.close()
    return (g == nil && own && !back && t?.over == true && titles.last == "Ready to watch offline" && titles.first == "Film 101" && t?.progress.isFinished == true, "\(said(g)), \(own ? "the app fetched some itself" : "ALL BY iOS"), \(titles) \(t?.subtitle ?? "")\(back ? ", BACKWARDS" : "")")
}
test("iOS ends that in the middle") {
    BGTaskScheduler.shared.allowed = true
    let a = App(); a.start([101, 103, 105]); turn(20) { a.share(101) > 0.2 }
    let t = BGTaskScheduler.shared.now
    a.leave(); turn(30) { a.there == 1 && a.m.own != nil && a.share(103) > 0.2 }
    BGTaskScheduler.shared.allowed = false; t?.expirationHandler?(); turn(0.5); let own = a.m.own != nil
    turn(40) { a.there == 3 }; let g = a.good(3); a.close()
    return (g == nil && !own && t?.over == true && fetched() < 3 * MB + 30, "\(said(g))\(own ? ", THE APP WENT ON" : "")")
}
test("a film is watched meanwhile") {
    let a = App(), who = NSObject(); a.start([101]); turn(20) { a.share(101) > 0.3 }
    a.m.hold(true, by: who); turn(1); let had = fetched(), busy = a.m.isBusy; turn(2); let still = fetched()
    a.m.hold(false, by: who); turn(30) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil && !busy && still - had < 2 && fetched() < MB + 30, said(g))
}
test("somebody else has the only connection") {
    // The provider refuses for a while.
    let a = App(); _ = get("/_set?busy=1"); a.start([101]); turn(12) { a.m.saying(a.ref(101).key).contains("connection") }
    let words = a.m.saying(a.ref(101).key); _ = get("/_set?busy=0"); turn(40) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil && words == "Waiting for a free connection", "\(said(g)), it said: \(words)")
}
test("iOS is refused, and gets it later") {
    let a = App(); a.start([101]); turn(20) { a.share(101) > 0.3 }
    _ = get("/_set?busy=1"); a.leave(); turn(8); _ = get("/_set?busy=0"); turn(12); let words = a.m.records.first?.failure ?? ""
    a.back(); turn(40) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil, "\(said(g)), it said: \(words)")
}
test("somebody else is watching for a good while after the app was left") {
    let a = App(); a.start([101, 103]); turn(20) { a.share(101) > 0.3 }
    _ = get("/_set?busy=1"); a.leave(); turn(24); let later = Job.all.compactMap(\.notBefore).count; _ = get("/_set?busy=0"); turn(60) { a.there == 2 }
    let g = a.good(2); a.close(); return (g == nil && later == 1, "\(said(g)), \(later) that iOS tries again later")
}
for how in ["clip", "clips"] { test("iOS gets a short film that says there are too many connections, \(how)") {
    let a = App(); a.start([101]); turn(20) { a.share(101) > 0.3 }
    _ = get("/_set?busy=1&refuse=\(how)"); a.leave(); turn(7); let early = a.there; _ = get("/_set?busy=0"); a.back(); turn(40) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil && early == 0, "\(said(g))\(early > 0 ? ", TAKEN FOR THE FILM" : "")")
} }
for how in ["clip", "clips"] { test("the second one is refused with a short film while the app is away, \(how)") {
    let a = App(); a.start([101, 103]); turn(20) { a.share(101) > 0.3 }
    a.leave(); turn(20) { a.there == 1 }; _ = get("/_set?busy=1&refuse=\(how)"); turn(6); let early = a.there; _ = get("/_set?busy=0"); turn(5); a.back(); turn(40) { a.there == 2 }
    let g = a.good(2); a.close(); return (g == nil && early == 1, "\(said(g))\(early > 1 ? ", TAKEN FOR THE FILM" : "")")
} }
test("one is given up, and all are deleted", "limit=2&rate=3e7") {
    let a = App(allowed: 2); a.start([101, 103, 105]); turn(20) { a.share(101) > 0.3 }
    a.m.cancel(a.ref(101)); turn(20) { a.there == 1 }; let left = a.m.records.map(\.title); a.leave(); turn(0.5); a.m.cancel(a.ref(105)); turn(1); let busy = a.m.isBusy, g = a.good(1)
    a.m.deleteAll(); turn(0.5); let n = ((try? FileManager.default.contentsOfDirectory(atPath: DownloadManager.folder.path)) ?? []).count
    a.close(); return (g == nil && left == ["Film 105", "Film 103"] && !busy && n == 1, "\(said(g)) of \(left), \(n - 1) files at the end")
}
test("only over Wi-Fi") {
    let a = App(); a.m.onMobile = false; a.start([101]); turn(20) { a.share(101) > 0.3 }
    NWPathMonitor.now = NWPath(kind: .cellular); turn(1); let had = fetched(), words = a.m.records.first?.failure ?? ""; turn(2); let still = fetched()
    NWPathMonitor.now = NWPath(); turn(30) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil && still - had < 2 && words == "Waits for Wi-Fi.", "\(said(g)), it said: \(words)")
}
test("no internet for a while") {
    let a = App(); a.start([101]); turn(20) { a.share(101) > 0.3 }
    NWPathMonitor.now = NWPath(status: .unsatisfied); _ = get("/_set?drop=1000"); turn(1); _ = get("/_set?drop=0"); NWPathMonitor.now = NWPath(); turn(40) { a.there == 1 }
    let g = a.good(1); a.close(); return (g == nil, said(g))
}
// After a restart, before the phone is unlocked for the first time, nothing of the app's can be read. (A folder in its place can't be either.)
for swiped in [false, true] { test("started before the phone was unlocked\(swiped ? ", swiped away before" : "")", "rate=1.5e7") {
    let list = DownloadManager.folder.appendingPathComponent("downloads.json"), aside = FileManager.default.temporaryDirectory.appendingPathComponent("aside.json"), files = FileManager.default
    func names() -> Set<String> { Set((try? files.contentsOfDirectory(atPath: DownloadManager.folder.path)) ?? []) }
    var a = App(); a.start([101, 103]); turn(20) { a.there == 1 && a.share(103) > 0.3 }
    a.close(swiped: swiped); let had = names()
    try? files.removeItem(at: aside); try! files.moveItem(at: list, to: aside); try! files.createDirectory(at: list, withIntermediateDirectories: false)
    a = App(inBackground: true); turn(3); let kept = names(), none = a.m.records.isEmpty
    try! files.removeItem(at: list); try! files.moveItem(at: aside, to: list)
    NotificationCenter.default.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil); a.back(); turn(40) { a.there == 2 }
    let g = a.good(2); a.close(); return (g == nil && none && had.isSubset(of: kept), "\(said(g)), before that \(had.count) files, and \(kept.count) while it couldn't be read")
} }
print("failed: \(fails)"); exit(fails == 0 ? 0 : 1)
