// The downloader against the pretend provider: fetch BASE_URL MEDIA_DIR [part of a test's name]
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

setvbuf(stdout, nil, _IOLBF, 0)
let base = CommandLine.arguments[1], media = CommandLine.arguments[2], only = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : ""
nonisolated(unsafe) var fails = 0
func check(_ ok: Bool, _ what: String) { print((ok ? "ok    " : "FAIL  ") + what); if !ok { fails += 1 } }
func get(_ q: String) -> [String: Any] {
    let d = try? Data(contentsOf: URL(string: base + q)!)
    return d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
}
let plain = "limit=1&linger=1&drop=0&rate=0&first=0&full=0&whole=0&size=0&refuse=no&busy=0"
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fetch-\(getpid())")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let film = URL(fileURLWithPath: media + "/movie.mkv"), whole = try! Data(contentsOf: film)

struct Told { var end: Fetcher.End?, took = 0.0, most = 0, same = false, connections = 0, refused = 0, open = 0, speeds: [Double] = [], bytes: Int64 = 0, backwards = false }
func turn(_ secs: Double, until f: () -> Bool = { false }) { let t = Date(); while !f(), Date().timeIntervalSince(t) < secs { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
/// Fetches the film with these settings of the provider. `during`: something that happens at so many seconds.
func fetch(_ q: String, most: Int = 1, limit: Double = 60, name: String = "a", path: String = "/movie/u/p/101.mkv", keep: Bool = false, during: [(Double, (Fetcher) -> Void)] = []) -> Told {
    let file = dir.appendingPathComponent(name + ".part"), notes = dir.appendingPathComponent(name + ".json")
    if !keep { try? FileManager.default.removeItem(at: file); try? FileManager.default.removeItem(at: notes) }
    _ = get("/_set?" + plain); _ = get("/_set?" + q); turn(1.2); _ = get("/_reset")
    var told = Told(), last: Int64 = 0
    var r = URLRequest(url: URL(string: base + path)!); r.setValue("RiggyIPTV", forHTTPHeaderField: "User-Agent")
    let from = Date()
    let f = Fetcher(r, file: file, notes: notes, most: most, onChange: { n in
        told.most = max(told.most, n.lanes); told.speeds.append(n.speed); if n.bytes < last { told.backwards = true }; last = n.bytes
    }, onEnd: { told.end = $0; told.took = Date().timeIntervalSince(from) })
    f.start()
    var todo = during
    turn(limit) { if let d = todo.first, Date().timeIntervalSince(from) > d.0 { todo.removeFirst(); d.1(f) }; return told.end != nil }
    let p = f.stop(); told.bytes = p.bytes
    let s = get("/_stats"); told.connections = s["connections"] as? Int ?? -1; told.refused = s["refused"] as? Int ?? -1; told.open = s["most"] as? Int ?? -1
    if let d = try? Data(contentsOf: file, options: .mappedIfSafe) { told.same = d == whole }
    return told
}
func test(_ name: String, _ f: () -> (Bool, Told, String)) {
    guard only.isEmpty || name.contains(only) else { return }
    let (ok, t, more) = f()
    check(ok, "\(name): \(t.end.map { "\($0)" } ?? "still going") after \(String(format: "%.1f", t.took)) s, \(t.same ? "the same file" : "\(t.bytes) bytes"), \(t.connections) connections, \(t.open) at a time, \(t.refused) refused\(t.backwards ? ", BACKWARDS" : "")\(more)")
}
print("the film has \(whole.count) bytes")

test("one connection") { let t = fetch("limit=1"); return (t.end == .whole && t.same && t.open == 1 && t.refused == 0 && !t.backwards, t, "") }
// 25 million bytes a second for each connection.
let alone = fetch("limit=1&rate=2.5e7", limit: 30)
test("one connection of 25 MB/s") { (alone.end == .whole && alone.same && alone.took > 6, alone, "") }
test("four connections of 25 MB/s each") { let t = fetch("limit=4&rate=2.5e7", most: 4); return (t.end == .whole && t.same && t.open == 4 && t.took < alone.took * 0.5 && t.refused <= 4 && !t.backwards, t, "") }
test("more than the provider gives") { let t = fetch("limit=2&rate=2.5e7", most: 4); return (t.end == .whole && t.same && t.open == 2 && t.refused <= 3 && t.took < alone.took * 0.8, t, "") }
test("the oldest is cut for one more") { let t = fetch("limit=2&rate=2.5e7&refuse=oldest", most: 4); return (t.end == .whole && t.same && t.took < alone.took * 1.6, t, "") }
test("one connection too many gets a page") { let t = fetch("limit=2&rate=2.5e7&refuse=page", most: 4); return (t.end == .whole && t.same && t.open == 2, t, "") }
for how in ["clip", "clips"] {
    test("one connection too many gets a short film, \(how)") { let t = fetch("limit=2&rate=2.5e7&refuse=\(how)", most: 4); return (t.end == .whole && t.same && t.open == 2, t, "") }
    test("somebody else has them all for a while, and it gets a short film, \(how)") {
        let t = fetch("limit=1&busy=1&rate=5e7&refuse=\(how)", limit: 60, during: [(4, { _ in _ = get("/_set?busy=0") }), (8, { _ in _ = get("/_set?busy=1&drop=1") }), (9, { _ in _ = get("/_set?drop=0") }), (20, { _ in _ = get("/_set?busy=0") })])
        return (t.end == .whole && t.same && !t.backwards, t, "")
    }
}
// The first quarter at 6 MB/s, the rest at 0.6: without asking again that takes 229 seconds.
test("fast at first, then slow") { let t = fetch("limit=1&rate=6e5&first=0.25&full=6e6", limit: 150); return (t.end == .whole && t.same && t.open == 1 && t.took < 130, t, ", asked \(t.connections) times") }
// The line itself gets slow, for everything: asking again and again would only cost time.
test("the line gets slow") {
    let t = fetch("limit=1&rate=2e7", limit: 70, during: [(4.0, { _ in _ = get("/_set?rate=1e6&first=0") })]); return (t.end == nil && t.connections <= 3, t, ", asked \(t.connections) times")
}
test("cut now and then") { let t = fetch("limit=1&drop=3e7"); return (t.end == .whole && t.same && t.connections >= 5, t, "") }
test("cut now and then, three connections") { let t = fetch("limit=3&drop=2e7", most: 3); return (t.end == .whole && t.same, t, "") }
test("not in parts") { let t = fetch("limit=4&whole=1&rate=6e7", most: 4); return (t.end == .whole && t.same && t.connections == 1, t, "") }
test("stopped and gone on") {
    let a = fetch("limit=2&rate=2.5e7", most: 2, limit: 1.6, name: "b"), b = fetch("limit=2&rate=2.5e7", most: 2, name: "b", keep: true)
    return (a.end == nil && a.bytes > 20_000_000 && b.end == .whole && b.same && b.took < alone.took * 0.5, b, ", \(a.bytes / 1_000_000) MB the first time")
}
test("the app is left") {
    // What's missing is fetched some other way, as iOS's own downloader does, and one of the parts is only half in its place when the app is closed.
    let a = fetch("limit=3&rate=2.5e7", most: 3, limit: 1.5, name: "f"), file = dir.appendingPathComponent("f.part"), notes = dir.appendingPathComponent("f.json")
    let gaps = Fetcher.pieces(notes, of: file).gaps
    for (i, g) in gaps.enumerated() {
        let piece = dir.appendingPathComponent("f~\(g.from)~\(g.to).piece"); try! whole[Int(g.from)..<Int(g.to)].write(to: piece)
        if i == 0 {
            let half = g.count / 3, f = try! FileHandle(forWritingTo: file); try! f.seek(toOffset: UInt64(g.from + half)); try! f.write(contentsOf: whole[Int(g.from + half)..<Int(g.to)]); try! f.close()
            let p = try! FileHandle(forWritingTo: piece); try! p.truncate(atOffset: UInt64(half)); try! p.close()
        }
        if !Fetcher.place(piece, g, in: file, notes: notes) { print("not placed") }
        if FileManager.default.fileExists(atPath: piece.path) { print("the part is still there") }
    }
    let p = Fetcher.pieces(notes, of: file)
    return (a.end == nil && gaps.count >= 2 && p.isWhole && (try? Data(contentsOf: file, options: .mappedIfSafe)) == whole, a, ", \(gaps.count) parts were missing, \(p.isWhole ? "none now" : "\(p.gaps)")")
}
test("one at first, then more") {
    // With 6 MB/s that would be half a minute.
    let t = fetch("limit=4&rate=6e6", most: 1, during: [(1.0, { $0.most = 4 })]); return (t.end == .whole && t.same && t.open == 4 && t.took < 13, t, "")
}
test("fewer, and more again") {
    let t = fetch("limit=4&rate=2.5e7&linger=0.3", most: 4, during: [(1.0, { $0.most = 1 }), (2.5, { $0.most = 3 })]); return (t.end == .whole && t.same, t, "")
}
test("busy at first") {
    // Somebody else has the only connection for a few seconds.
    let t = fetch("limit=1&linger=5"); return (t.end == .whole && t.same, t, "")
}
test("another film since then") {
    let a = fetch("limit=1&rate=2.5e7", limit: 2, name: "c"), b = fetch("limit=1&size=1000", name: "c", keep: true)
    let d = try? Data(contentsOf: dir.appendingPathComponent("c.part"), options: .mappedIfSafe)
    return (a.bytes > 10_000_000 && b.end == .whole && d.map { $0.count == whole.count - 1000 && $0 == whole.prefix(whole.count - 1000) } == true, b, "")
}
test("not there") { let t = fetch("limit=1", limit: 20, path: "/nothing/101.mkv"); return (t.end == .gone && t.took < 3, t, "") }
test("refused for good") { let t = fetch("limit=1&linger=1e9", limit: 90, name: "d"); _ = get("/_set?linger=0"); return (t.end == .refused(401), t, "") }
test("no internet") {
    let r = URLRequest(url: URL(string: "http://127.0.0.1:9/x.mkv")!); var e: Fetcher.End?, t = Told()
    let f = Fetcher(r, file: dir.appendingPathComponent("e"), notes: dir.appendingPathComponent("e.json"), most: 2, onChange: { _ in }, onEnd: { e = $0 }), from = Date()
    f.start(); turn(70) { e != nil }; t.end = e; t.took = Date().timeIntervalSince(from)
    return (e == .lost(offline: false), t, "")
}
// How fast it comes in, for the check of the connection.
func probe(_ q: String, path: String = "/movie/u/p/101.mkv", seconds: Double = 4, most: Int = 60_000_000) -> (Prober.Told, Double, [Double]) {
    _ = get("/_set?" + plain); _ = get("/_set?" + q); turn(1.2); _ = get("/_reset")
    var r = URLRequest(url: URL(string: base + path)!); r.setValue("bytes=0-", forHTTPHeaderField: "Range")
    let from = Date(), lock = NSLock()
    nonisolated(unsafe) var told: Prober.Told?, speeds: [Double] = []
    Task { let t = await Prober.run(r, seconds: seconds, most: most) { s in lock.lock(); speeds.append(s); lock.unlock() }; lock.lock(); told = t; lock.unlock() }
    turn(40) { lock.lock(); defer { lock.unlock() }; return told != nil }
    lock.lock(); defer { lock.unlock() }
    return (told ?? .init(), Date().timeIntervalSince(from), speeds)
}
if only.isEmpty || "speed".contains(only) {
    for (rate, wanted) in [("5e6", 40e6), ("1e6", 8e6)] {
        let (t, took, all) = probe("limit=1&rate=\(rate)"), bits = t.bits ?? 0
        check(abs(bits - wanted) < wanted * 0.15 && took < 7 && all.count > 5, "a provider of \(Int(wanted / 1e6)) Mbit/s: \(Int(bits / 1e6)) after \(String(format: "%.1f", took)) s, told \(all.count) times, first answer after \(String(format: "%.2f", t.first ?? -1)) s")
    }
    let (t, took, _) = probe("limit=1", most: 40_000_000); check((t.bits ?? 0) > 200e6 && t.bytes < 45_000_000 && took < 4, "a fast one gives no more than it has to: \(t.bytes / 1_000_000) MB, \(Int((t.bits ?? 0) / 1e6)) Mbit/s")
    let (n, _, _) = probe("limit=1", path: "/nothing/101.mkv"); check(n.code == 404 && n.bits == nil, "not there: \(n.code)")
    let (b, _, _) = probe("limit=1&busy=1"); check((b.code == 401 || b.code == 403) && b.bits == nil, "somebody else has the connection: \(b.code)")
    let s = get("/_stats"); check((s["active"] as? Int ?? 0) == 0, "and it lets go of every one")
}
_ = get("/_set?" + plain)
try? FileManager.default.removeItem(at: dir)
print("failed: \(fails)"); exit(fails == 0 ? 0 : 1)
