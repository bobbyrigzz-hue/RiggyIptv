// Command-line checks for the shared core logic. CI compiles this together with Shared/Core on macOS:
//   swiftc -O Shared/Core/*.swift Tests/main.swift -o corechecks && ./corechecks
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

var failures = 0
var passes = 0

func check(_ ok: Bool, _ name: String, file: String = #file, line: Int = #line) {
    if ok { passes += 1 } else { failures += 1; print("FAIL \(name) (line \(line))") }
}

func eq<T: Equatable>(_ a: T, _ b: T, _ name: String, line: Int = #line) {
    if a == b { passes += 1 } else { failures += 1; print("FAIL \(name) (line \(line)): got \(a), expected \(b)") }
}

// MARK: M3U

let m3u = """
\u{FEFF}#EXTM3U url-tvg="http://guide.example/epg.xml.gz,http://other" catchup="shift" catchup-days="3"
#EXTINF:-1 tvg-id="bbc1.uk" tvg-name="BBC One" tvg-logo="http://l/bbc.png" group-title="UK, Main",BBC One HD
http://srv/live/u/p/101.ts
#EXTINF:-1 tvg-id="" group-title="Movies",The Film (2021)
http://srv/movie/u/p/5.mkv
#EXTINF:-1 group-title="Shows",My Show S01E02 The Second
http://srv/series/u/p/77.mp4
#EXTINF:-1 group-title="Shows",My Show S01 E01 - Pilot
http://srv/series/u/p/76.mp4
#EXTINF:-1,Same URL again
#EXTVLCOPT:http-user-agent=Kodi
http://srv/live/u/p/101.ts|Referer=http://ref
"""
let r = M3uParser.parse(m3u)
eq(r.entries.count, 5, "m3u entry count")
eq(r.epgUrl, "http://guide.example/epg.xml.gz", "m3u epg url")
eq(r.entries[0].group, "UK, Main", "m3u group with comma")
eq(r.entries[0].name, "BBC One HD", "m3u title")
eq(r.entries[0].catchupDays, 3, "m3u header catch-up days")
eq(r.entries[4].userAgent, "Kodi", "m3u vlcopt user agent")
eq(r.entries[4].referrer, "http://ref", "m3u pipe referrer")
eq(r.entries[4].url, "http://srv/live/u/p/101.ts", "m3u pipe stripped")
let lib = M3uParser.toLibrary(playlistId: "p1", result: r)
eq(lib.live.channels.count, 2, "m3u live count")
check(lib.live.channels[0].id != lib.live.channels[1].id, "m3u duplicate URLs get unique ids")
eq(lib.movies.movies.first?.year ?? "", "2021", "m3u movie year")
eq(lib.series.series.count, 1, "m3u series grouped")
let eps = lib.seasons[lib.series.series[0].ref.id]?.first?.episodes ?? []
eq(eps.map(\.number), [1, 2], "m3u episodes sorted")
eq(eps.first?.title ?? "", "Pilot", "m3u episode title")

// MARK: Xtream

let auth = try! XtreamParser.parseAuth(try! J.parse("""
{"user_info":{"auth":1,"status":"Active","exp_date":"4102444800","max_connections":"2","active_cons":0,"allowed_output_formats":["m3u8","ts"]},"server_info":{"timezone":"Europe/London"}}
"""))
eq(auth.maxConnections, 2, "xtream max connections")
eq(auth.serverTimezone, "Europe/London", "xtream timezone")
eq(XtreamUrls.chooseLiveExt(.auto, allowed: auth.allowedFormats), "ts", "xtream auto ext")
do {
    _ = try XtreamParser.parseAuth(try J.parse(#"{"user_info":{"auth":0}}"#))
    check(false, "xtream refused login throws")
} catch { check(((error as? UserFacingError)?.message ?? "").hasPrefix("Login refused"), "xtream refused message") }
eq(XtreamUrls.normalizeServer(" http://a.b:8080/player_api.php?x=1 "), "http://a.b:8080", "normalize server")
eq(XtreamUrls.normalizeServer("Http://A.b:8080/"), "http://A.b:8080", "a capital H in the address")
eq(XtreamUrls.tidyScheme("HTTPS://a.b/Live/U/P/1.ts"), "https://a.b/Live/U/P/1.ts", "only the start of an address changes")
let link = XtreamUrls.parseGetPhpLink("http://a.b:80/get.php?username=bob%40x&password=p+w&type=m3u")
eq(link?.username ?? "", "bob@x", "get.php username")
eq(link?.password ?? "", "p w", "get.php password")
let acct = XtreamAccount(server: "http://h:1/", username: "a b", password: "p&q")
eq(acct.liveUrl("9", ext: "ts"), "http://h:1/live/a+b/p%26q/9.ts", "xtream live url encoding")
let ch = XtreamParser.parseLive(try! J.parse(#"{"stream_id":12,"name":" News ","category_id":"3","tv_archive":1,"tv_archive_duration":"5","num":4}"#),
                                playlistId: "p", cats: ["3": "UK"], ext: "ts")
eq(ch?.catchupDays ?? 0, 5, "xtream catch-up days")
eq(ch?.group ?? "", "UK", "xtream category")
eq(ch?.name ?? "", "News", "xtream name trimmed")
let seasons = XtreamParser.parseSeriesInfo(try! J.parse("""
{"seasons":[{"season_number":1,"name":"Season One"}],"episodes":{"2":[{"id":"21","episode_num":"1","title":"A","container_extension":"mkv","info":{"duration":"00:45:00"}}],"1":[{"id":"12","episode_num":2,"title":"B"},{"id":"11","episode_num":1,"title":"C"}]}}
"""), playlistId: "p")
eq(seasons.map(\.number), [1, 2], "series seasons sorted")
eq(seasons[0].name, "Season One", "series season name")
eq(seasons[0].episodes.map(\.title), ["C", "B"], "series episodes sorted")
eq(seasons[1].episodes[0].durationSecs, 2700, "series duration parsed")
let table = XtreamParser.parseEpgTable(try! J.parse("""
{"epg_listings":[{"title":"TmV3cw==","description":"","start":"2024-01-01 20:00:00","start_timestamp":"1704139200","stop_timestamp":"1704142800","has_archive":1}]}
"""), channelId: "x")
eq(table.first?.title ?? "", "News", "epg table base64 title")
eq(table.first?.serverStart ?? "", "2024-01-01:20-00", "epg table server start")
check(table.first?.hasArchive == true, "epg table archive flag")

// MARK: guide

eq(XmltvTime.parse("20240101203000 +0100"), 1_704_137_400_000, "xmltv time with offset")
eq(XmltvTime.parse("20240101203000"), 1_704_141_000_000, "xmltv time utc")
eq(XmltvTime.parse("bad"), 0, "xmltv bad time")
eq(EpgMatcher.normalize("UK: BBC One HD"), "bbcone", "epg normalize")
let xml = """
<?xml version="1.0"?><tv><channel id="BBC1.uk"><display-name>BBC One</display-name></channel>
<channel id="other"><display-name>Other</display-name></channel>
<programme channel="bbc1.uk" start="\(fmtX(nowMs() - 600_000))" stop="\(fmtX(nowMs() + 600_000))"><title>Now Show</title><desc>D</desc></programme>
<programme channel="other" start="\(fmtX(nowMs()))" stop="\(fmtX(nowMs() + 600_000))"><title>Skip</title></programme>
</tv>
"""
func fmtX(_ ms: Int) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMddHHmmss"
    return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) + " +0000"
}
let tmp = FileManager.default.temporaryDirectory
let xmlFile = tmp.appendingPathComponent("guide-test.xml"), guideFile = tmp.appendingPathComponent("guide-test.guide")
let guideChannels = [Channel(ref: MediaRef(playlistId: "p", kind: .live, id: "1"), name: "BBC One", group: "UK", epgId: "")]

/// Reads a guide as the app does, through a room of some size.
func readGuide(_ next: @escaping (UnsafeMutableBufferPointer<UInt8>) throws -> Int, now: Int = nowMs(), before: Int = 3 * 3_600_000, after: Int = 8 * Catchup.dayMs, most: Int = 2_000_000, buffer: Int = 1 << 20,
               wanted: @escaping (String, [String]) -> Bool = { _, _ in true }) throws -> (EpgData?, String) {
    let w = try GuideWriter(guideFile)
    let said = try XmltvReader(now: now, keepBeforeMs: before, keepAfterMs: after, maxProgrammes: most, into: w, buffer: buffer, wanted: wanted).read(next)
    try w.finish(madeAt: now, key: 77, warning: said)
    return (EpgData(guideFile), said)
}
/// The bytes of a text, a few at a time.
func bytes(_ d: [UInt8], step: Int = .max) -> (UnsafeMutableBufferPointer<UInt8>) throws -> Int {
    var at = 0
    return { room in
        let n = min(room.count, step, d.count - at)
        for i in 0..<n { room[i] = d[at + i] }
        at += n
        return n
    }
}
do {
    try! xml.write(to: xmlFile, atomically: true, encoding: .utf8)
    var file = xmlFile
    // linux: skip
    let gz = tmp.appendingPathComponent("guide-test.xml.gz")
    func zip(_ from: URL) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/gzip"); p.arguments = ["-k", "-f", from.path]; try! p.run(); p.waitUntilExit() }
    zip(xmlFile)
    file = gz
    // Two of them one after the other are one
    let half = xml.index(xml.startIndex, offsetBy: xml.count / 2)
    func joined(_ parts: [String], _ name: String) -> URL {
        var all = Data(); let one = tmp.appendingPathComponent("part.xml")
        for part in parts { try! part.write(to: one, atomically: true, encoding: .utf8); zip(one); all += try! Data(contentsOf: one.appendingPathExtension("gz")) }
        let u = tmp.appendingPathComponent(name); try! all.write(to: u); return u
    }
    let long = (0..<60_000).map { "Line \($0) is \(($0 &* 7919) % 10007).\n" }.joined()
    for (name, u, whole, step) in [("a .gz", gz, xml, 100), ("two .gz in one", joined([String(xml[..<half]), String(xml[half...])], "two.gz"), xml, 100),
                                   ("long ones", joined([long, "", xml, long, "end"], "long.gz"), long + xml + long + "end", 65_536), ("a short one last", joined([long, "x"], "short.gz"), long + "x", 1000)] {
        let source = try! Unpacked(u); var got: [UInt8] = []; let room = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: step)
        while case let n = try! source.next(room), n > 0 { got += room[0..<n] }
        eq(String(decoding: got, as: UTF8.self) == whole, true, "\(name) unpacked, \(got.count) of \(whole.utf8.count)"); room.deallocate()
    }
    let cut = try! Data(contentsOf: gz); try! cut.prefix(cut.count - 60).write(to: tmp.appendingPathComponent("cut.gz"))
    let source = try! Unpacked(tmp.appendingPathComponent("cut.gz")); let r = try! readGuide(source.next)
    check(r.1.contains("damaged"), "a .gz that was cut off")
    // linux: go on
    let source2 = try! Unpacked(file)
    let (data, said) = try! readGuide(source2.next, wanted: EpgMatcher.wantedPredicate(guideChannels))
    let epg = data!
    eq(said, "", "nothing to say about it"); eq(epg.programmeCount, 1, "xmltv keeps wanted channel only"); eq(epg.key, 77, "its key"); check(!epg.isEmpty, "not empty")
    let match = EpgMatcher.match(guideChannels, epg), n = match[guideChannels[0].id] ?? -1
    eq(epg.list(n).first?.channelId ?? "", "bbc1.uk", "epg matched by name")
    eq(epg.nowNext(n, now: nowMs()).0?.title ?? "", "Now Show", "epg now"); eq(epg.nowNext(n, now: nowMs()).0?.description ?? "", "D", "what it's about")
    check(epg.nowNext(n, now: nowMs()).1 == nil && epg.nowNext(n, now: nowMs() + 3_600_000).0 == nil && epg.nowNext(-1, now: 0).0 == nil && epg.nowNext(99, now: 0).1 == nil, "nothing after it")
}

// A guide read by the byte says the same as Apple's XMLParser does.
final class Reference: NSObject, XMLParserDelegate {
    var out: [String: [Programme]] = [:], names: [String: [String]] = [:]
    private var id = "", start = 0, stop = 0, title: String?, desc: String?, text = "", inside = "", inChannel = false
    static func tidy(_ s: String) -> String { s.split(whereSeparator: { $0 == " " || $0.isNewline || $0 == "\t" }).joined(separator: " ") }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        if e == "channel" { id = (a["id"] ?? "").trimmed.lowercased(); names[id] = []; inChannel = true }
        if e == "programme" { id = (a["channel"] ?? "").trimmed.lowercased(); start = XmltvTime.parse(a["start"] ?? ""); stop = XmltvTime.parse(a["stop"] ?? ""); title = nil; desc = nil }
        if ["title", "desc", "display-name"].contains(e) { inside = e; text = "" }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if !inside.isEmpty { text += s } }
    func parser(_ p: XMLParser, foundCDATA d: Data) { if !inside.isEmpty { text += String(decoding: d, as: UTF8.self) } }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        if e == inside {
            inside = ""
            if e == "title", title == nil { title = Self.tidy(text) }
            if e == "desc", desc == nil { desc = text.trimmed }
            if e == "display-name", inChannel, !Self.tidy(text).isEmpty { names[id]!.append(Self.tidy(text)) }
        }
        if e == "channel" { inChannel = false }
        if e == "programme", start > 0, let t = title, !t.isEmpty { out[id, default: []].append(Programme(channelId: id, start: start, stop: stop <= start ? start + 1_800_000 : stop, title: t, description: desc ?? "")) }
    }
    /// By time, each start once, and none longer than until the next one.
    func list(_ id: String) -> [Programme] {
        var l: [Programme] = []
        for (_, p) in (out[id] ?? []).enumerated().sorted(by: { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }) {
            if let x = l.last { if x.start == p.start { continue }; if x.stop > p.start { l[l.count - 1].stop = p.start } }
            l.append(p)
        }
        return l
    }
}
do {
    var seed: UInt64 = 7
    func dice(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((seed >> 33) % UInt64(n)) }
    let bits = ["News", " ", "&amp;", "&lt;b&gt;", "é", "日本", "&#39;", "&#x1F31F;", "\n", "  ", "&quot;Q&quot;", "<![CDATA[a <b> & c]]>", "ⱽᴵᴾ", "1", "-->", "]]&gt;", "'", "x", "Ω", "."]
    func words(_ n: Int) -> String { (0..<dice(n)).map { _ in bits[dice(bits.count)] }.joined() }
    func stamp(_ s: Int) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMddHHmmss"
        return f.string(from: Date(timeIntervalSince1970: Double(s)))
    }
    let zero = 1_700_000_000
    func guide(_ n: Int) -> String {
        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE tv SYSTEM \"xmltv.dtd\">\n<!-- <programme> not one --><tv generator-info-name=\"a > b\">"
        for c in 0..<9 {
            let q = dice(2) == 0 ? "\"" : "'"
            x += "<channel \(dice(2) == 0 ? "\n" : "")id=\(q)Ch\(c)&amp;.UK\(q)>" + (0..<dice(3)).map { _ in "<display-name lang=\"en\">\(words(4))</display-name>" }.joined() + (dice(2) == 0 ? "<icon src=\"http://a/b.png\" />" : "") + "</channel>\n"
        }
        for _ in 0..<n {
            let c = dice(11), a = zero + dice(900) * 300, zone = ["", " +0000", " +0200", " -0130"][dice(4)]
            let st = "start=\"\(stamp(a))\(zone)\"", en = dice(9) == 0 ? "" : "stop='\(stamp(a + dice(8) * 900))\(zone)'", ch = "channel=\"Ch\(c)&amp;.UK\""
            x += "<programme " + [[st, en, ch], [ch, st, en], [en, ch, st]][dice(3)].joined(separator: dice(4) == 0 ? "\n  " : " ") + (dice(5) == 0 ? " >" : ">")
            if dice(6) == 0 { x += "<!-- </programme> -->" }
            var parts = ["<title lang=\"en\">\(words(6))</title>", dice(3) == 0 ? "" : "<desc>\(words(20))</desc>", "<category>\(words(2))</category>", dice(4) == 0 ? "<title>second</title>" : "", dice(4) == 0 ? "<desc/>" : "", "<icon src='x>y'/>", dice(5) == 0 ? "<titles>no</titles>" : ""]
            parts.sort { _, _ in dice(2) == 0 }
            x += parts.joined(separator: dice(2) == 0 ? "\n" : "") + "</programme>\n"
        }
        return x + "</tv>\n"
    }
    func agree(_ x: String, _ buffer: Int, _ step: Int) {
        let r = Reference(), p = XMLParser(data: Data(x.utf8)); p.delegate = r
        guard p.parse() else { return check(false, "the test's own guide isn't right: \(p.parserError.debugDescription)") }
        guard let (data, said) = try? readGuide(bytes(Array(x.utf8), step: step), now: zero * 1000, before: Catchup.dayMs, after: 30 * Catchup.dayMs, buffer: buffer), let g = data else { return check(false, "a guide can't be read") }
        eq(said, "", "a whole guide")
        for id in r.out.keys.sorted() {
            let a = g.list(id), b = r.list(id)
            if a != b, let i = (0..<max(a.count, b.count)).first(where: { $0 >= a.count || $0 >= b.count || a[$0] != b[$0] }) { return check(false, "\(id), programme \(i), through \(buffer): got \(i < a.count ? "\(a[i])" : "none"), expected \(i < b.count ? "\(b[i])" : "none")") }
            if let n = g.number(id) {
                eq(g.names(n), r.names[id] ?? [], "the names of \(id)")
                for t in stride(from: (zero - 3000) * 1000, to: (zero + 280_000) * 1000, by: 7_777_000) { let (x, y) = (g.nowNext(n, now: t), EpgMatcher.nowNext(a, now: t)); if x.0 != y.0 || x.1 != y.1 { return check(false, "now and next on \(id) at \(t)") } }
            }
        }
        eq(g.programmeCount, r.out.keys.reduce(0) { $0 + r.list($1).count }, "nothing more than there is"); check(g.list("ch99").isEmpty, "a channel that isn't there")
    }
    for (n, buffer, step) in [(300, 1 << 20, Int.max), (300, 64, 7), (200, 100, 100), (300, 1000, 333), (0, 64, 1), (1500, 4096, 5000)] { agree(guide(n), buffer, step) }
    // Cut off anywhere
    let whole = Array(guide(60).utf8)
    var odd = 0
    for cut in stride(from: 0, to: whole.count - 7, by: 97) {
        let r = try? readGuide(bytes(Array(whole[0..<cut])), now: zero * 1000, before: Catchup.dayMs, after: 30 * Catchup.dayMs, buffer: 200)
        if let r { if !r.1.contains("damaged") || r.0 == nil { odd += 1 } } else if cut > 400 { odd += 1 }
    }
    eq(odd, 0, "a guide that was cut off is told, and what came is kept")
    // Things that aren't right
    func titles(_ s: String, _ most: Int = 100) -> [String] { ((try? readGuide(bytes(Array(s.utf8)), now: zero * 1000, before: Catchup.dayMs, most: most))?.0).map { g in g.all.sorted().flatMap { g.list($0).map(\.title) } } ?? ["?"] }
    let at = "start=\"\(stamp(zero))\" stop=\"\(stamp(zero + 1800))\"", later = "start=\"\(stamp(zero + 1800))\" stop=\"\(stamp(zero + 3600))\""
    eq(titles("<html><body>Sorry</body></html>"), ["?"], "not a guide"); eq(titles(""), ["?"], "nothing at all")
    eq(titles("<tv><programme \(at) channel=\"a\"><title>One<programme \(later) channel=\"a\"><title>Two</title></programme></tv>"), ["One", "Two"], "one that was never closed")
    eq(titles("<TV><PROGRAMME \(at.replacingOccurrences(of: "start", with: "START")) CHANNEL=\"a\"><TITLE>Big</TITLE></PROGRAMME></TV>"), ["Big"], "capitals")
    eq(titles("<tv><programme \(at) channel=\"a\"><title>Tom &amp;amp; Jerry &amp;#39;s &unknown; AT&T</title></programme></tv>"), ["Tom & Jerry 's &unknown; AT&T"], "written twice over")
    eq(titles("<tv>" + (0..<9).map { "<programme start=\"\(stamp(zero + $0 * 600))\" stop=\"\(stamp(zero + $0 * 600 + 600))\" channel=\"a\"><title>\($0)</title></programme>" }.joined() + "</tv>", 4), ["0", "1", "2", "3"], "no more than there's room for")
    eq(titles("<tv><!DOCTYPE x [ <!ENTITY a \"b>c\"> ]><programme \(at) channel=\"a\"><title>After</title></programme></tv>"), ["After"], "declarations")
    let latin = Array("<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><tv><programme \(at) channel=\"a\"><title>Caf".utf8) + [0xE9] + Array("</title></programme></tv>".utf8)
    eq(try! readGuide(bytes(latin), now: zero * 1000).0?.list("a").first?.title ?? "", "Café", "other letters")
    // A file that isn't one of ours, or not all of it
    _ = try! readGuide(bytes(whole), now: zero * 1000, before: Catchup.dayMs, after: 30 * Catchup.dayMs)
    let good = try! Data(contentsOf: guideFile), broken = tmp.appendingPathComponent("broken.guide")
    var opened = 0
    for k in 0..<300 {
        var d = good
        if k < 100 { d = d.prefix(d.count * k / 100) } else { for _ in 0..<(1 + dice(6)) { d[dice(k < 200 ? 64 : d.count)] = UInt8(dice(256)) } }
        try! d.write(to: broken)
        if let g = EpgData(broken) { opened += 1; for n in g.all { _ = g.list(n); _ = g.nowNext(n, now: zero * 1000); _ = g.names(n) } }
    }
    check(opened < 300 && EpgData(tmp.appendingPathComponent("not there")) == nil, "a damaged file doesn't open, or does no harm")
    // Finding a title
    let (d, _) = try! readGuide(bytes(Array(guide(400).utf8)), now: zero * 1000, before: Catchup.dayMs, after: 30 * Catchup.dayMs)
    var known: [Int32: Bool] = [:], found = 0, expected = 0
    for n in d!.all { found += d!.find(n, from: zero * 1000, to: (zero + 86_400) * 1000, known: &known) { $0.contains("News") }.count; expected += d!.list(n).filter { $0.stop > zero * 1000 && $0.start < (zero + 86_400) * 1000 && $0.title.contains("News") }.count }
    check(found == expected && found > 0, "found by title: \(found) of \(expected)")
}

// Names of channels and guides compared
for (a, b) in [("UK: BBC One HD", "bbcone"), ("|UK| BBC One", "bbcone"), ("[UK] BBC 1 FHD", "bbc1"), ("UK - ITV 2 +1", "itv2plus1"), ("uk| sky sports  f1 ᵁᴴᴰ", "skysportsf1"), ("A&E", "aande"), ("4K", ""), ("  ", ""), ("GR: ΕΡΤ1 HD", "ερτ1"), ("ΑΝΤ1", "αντ1"),
               ("Тнт", "тнт"), ("Canal Física", "canalfisica"), ("TRT 1 ᴴᴰ", "trt1"), ("US-A", "usa"), ("DAZN 1", "dazn1"), ("THE BOX", "thebox"), ("العربية", "العربية"), ("|| x", "x"), ("abc:def", "def"), ("abcd:def", "abcddef")] { eq(EpgMatcher.normalize(a), b, "normalize \(a)") }

// MARK: catch-up

let start = 1_704_139_200_000, stop = start + 3_600_000, now = start + 7_200_000
eq(Catchup.m3uUrl(channelUrl: "http://h/live/u/p/5.ts", type: "xc", source: "", start: start, stop: stop, now: now),
   "http://h/timeshift/u/p/60/2024-01-01:20-00/5.ts", "catch-up xc")
eq(Catchup.m3uUrl(channelUrl: "http://h/ch/index.m3u8?t=1", type: "flussonic", source: "", start: start, stop: stop, now: now),
   "http://h/ch/index-1704139200-3600.m3u8?t=1", "catch-up flussonic")
eq(Catchup.m3uUrl(channelUrl: "http://h/c.ts", type: "append", source: "?s=${start}&d={duration:60}", start: start, stop: stop, now: now),
   "http://h/c.ts?s=1704139200&d=60", "catch-up append template")
eq(Catchup.m3uUrl(channelUrl: "http://h/c.ts", type: "default", source: "http://a/{Y}/{m}/{d}/{H}{M}.ts", start: start, stop: stop, now: now),
   "http://a/2024/01/01/2000.ts", "catch-up default template")
eq(Catchup.m3uUrl(channelUrl: "http://h/c.ts?a=1", type: "shift", source: "", start: start, stop: stop, now: now),
   "http://h/c.ts?a=1&utc=1704139200&lutc=1704146400", "catch-up shift")
eq(Catchup.xtreamStart(for: start, timeZoneId: "Europe/London"), "2024-01-01:20-00", "xtream start in server zone")
eq(Catchup.durationMinutes(Programme(channelId: "", start: 0, stop: 61_000, title: "")), 2, "catch-up minutes round up")
eq(Catchup.later(id: "5|2024-01-01:23-50|60|2024-01-02:00-50", minutes: 15), "5|2024-01-02:00-05|45|2024-01-02:01-05", "skip inside an Xtream recording")
eq(Catchup.later(id: "5|2024-01-01:23-50|60", minutes: 0), "5|2024-01-01:23-50|60", "no skip leaves the recording alone")
eq(Catchup.lengthMs(id: "5|2024-01-01:23-50|60", m3u: false), 3_600_000, "Xtream recording length")
eq(Catchup.lengthMs(id: "a|b|1000|61000", m3u: true), 60_000, "M3U recording length")
check(!Catchup.isWatchable(Programme(channelId: "", start: now - 100, stop: now - 50, title: "", hasArchive: false), days: 1, now: now, trustArchiveFlag: true),
      "catch-up archive flag respected")

check("HtTpS://x".hasPrefixCI("https://") && "#extinf:-1".hasPrefixCI("#EXTINF") && !"http:/".hasPrefixCI("http://") && !"@TTP".hasPrefixCI("`ttp") && "".hasPrefixCI(""), "a beginning in any case")
eq(["  a ", "a", "", " ", "\u{00A0}é\n", "é"].map(\.trimmed), ["a", "a", "", "", "é", "é"], "trimmed")
eq(["7.4", "7", "10", "0", "6.96", "x"].map { XtreamParser.parseMovie(J(["stream_id": "1", "name": "A", "rating": $0]), playlistId: "p", cats: [:])?.rating ?? "" }, ["7.4", "7", "10", "", "7.0", ""], "ratings")
eq(["Film (1999)", "Film", "Film (x)", "(2020) Film (2021)"].map(M3uParser.yearOf), ["1999", "", "", "2020"], "years")
do {
    // What is done by hand says the same as the expressions it took the place of, for twenty thousand odd names.
    let episode = Rx("^(.*?)[\\s._\\-|:]*[Ss](\\d{1,2})[\\s._\\-]*[Ee](\\d{1,3})(?![\\p{L}\\p{N}_])(.*)$"), year = Rx("\\((19|20)\\d{2}\\)")
    let start = Rx("^(\\d{4}-\\d{2}-\\d{2})[ T](\\d{2}):(\\d{2})")
    let bits = ["S", "s", "E", "e", "S01", "s2", "E05", "e123", "E1234", "S123", " ", "  ", ".", "_", "-", "|", ":", "The Show", "x", "é", "(2024)", "(1999", "(2019)", "(1850)", "(20", ")", "7", "12", "ε", "&", "日"]
    let times = ["2024-01-01", " ", "T", "20:05", ":00", "2024", "-", "1", "x", "20-05"]
    var seed: UInt64 = 7, years = 0, episodes = 0, starts = 0, found = 0
    func pick(_ l: [String]) -> String { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return l[Int(seed >> 33) % l.count] }
    for i in 0..<20_000 {
        let n = (0...(i % 9)).map { _ in pick(bits) }.joined(), t = (0...(i % 4)).map { _ in pick(times) }.joined()
        if (year.first(n)?[0] ?? "").trimBoth("()") != M3uParser.yearOf(n) { years += 1 }
        let a = episode.first(n).map { M3uParser.EpisodeName(series: $0[1], season: Int($0[2])!, number: Int($0[3])!, rest: $0[4]) }
        if a != nil { found += 1 }
        if a != M3uParser.episode(n) { episodes += 1; if episodes < 4 { print("differs:", n, a as Any, M3uParser.episode(n) as Any) } }
        if (start.first(t.trimmed).map { "\($0[1]):\($0[2])-\($0[3])" } ?? "") != Catchup.xtreamStartFromServer(t) { starts += 1 }
    }
    eq([years, episodes, starts], [0, 0, 0], "by hand is the same"); eq(found > 100, true, "and there was something to find (\(found))")
}

// Reading a line of a playlist by the byte finds what looking for the pattern found.
do {
    let rx = Rx("([A-Za-z0-9_-]+)=\"([^\"]*)\"")
    func old(_ s: String) -> [String: String] { var out: [String: String] = [:]; for g in rx.all(s) { out[g[1].lowercased()] = g[2].trimmed }; return out }
    for s in [#"#EXTINF:-1 tvg-id="a.uk" tvg-name="UK| Ä, B" tvg-logo="http://x/?a=1&b="  group-title=" UK ⱽᴵᴾ ",Name"#, #"a="1"b="2" c = "3" d="4"#, #"="x" ="y" k=""  K="z""#, #"é="1" x_y-Z9="日本" ="#, "", "\"", "=\"", #"a="b=" c="d""#, #"a=""b="c""#, #"tvg-id=x tvg-chno="5""#] { eq(M3uParser.attributes(s), old(s), "attributes of \(s)") }
    let l = #"#EXTINF:-1 group-title="UK, Main",BBC One, HD"#
    eq(M3uParser.separatorIndex(l).map { String(l[l.index(after: $0)...]) } ?? "", "BBC One, HD", "the comma after the quotes"); check(M3uParser.separatorIndex(#"a="b,c""#) == nil, "no comma outside them")
    let page = "<!DOCTYPE html>\n<html><head><title>Login</title>\n<link href=\"https://example.com/a.css\">\n</head><body>\nYour account has expired.\nSee https://example.com/renew\n</body></html>"
    for x in [page, "Not found", "{\"error\":\"http://x\"}"] { eq(M3uParser.parse(x).entries.count, 0, "no playlist") }
    eq(M3uParser.parse("http://h/a.ts\nudp://@239.0.0.1:1234/b.ts\n\n").entries.map(\.name), ["a.ts", "b.ts"], "nothing but addresses")
    eq(M3uParser.parse("#EXTM3U\n#EXTINF:-1,One\nlive/1.ts\nrubbish").entries.map(\.url), ["live/1.ts"], "after a title anything counts")
    for (a, b) in [("", ""), ("  ", ""), ("A", "A"), (" A B ", "A B"), ("Line\nBreak", "Line Break"), ("A\t\tB", "A B"), ("A  B   C\r\n", "A B C"), ("ΕΡΤ 1", "ΕΡΤ 1"), ("\n", "")] { eq(a.oneLine, b, "one line") }
    do {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Nicosia")!
        let now = 1_798_408_800_000, h = 3_600_000, uk = Locale(identifier: "en_GB") // 28 December 2026, 00:00
        func ends(_ at: Int, _ t: Int) -> String? { XtreamParser.ending(at, now: t, calendar: c, locale: uk) }
        check(ends(0, now) == nil && ends(now + 8 * 24 * h, now) == nil, "no word about it yet")
        eq(ends(now + 7 * 24 * h, now), "Your subscription ends in 7 days, on 4 January.", "a week"); eq(ends(now + 49 * h, now), "Your subscription ends in 2 days, on 30 December.", "two days")
        eq(ends(now + 25 * h, now), "Your subscription ends tomorrow.", "tomorrow"); eq(ends(now + 25 * h, now + 23 * h), "Your subscription ends tomorrow.", "tomorrow, two hours on")
        eq(ends(now + 23 * h, now), "Your subscription ends today.", "today"); eq(ends(now - h, now), "Your subscription ended on 27 December. Your provider can renew it.", "it ended")
    }
    eq(M3uParser.parse("#EXTM3U\r\n#EXTINF:-1,One\r\nhttp://a/1.ts\r\n\r\n\n#EXTINF:-1,Two\rhttp://a/2.ts").entries.map(\.name), ["One", "Two"], "any end of line")
    eq(Data([0, 9, 171, 255]).hex, "0009abff", "hex")
    for u in ["http://h:80/live/u/p/1.ts", "http://h/Movie/u/p/5.MKV?x=/live/", "http://h/series/u/p/7.mp4", "http://h/film.mp4", "http://h/movie", "http://h/a/live", "http://h/ch.m3u8", "rtmp://x", "", "/", "movie/", "/movie/", "http://h/xmovie/1", "http://h//live//1", "http://h/a.avi/list?b.mkv", "http://é/séries/live/日.ts"] {
        let l = u.lowercased().components(separatedBy: "?")[0]
        let e = l.components(separatedBy: "/").last!, x = e.contains(".") ? e.components(separatedBy: ".").last! : ""
        let was: ContentKind = l.contains("/movie/") ? .movie : l.contains("/series/") ? .episode : l.contains("/live/") ? .live : ["mp4", "mkv", "avi", "mov", "webm", "m4v", "wmv", "flv"].contains(x) ? .movie : .live
        eq(M3uParser.kindOf(u), was, "what kind of thing \(u) is")
    }
    eq(["a?b?c".before("?"), "a?b?c".after("?"), "a/b/é".afterLast("/"), "é/b/c".beforeLast("/"), "abc".before("?", missing: "-"), "".after("/"), "a::b".after("::"), "/".before("/")], ["a", "b?c", "é", "é/b", "-", "", "b", ""], "what's before and after a sign")
}

// MARK: base64 / encoding

eq(Base64Text.decodeIfEncoded("SGVsbG8gV29ybGQ="), "Hello World", "base64 decode")
eq(Base64Text.decodeIfEncoded("Plain title"), "Plain title", "base64 plain passthrough")
eq(Base64Url.encode(Data([0xfb, 0xff])), "-_8", "base64url encode")
eq(Base64Url.decode("-_8").map { [UInt8]($0) } ?? [], [0xfb, 0xff], "base64url decode")
eq(formEncode("a b+c@d/é"), "a+b%2Bc%40d%2F%C3%A9", "form encode")

// MARK: pairing (vector made by the phone page's own code, docs/add/pair.js)

let vector = (priv: "WVLNEj5MmMVESruqfnknIe6y05ew1kIeYPIrwifCbaQ",
              pub: "BN77Mifmq5l-V1g4_CzTibkQUIjlUfWMvtUgx5tGjUXJ98hs96LNrrvfrBSYTqUFLool4AKNemiylyeP5lb-lUY",
              message: #"{"v":1,"epk":"BHv3uxAR0yK-QGbeHePFL7WObFdQFT7K3zOddqNZR-0ZnhAE7Puoh_KZNueBAlfUqCTuOXjJfCf-QyQnPwiLBwc","iv":"cgqFCPJLNnV_QiM4","ct":"0E-fhL9ji4OcyX5bZynQq6pQzcSacG5_-jwasbjMsnFCjZ4BZPc79bvYx4Ml-Sj5n2NnG79rBr2_9ECbWf4xdfWVGNnLDeUcg_BBNIUUBvsoIzyLGJJ0yjkJtgmJZ_uyr_G3v7DSOnl6_WL6hb74wnpd9KfplBWR3YKyV102HIwSPkJTEQVsMTmHGEg"}"#)
let phoneId = PairingIdentity(topic: "rgy00112233445566778899aabbccddeeff", deviceCode: "RIG-TEST-CODE",
                              privateKeyRaw: Base64Url.decode(vector.priv)!, publicKeyRaw: Base64Url.decode(vector.pub)!)
do {
    let plain = try Pairing.decrypt(phoneId, message: vector.message)
    let p = try Pairing.parsePlaylist(plain)
    eq(p.password, "p@ss w0rd£", "pairing decrypts phone page message")
    eq(p.server, "http://example.com:8080", "pairing server")
} catch { check(false, "pairing decrypt: \(error)") }

let fresh = Pairing.generate()
eq(fresh.publicKeyRaw.count, 65, "pairing public key size")
check(fresh.deviceCode.range(of: "^RIG-[2-9A-HJ-NP-Z]{4}-[2-9A-HJ-NP-Z]{4}$", options: .regularExpression) != nil, "device code format")
let sealed = try! Pairing.encrypt(for: fresh.publicKeyRaw, plaintext: #"{"type":"m3u","name":"x","url":"https://a/b.m3u"}"#)
eq(try! Pairing.parsePlaylist(try! Pairing.decrypt(fresh, message: sealed)).url, "https://a/b.m3u", "pairing round trip")
let restored = Pairing.identityFromJson(Pairing.identityToJson(fresh, since: "abc"))
check(restored?.0 == fresh && restored?.1 == "abc", "pairing identity saved and restored")
check(Pairing.link(pageUrl: "https://x/add/", fresh).hasPrefix("https://x/add/#t=rgy"), "pairing link")
// Same device code as the Android app for the same topic.
eq(Pairing.deviceCode(for: "rgy00112233445566778899aabbccddeeff"), "RIG-BP4K-RXJP", "device code matches Android")

// Names taken apart for showing
do {
    let c = Names.channel("4K: MAX SPORT 5 ᵁᴴᴰ ³⁸⁴⁰ᴾ")
    eq(c.title, "MAX SPORT 5", "channel title"); eq(c.tags, ["4K"], "raised letters are the picture's quality")
    eq(Names.channel("UK| CITY ONE FHD HEVC"), NameParts(title: "CITY ONE", place: "UK", tags: ["FHD", "HEVC"]), "place, name and quality")
    eq(Names.channel("4K: MAX ULTIMATE ᵁᴴᴰ ³⁸⁴⁰ᴾ+ (LIVE-EVENT)"), NameParts(title: "MAX ULTIMATE", tags: ["4K"], note: "Live Event"), "a remark in brackets isn't part of the name")
    eq(Names.channel("US| CITY (EAST) HD").title, "CITY (EAST)", "other brackets stay")
    eq(Names.channel("UK| CITY ONE HD/RAW").tags, ["HD", "RAW"], "two kinds of picture in one word")
    eq(Names.category("UK| SPORT (LIVE EVENTS)").title, "Sport (Live Events)", "a category keeps its remark")
    let h = Names.channel("##### 4K ᵁᴴᴰ ³⁸⁴⁰ᴾ #####")
    check(h.isHeading && h.title == "4K Ultra HD", "a title between channels")
    eq(Names.channel("City: News").title, "City: News", "an ordinary name is left alone")
    eq(Names.channel("HD").title, "HD", "never empty")
    eq(Names.category("NL| SPORT & NEWS ᴴᴰ").title, "Sport & News", "categories don't shout")
    eq(Names.flag("UK"), "🇬🇧", "flag"); eq(Names.flag("LATAM"), nil, "no flag for a region")
    eq(Names.film("EN - Orbit Run (2026)"), NameParts(title: "Orbit Run", place: "EN", year: "2026"), "film")
    eq(Names.film("2012 (2009)").title, "2012", "a film named after a year")
}

// What a package is sold as is never left out, wherever the provider puts it. The same examples as the Android app's tests.
do {
    func c(_ n: String) -> [String] { let p = Names.category(n); return [p.place, p.title, p.land] }
    for n in ["VIP| UK: SPORT", "VIP | UK | SPORT", "VIP| UK SPORT ᴴᴰ/ᴿᴬᵂ", "VIP UK SPORT", "VIP - UK SPORT", "⭐ VIP UK SPORT ⭐"] { eq(c(n), ["VIP", "VIP UK Sport", "UK"], "a VIP package from the UK: \(n)") }
    for n in ["VIP| SPORT", "[VIP] SPORT", "ⱽᴵᴾ| SPORT", "VIP SPORT"] { eq(c(n), ["VIP", "VIP Sport", ""], "a VIP package: \(n)") }
    eq(c("VIP"), ["VIP", "VIP", ""], "just VIP"); eq(c("##### VIP #####"), ["VIP", "VIP", ""], "VIP between signs")
    eq(c("VIP UK"), ["VIP", "VIP UK", "UK"], "VIP and a country")
    eq(c("VIP| ᵁᴴᴰ ³⁸⁴⁰ᴾ"), ["VIP", "VIP 4K Ultra HD", ""], "VIP in 4K"); eq(c("VIP| PPV EVENTS"), ["VIP", "VIP PPV Events", ""], "VIP events")
    for n in ["UK| SPORT ⱽᴵᴾ", "UK| SPORT ⱽᴵᴾ ᴴᴰ/ᴿᴬᵂ", "UK| SPORT ᴿᴬᵂ/ⱽᴵᴾ"] { eq(c(n), ["UK", "Sport VIP", ""], "after a country it stays with the country: \(n)") }
    for n in ["UK| VIP SPORT", "UK| VIP| SPORT", "UK-VIP| SPORT"] { eq(c(n), ["UK", "VIP Sport", ""], "one of the UK's: \(n)") }
    eq(c("UK| ⱽᴵᴾ ᴴᴰ/ᴿᴬᵂ"), ["UK", "VIP HD RAW", ""], "only signs"); eq(c("PPV| UK: BOXING"), ["UK", "PPV Boxing", ""], "events from a country")
    eq(c("PPV| EVENTS"), ["PPV", "Events", ""], "events"); eq(c("24/7| SHOWS"), ["24/7", "Shows", ""], "day and night")
    eq(c("Vipers"), ["", "Vipers", ""], "a word like any other"); eq(c("🇬🇧 SPORT"), ["UK", "Sport", ""], "a flag in front"); eq(c("★ SPORT ★"), ["", "Sport", ""], "little pictures go")
    eq(Names.channel("VIP| UK: CITY ONE"), NameParts(title: "CITY ONE", place: "UK", tags: ["VIP"]), "a VIP channel")
    eq(Names.channel("UK| CITY ONE ᵁᴴᴰ ⱽᴵᴾ").mark, "VIP 4K", "its sign"); eq(Names.channel("UK| CITY ONE ᵁᴴᴰ").mark, "4K", "a sign"); eq(Names.channel("UK| CITY ONE").mark, nil, "no sign")
    eq(Names.channel("UK| ⱽᴵᴾ").title, "VIP", "a channel called VIP")

    // Providers dress letters up in every way there is.
    for v in ["VIP", "Vip", "V.I.P", "V.I.P.", "V I P", "V-I-P", "ⱽᴵᴾ", "ᵛᶦᵖ", "ᵛⁱᵖ", "ᴠɪᴘ", "🆅🅸🅿", "🆅 🅸 🅿", "🅅🄸🄿", "🅥🅘🅟", "ⓋⒾⓅ", "ⓥⓘⓟ", "ＶＩＰ", "𝐕𝐈𝐏", "𝗩𝗜𝗣",
              "𝗏𝗂𝗉", "𝙑𝙄𝙋", "𝚅𝙸𝙿", "𝕍𝕀ℙ", "𝒱ℐ𝒫", "𝖁𝕴𝕻", "🇻🇮🇵", "🇻 🇮 🇵", "🆅🅸🅿\u{FE0F}"] {
        eq(c("\(v) | UK SPORT"), ["VIP", "VIP UK Sport", "UK"], "\(v) with a sign after it")
        eq(c("\(v) UK SPORT"), ["VIP", "VIP UK Sport", "UK"], "\(v) without one")
        eq(c("★ \(v) ★"), ["VIP", "VIP", ""], "\(v) between stars")
        let after = c("UK | SPORT \(v)")
        check(after[0] == "UK" && after[1].uppercased().hasSuffix("SPORT VIP"), "\(v) at the end: \(after)")
        check(Names.isVip("UK | SPORT \(v)") && Names.isVip(v), "\(v) is VIP")
    }
    eq(c("VIP+ UK"), ["VIP", "VIP+ UK", "UK"], "VIP+"); eq(c("VVIP UK SPORT"), ["VIP", "VVIP UK Sport", "UK"], "VVIP")
    eq(c("SUPER VIP"), ["VIP", "Super VIP", ""], "no country has it"); eq(c("SPORT ⱽᴵᴾ"), ["VIP", "Sport VIP", ""], "no country has it either")
    eq(c("GOLD VIP CINEMA"), ["VIP", "Gold VIP Cinema", ""], "VIP in the middle")
    check(!Names.isVip("Vipers") && !Names.isVip("UK| SPORT") && !Names.isVip("TV I PLAYER"), "not everything is VIP")
    // The rest of a name comes out of its dress too, and flags stay flags.
    eq(c("🇬🇧 𝗦𝗣𝗢𝗥𝗧"), ["UK", "Sport", ""], "a flag and bold letters")
    eq(Names.channel("UK| 𝗖𝗜𝗧𝗬 𝟭 🆄🅷🅳"), NameParts(title: "CITY 1", place: "UK", tags: ["4K"]), "a channel in bold letters")
    eq(Names.channel("𝗦𝗸𝘆 𝗼𝗻𝗲").title, "Sky one", "small letters stay small")
    for s in ["🇬🇧", "№ 1 ™", "20℃", "Kış", "ΕΛΛΑΔΑ", "日本", "🎬 ⭐", "العربية", ""] { eq(Names.letters(s), s, "left alone") }
    for s in ["𝒜ℬ𝒞𝒟ℰℱ𝒢ℋℐ𝒥𝒦ℒℳ𝒩𝒪𝒫𝒬ℛ𝒮𝒯𝒰𝒱𝒲𝒳𝒴𝒵", "𝔸𝔹ℂ𝔻𝔼𝔽𝔾ℍ𝕀𝕁𝕂𝕃𝕄ℕ𝕆ℙℚℝ𝕊𝕋𝕌𝕍𝕎𝕏𝕐ℤ", "𝔄𝔅ℭ𝔇𝔈𝔉𝔊ℌℑ𝔍𝔎𝔏𝔐𝔑𝔒𝔓𝔔ℜ𝔖𝔗𝔘𝔙𝔚𝔛𝔜ℨ"] { eq(Names.letters(s), "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "a whole alphabet") }
    eq(Names.letters("𝒶𝒷𝒸𝒹ℯ𝒻ℊ𝒽𝒾𝒿𝓀𝓁𝓂𝓃ℴ𝓅𝓆𝓇𝓈𝓉𝓊𝓋𝓌𝓍𝓎𝓏𝟎𝟏𝟐𝟑𝟒𝟓𝟔𝟕𝟖𝟗"), "abcdefghijklmnopqrstuvwxyz0123456789", "small letters and digits")
    eq(Names.simple("UK ⱽᴵᴾ 𝗦𝗽𝗼𝗿𝘁"), "UK VIP Sport", "ordinary letters for searching")
}

// Categories by country, the VIP packages in front.
do {
    let names = ["UK", "US", "NL"].flatMap { p in ["SPORT", "NEWS", "KIDS", "MOVIES"].map { "\(p)| \($0)" } } + ["VIP| UK: NEWS", "UK| SPORT ⱽᴵᴾ", "VIP| MOVIES", "UK| SPORT ᵁᴴᴰ"]
    let t = CategoryTree(names)
    func titles(_ t: CategoryTree, _ i: Int) -> [String] { t.branches[i].groups.map { t.title($0, in: t.branches[i]) } }
    eq(t.branches.map(\.place), ["VIP", "UK", "US", "NL"], "VIP comes first"); check(!t.flat, "a tree")
    eq(titles(t, 0), ["UK News", "UK Sport", "Movies"], "below VIP it needn't be said again, and a country's own says whose it is")
    eq(titles(t, 1), ["Sport", "News", "Kids", "Movies", "Sport VIP", "Sport 4K"], "found with its country too, and two of the same name are told apart")
    eq(Set(t.branches.flatMap(\.groups)), Set(names), "nothing is lost")
    eq(titles(CategoryTree(names + ["VIP| UK: SPORT"]), 0), ["UK News", "UK Sport VIP", "Movies", "UK Sport"], "the country's own says VIP when there's another one")
    eq(titles(CategoryTree(names + ["VIP| UK SPORT", "VIP| UK: SPORT"]), 0), ["UK News", "UK| Sport ⱽᴵᴾ", "Movies", "VIP| UK Sport", "VIP| UK: Sport"], "the provider's own names, when nothing else tells them apart")
    let mine = CategoryTree(["UK", "US", "NL"].flatMap { p in ["SPORT ᴴᴰ", "NEWS", "KIDS", "SPORT ⱽᴵᴾ", "CINEMA ⱽᴵᴾ ᴴᴰ/ᴿᴬᵂ"].map { "\(p)| \($0)" } } + ["UK| ⱽᴵᴾ"])
    eq(mine.branches.map(\.place), ["VIP", "UK", "US", "NL"], "every VIP package of a provider that puts the country first")
    eq(titles(mine, 0), ["UK Sport", "UK Cinema", "US Sport", "US Cinema", "NL Sport", "NL Cinema", Names.country("UK")], "all of them in one place")
    eq(titles(mine, 1), ["Sport", "News", "Kids", "Sport VIP", "Cinema VIP", "VIP"], "and with their country")
    let all = CategoryTree(names.filter { !Names.isVip($0) }.map { "VIP| \($0)" } + ["Local"])
    eq(all.branches.map(\.place), ["UK", "US", "NL", ""], "where everything is VIP, countries say more")
    let few = CategoryTree(["VIP| SPORT", "SPORT", "NEWS", "NEWS ᴴᴰ"])
    check(few.flat && ["VIP| SPORT", "SPORT", "NEWS", "NEWS ᴴᴰ"].map { few.title($0) } == ["VIP Sport", "Sport", "News", "News HD"], "a short list")
    check(CategoryTree((1...12).map { "UK| SPORT \($0)" } + ["UK| SPORT ⱽᴵᴾ"]).flat, "one country with a few VIP packages stays one list")
    let raw = CategoryTree(names) { NameParts(title: $0) }
    check(raw.flat && names.allSatisfy { raw.title($0) == $0 }, "names as the provider writes them")

    // All of them in one list, as the "Simple list" has them.
    eq(["UK| SPORT", "UK| SPORT ⱽᴵᴾ", "UK| SPORT ᵁᴴᴰ", "VIP| UK: NEWS", "VIP| MOVIES", "NL| KIDS"].map(t.plain), ["Sport", "Sport VIP", "Sport 4K", "UK News", "Movies", "Kids"], "in one list each is called as below its own country")
    check(names.allSatisfy { raw.plain($0) == $0 } && few.plain("NEWS ᴴᴰ") == "News HD", "and the same where there are no countries")
    let mixed = ["US| SPORT 10", "UK| NEWS", "US| SPORT 2", "XX LOCAL", "VIP| MOVIES", "UK| ÉTÉ", "DE| NEWS", "UK| BOX", "US| KIDS", "DE| KINO"], many = CategoryTree(mixed)
    func order(_ o: GroupOrder) -> [String] { many.inOrder(mixed, o) }
    check(!many.flat, "with countries"); eq(order(.sent), mixed, "the provider's order")
    eq(order(.name).filter { !$0.hasPrefix("XX") }, ["UK| BOX", "UK| ÉTÉ", "US| KIDS", "DE| KINO", "VIP| MOVIES", "DE| NEWS", "UK| NEWS", "US| SPORT 2", "US| SPORT 10"],
       "by the names they have there: accents don't matter, 2 comes before 10, and of the same name Germany comes before the United Kingdom")
    eq(order(.country).filter { !$0.hasPrefix("XX") }, ["VIP| MOVIES", "DE| NEWS", "DE| KINO", "UK| NEWS", "UK| ÉTÉ", "UK| BOX", "US| SPORT 10", "US| SPORT 2", "US| KIDS"], "by country, and there in the provider's order")
    eq(Set(t.inOrder(names, .name)), Set(names), "none is lost by name"); eq(t.inOrder(names, .country).count, names.count, "nor by country")
    eq(few.inOrder(["SPORT", "NEWS ᴴᴰ", "NEWS"], .name), ["NEWS", "NEWS ᴴᴰ", "SPORT"], "a list without countries")
    func found(_ s: String) -> [String] { CategoryTree.found(s, in: names, said: names.map { CategoryTree.words($0, Names.category($0)) }) }
    eq(found("uk spo"), ["UK| SPORT", "UK| SPORT ⱽᴵᴾ", "UK| SPORT ᵁᴴᴰ"], "every word has to be there")
    check(found(Names.country("NL")).filter { $0.hasPrefix("NL|") }.count == 4 && found("vip").count == 3, "found by the country's name, and by raised letters")
    check(found("  ").isEmpty && found("zzz").isEmpty, "nothing is found where nothing is")
    eq(["SPORT 10", "Sport 2", "sport", "Été"].sorted { Names.inLine($0) < Names.inLine($1) }, ["Été", "sport", "Sport 2", "SPORT 10"], "in the order people look for names")
}

// A VIP package is often made of channels that have a category of their own too. Panels tell that in several ways.
do {
    let cats = XtreamParser.parseCategories(try! J.parse(#"[{"category_id":"9","category_name":"VIP| UK"},{"category_id":"5","category_name":"Sport"},{"category_id":6,"category_name":"News"},{"category_id":"7","category_name":"VIP| EMPTY"}]"#))
    check(XtreamParser.isEverything(1, of: 1) && !XtreamParser.isEverything(1, of: 2) && XtreamParser.isEverything(80, of: 100) && !XtreamParser.isEverything(30, of: 100) && !XtreamParser.isEverything(5, of: 0), "everything, when a category was asked for")
    let names = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0.name) })
    eq(XtreamParser.parseCategories(try! J.parse(#"{"1":{"category_id":"5","category_name":"Sport"},"0":{"category_id":"9","category_name":""}}"#)).map(\.name), ["Other", "Sport"], "numbered categories")
    func live(_ s: String) -> Channel { XtreamParser.parseLive(try! J.parse(s), playlistId: "p", cats: names, ext: "ts")! }
    eq(live(#"{"stream_id":1,"category_id":"5","category_ids":[5,9]}"#).groups, ["Sport", "VIP| UK"], "a list of categories")
    eq(live(#"{"stream_id":1,"category_id":"[5,9]"}"#).groups, ["Sport", "VIP| UK"], "a list where the number should be")
    eq(live(#"{"stream_id":1,"category_id":5,"category_ids":"[\"5\",\"9\"]"}"#).groups, ["Sport", "VIP| UK"], "a list written as text")
    eq(live(#"{"stream_id":1,"category_id":null,"category_ids":["6","9"]}"#).groups, ["News", "VIP| UK"], "only the list")
    eq(live(#"{"stream_id":1,"category_id":"77","category_ids":[77,9]}"#).groups, ["VIP| UK"], "an unknown number is passed over")
    eq(live(#"{"stream_id":1,"category_id":"12"}"#).groups, ["Live TV"], "an unknown number alone")
    let lines = [#"{"stream_id":1,"name":"A","category_id":"5"}"#, #"{"stream_id":2,"name":"B","category_id":"6"}"#, #"{"stream_id":1,"name":"A","category_id":"9"}"#, #"{"stream_id":1,"name":"A","category_id":"9"}"#].map(live)
    let one = once(lines)
    eq(one.map(\.groups), [["Sport", "VIP| UK"], ["News"]], "a line for every category is one channel")
    eq(filled(cats, one), ["VIP| UK", "Sport", "News"], "categories in the provider's order, without the empty ones")
    check(one[0].isIn("VIP| UK") && one[0].isIn("Sport") && !one[0].isIn("News"), "in both")
    eq(one[0].without(["Sport"], [])?.groups, ["VIP| UK"], "one of its categories is hidden")
    check(one[0].without(["Sport", "VIP| UK"], []) == nil && one[0].without([], ["Sport"]) == nil && one[1].without(["Sport"], ["VIP| UK"]) == one[1], "all of them hidden, or one locked")
}

// Days that the provider keeps but has no names for
do {
    let day = Catchup.dayMs, now = 20_000 * day + 10 * 3_600_000 + 5
    eq(Catchup.hours(channelId: "c", from: 20_000 * day, days: 7, now: now).count, 10, "today by the hour, up to now")
    eq(Catchup.hours(channelId: "c", from: 19_998 * day, days: 7, now: now).count, 24, "a whole day by the hour")
    eq(Catchup.hours(channelId: "c", from: 19_993 * day, days: 7, now: now).count, 13, "the oldest day, as far as it's kept")
    let long = XtreamParser.parseLive(try! J.parse(#"{"stream_id":12,"tv_archive":1,"tv_archive_duration":"45"}"#), playlistId: "p", cats: [:], ext: "ts")
    eq(long?.catchupDays ?? 0, 45, "as many days as the provider keeps")
}

// A provider's list read item by item says the same as when all of it is read first.
do {
    let keys = XtreamParser.listed
    func told(_ j: J) -> [String] {
        keys.map { k in let v = j[k]; return "\(k)=\(v.str)/\(v.int(-7))/\(v.double(-7))/\(v.isArray)\(v.array.map(\.str))\(v.isObject)\(v.fields.map { $0.0 + $0.1.str }.sorted())" }
    }
    func same(_ s: String, _ what: String) {
        guard let a = try? J.parse(Data(s.utf8)).array, let b = J.list(Data(s.utf8), only: keys) else { return check(false, "\(what) can't be read") }
        eq(b.count, a.count, what)
        for (n, (x, y)) in zip(b, a).enumerated() {
            let (x, y) = (told(x), told(y))
            if let i = x.indices.first(where: { x[$0] != y[$0] }) { return eq(x[i], y[i], "\(what), item \(n)") }
        }
    }
    same("[]", "nothing"); same(" [ ] \n", "nothing and spaces"); same("[{}]", "an empty item")
    same(#"[{"num":1,"name":"A","stream_id":12,"category_id":"5","category_ids":[5,"9",null],"x":{"name":"no","y":[1,{"z":"}]\\\""}]},"added":null},{"stream_id":"13","name":"B"}]"#, "fields inside others aren't its own")
    same(#"[{"name":"\u00c7a va \ud83c\udf1f \"q\" \\ \/ \b\f\n\r\t é 日本 🌟","stream_icon":"http:\/\/a.b\/c.png","plot":""}]"#, "letters written with a backslash")
    same(#"[{"rating":7.4,"num":-3,"added":1.7e9,"tv_archive":true,"year":false,"tv_archive_duration":3.0,"plot":0,"stream_id":1000000000001}]"#, "numbers")
    same("[ { \"name\" : \"A\" ,\r\n\t\"num\" : 5 } , { \"category_ids\" : { \"0\" : 5 , \"1\" : [ 6 ] } } ]", "spaces, and an object where a list should be")
    same(#"[{"name":"one","name2":"x","nam":"y","NAME":"z"}]"#, "only the very same names")
    eq(J.list(Data(#"{"0":{"name":"A"}, "2" : {"name":"B","num":7},"10":null}"#.utf8), only: keys)?.map { $0["name"].str + $0["num"].str }, ["A", "B7"], "a list with numbers in front")
    eq(J.list(Data("{}".utf8), only: keys)?.count, 0, "nothing in it")
    eq(try! J.parse(#"{"10":"c","2":"b","0":"a"}"#).items.map(\.str), ["a", "b", "c"], "numbered items"); eq(try! J.parse(#"{"user_info":{"auth":0}}"#).items.count, 0, "no list")
    for bad in ["", #"{"user_info":{"auth":0}}"#, #"{"error":"x"}"#, #"{"0":{"name":"A"}"#, #"{"0":{"name":"A"},}"#, "[", "[{", #"[{"name":"A"}"#, #"[{"name":"A"},"#, #"[{"name":"A"#, #"[{"name" "A"}]"#, #"[{"name":}]"#, "null", "<html>", #"[{"name":[1,2}]"#] { check(J.list(Data(bad.utf8), only: keys) == nil, "not a whole list: \(bad)") }
    eq(J.list(Data([0xEF, 0xBB, 0xBF] + Array(#"[{"name":"A"}]<br />Notice"#.utf8)), only: keys)?.map { $0["name"].str }, ["A"], "a mark in front and a notice behind don't matter")
    eq(J.list(Data(Array(#"[{"name":"Caf"#.utf8) + [0xE9] + Array(#"","num":4},{"name":"B"}]"#.utf8)), only: keys)?.map { $0["num"].str }, ["4", ""], "letters that aren't UTF-8")
    // Anything at all
    var seed: UInt64 = 42
    func dice(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((seed >> 33) % UInt64(n)) }
    let bits = ["a", "UK| ", "ⱽᴵᴾ", "\"", "\\", "/", "\n", "é", "🌟", "[", "]", "{", "}", ",", ":", " ", "\u{7f}", "0", "日"]
    func thing(_ d: Int) -> Any {
        switch dice(d > 2 ? 6 : 8) {
        case 0: return dice(100_000)
        case 1: return Double(dice(1000)) / 8
        case 2: return dice(2) == 0
        case 3: return NSNull()
        case 4, 5: return (0..<dice(9)).map { _ in bits[dice(bits.count)] }.joined()
        case 6: return (0..<dice(4)).map { _ in thing(d + 1) }
        default: return Dictionary(uniqueKeysWithValues: (0..<dice(4)).map { ("k\($0)", thing(d + 1)) })
        }
    }
    let rows: [[String: Any]] = (0..<400).map { _ in Dictionary(uniqueKeysWithValues: Set((0..<8).map { _ in dice(4) == 0 ? "other\(dice(9))" : keys[dice(keys.count)] }).map { ($0, thing(0)) }) }
    let text = String(decoding: try! JSONSerialization.data(withJSONObject: rows), as: UTF8.self)
    same(text, "anything at all")
    // The way PHP writes it
    same(text.utf16.map { $0 < 128 ? String(UnicodeScalar(UInt8($0))) : String(format: "\\u%04x", $0) }.joined(), "anything at all, as PHP writes it")
}

// How long a very large list takes, and how long it took when every field made its object again.
do {
    let one = #"{"num":12345,"name":"UK| CITY ONE ᵁᴴᴰ","stream_type":"live","stream_id":12345,"stream_icon":"http://logos.example/uk/city-one.png","epg_channel_id":"cityone.uk","added":"1700000000","custom_sid":"","tv_archive":1,"direct_source":"","tv_archive_duration":7,"category_id":"12","category_ids":[12],"thumbnail":"","is_adult":"0"}"#
    let film = #"{"num":1,"name":"Orbit Run (2024)","stream_type":"movie","stream_id":1,"stream_icon":"http://logos.example/film.jpg","rating":"7.4","rating_5based":3.7,"added":"1700000000","category_id":"12","container_extension":"mkv","custom_sid":"","direct_source":""}"#
    let n = 30_000
    func list(_ x: String) -> Data { Data(("[" + Array(repeating: x, count: n).joined(separator: ",") + "]").utf8) }
    func took(_ f: () -> Int) -> Int { let t = Date(); check(f() == n, "a very large list"); return Int(Date().timeIntervalSince(t) * 1000) }
    let a = list(one), b = list(film), cats = ["12": "UK| SPORT"]
    var channels = J(nil), films = J(nil)
    let now = took { J.list(a, only: XtreamParser.listed)!.compactMap { XtreamParser.parseLive($0, playlistId: "p", cats: cats, ext: "ts") }.count }
        + took { J.list(b, only: XtreamParser.listed)!.compactMap { XtreamParser.parseMovie($0, playlistId: "p", cats: cats) }.count }
    let alone = took { J.list(a, only: XtreamParser.listed)!.count } + took { J.list(b, only: XtreamParser.listed)!.count }
    let read = took { channels = try! J.parse(a); return n } + took { films = try! J.parse(b); return n }
    let before = took { (channels.raw as! [Any]).compactMap { XtreamParser.parseLive(J($0), playlistId: "p", cats: cats, ext: "ts") }.count }
        + took { (films.raw as! [Any]).compactMap { XtreamParser.parseMovie(J($0), playlistId: "p", cats: cats) }.count }
    print("\(n) channels and \(n) films: \(now) ms (\(alone) of them to read); the old way \(read + before) ms (\(read) to read)")
    let programmes = (0..<(n * 4)).map { i in "<programme start=\"\(fmtX(1_700_000_000_000 + (i % 120) * 1_800_000).before(" ")) +0000\" stop=\"\(20231114223320 + i % 60) +0000\" channel=\"ch\(i / 120).uk\"><title lang=\"en\">Match of the Day \(i % 700)</title><desc lang=\"en\">Highlights &amp; analysis of the weekend's games, number \(i % 5000), with everybody who was there.</desc><category>Sport</category></programme>\n" }.joined()
    let guideText = Array(("<tv>" + programmes + "</tv>").utf8)
    var kept = 0
    let byByte = took { kept = try! readGuide(bytes(guideText), now: 1_700_000_000_000).0!.programmeCount; return n }
    let reference = Reference(), apple = XMLParser(data: Data(guideText)); apple.delegate = reference
    let byApple = took { _ = apple.parse(); return n }
    check(kept > n, "a large guide")
    print("a guide of \(guideText.count >> 20) MB with \(kept) programmes: \(byByte) ms (\(byApple) ms with XMLParser)")
    let names = (0..<n).map { Channel(ref: MediaRef(playlistId: "p", kind: .live, id: "\($0)"), name: $0 % 3 == 0 ? "UK| CITY ONE \($0) ᵁᴴᴰ" : "UK| CITY ONE \($0) FHD", group: "x") }
    print("\(n) channels matched with it: \(took { _ = EpgMatcher.wantedPredicate(names); return EpgMatcher.match(names, EpgData(guideFile)!).isEmpty ? n : n }) ms")
    let text = "#EXTM3U\n" + (0..<n).map { "#EXTINF:-1 tvg-id=\"cityone.uk\" tvg-name=\"UK| CITY ONE\" tvg-logo=\"http://logos.example/uk/city-one.png\" group-title=\"UK| SPORT\",UK| CITY ONE ᵁᴴᴰ\nhttp://tv.example:8080/live/user/password/\($0).ts\n" }.joined()
    let m3u = took { M3uParser.toLibrary(playlistId: "p", result: M3uParser.parse(text)).live.channels.count }
    print("\(n) channels from a playlist file: \(m3u) ms")
}

// What a provider's message says.
do {
    let maria = ProviderText(server: "http://tv.example:8080", username: "maria", password: "Pa55-word")
    for (what, text) in [
        ("lines", "Your line is ready!\nHost: http://tv.example:8080\nUsername: maria\nPassword: Pa55-word\nEnjoy"),
        ("one line", "HOST http://x.example | URL: http://tv.example:8080 | USER: maria | PASS: Pa55-word"),
        ("stars", "*Server URL* : http://tv.example:8080/\n*User* : *maria*\n*Pass* : *Pa55-word*"),
        ("equals", "dns=http://tv.example:8080 user=maria pass=Pa55-word"),
        ("a link", "Here you go: http://tv.example:8080/get.php?username=maria&password=Pa55-word&type=m3u_plus&output=ts Thanks"),
        ("the guide's link", "EPG http://tv.example:8080/xmltv.php?username=maria&password=Pa55-word"),
        ("both", "M3U: http://tv.example:8080/get.php?username=maria&password=Pa55-word&type=m3u_plus\nEPG: http://tv.example:8080/xmltv.php?username=maria&password=Pa55-word"),
        ("no label for the address", "http://tv.example:8080\nLogin: maria\nPassword: Pa55-word"),
        ("a page of the portal", "Portal: http://tv.example:8080/c/\nUser Name: maria\nPass Word: Pa55-word"),
    ] { eq(ProviderText.read(text), maria, "a message: \(what)") }
    eq(ProviderText.read("Server: tv.example.com:2095\nUser: 12345\nPass: 67890"), ProviderText(server: "tv.example.com:2095", username: "12345", password: "67890"), "an address without http")
    eq(ProviderText.read("https://lists.example/my/list.m3u8"), ProviderText(link: "https://lists.example/my/list.m3u8"), "a playlist's link")
    eq(ProviderText.read("https://lists.example/p/AbC123"), ProviderText(link: "https://lists.example/p/AbC123"), "a link and nothing else")
    for t in ["", "Hello, how are you?", "Username: maria", "User: maria\nPass: x", "See https://example.com for more", "https://example.com"] { eq(ProviderText.read(t), nil, "nothing in it: \(t)") }
}

// Only some countries of a huge playlist.
do {
    for (c, want) in [("UK| SPORT", "GB"), ("UK: ENTERTAINMENT ᴴᴰ", "GB"), ("🇬🇧 MOVIES", "GB"), ("ENG| NEWS", "GB"), ("AR| MBC", "~AR"), ("ARG| CANALES", "AR"), ("🇦🇷 DEPORTES", "AR"), ("EX-YU| SPORT", "~EX-YU"), ("VIP| UK: SPORT", "GB"), ("VIP UK SPORT", "GB"),
                      ("UK| SPORT ⱽᴵᴾ", "GB"), ("VIP| BOXING", ""), ("24/7| KIDS", ""), ("PPV| EVENTS", ""), ("KIDS", ""), ("EN - ACTION", "~EN"), ("MULTI| 4K", ""), ("INT| NEWS", ""), ("Malta", ""), ("MT| TV", "MT"), ("NORDIC| SPORT", "~NORDIC"), ("", "")] { eq(Lands.of(c), want, "where \(c) is from") }
    eq(["GB", "AR", "~AR", "~EX-YU", ""].map(Lands.place), ["GB", "ARG", "AR", "EX-YU", ""], "what stands in front of a category from there")
    check(Names.flag(Lands.place("AR")) == "🇦🇷" && Names.flag(Lands.place("~AR")) == nil, "Argentina has a flag and Arabic hasn't")
    eq([Lands.name("GB"), Lands.name("AR"), Lands.name("~AR"), Lands.name(""), Lands.name("~EX-YU")], ["United Kingdom", "Argentina", "Arabic", "Everything else", "Ex-Yugoslavia"], "what they're called")
    let uk = Lands.Choice(["GB", ""]), malta = Lands.Choice(["MT", "GB", "IT"]), swiss = Lands.Choice(["CH"]), arab = Lands.Choice(["~AR"]), serb = Lands.Choice(["RS"])
    func shows(_ c: Lands.Choice, _ g: String, _ k: CategoryKind) -> Bool { c.has(Lands.of(g), k) }
    check(shows(uk, "UK| SPORT", .live) && shows(uk, "VIP| UK: SPORT", .live) && shows(uk, "EN| NEWS", .live) && shows(uk, "24/7| KIDS", .live) && !shows(uk, "US| SPORT", .live) && !shows(uk, "DE| SPORT", .live) && !shows(uk, "AR| MBC", .live), "the UK's channels")
    check(shows(uk, "EN - ACTION", .movie) && shows(uk, "US - ACTION", .movie) && shows(uk, "NETFLIX", .series) && !shows(uk, "DE - ACTION", .movie) && !shows(uk, "FR| FILMS", .movie), "and films in English")
    check(!shows(malta, "PPV| EVENTS", .live) && shows(malta, "IT| SKY", .live) && shows(malta, "IT - FILM", .movie) && shows(malta, "EN - FILMS", .movie) && !shows(malta, "NETFLIX", .movie), "without what isn't from anywhere")
    check(shows(swiss, "DE - KINO", .movie) && shows(swiss, "FR - FILMS", .movie) && !shows(swiss, "DE| SPORT", .live) && !shows(swiss, "EN - ACTION", .movie), "Switzerland speaks more than one language")
    check(shows(arab, "EG| DRAMA", .live) && shows(arab, "AR| MBC", .live) && !shows(arab, "ARG| CANALES", .live) && shows(serb, "EX-YU| SPORT", .live) && shows(serb, "EX-YU| FILMOVI", .movie) && !shows(serb, "HR| SPORT", .live) && shows(serb, "HR| FILMOVI", .movie), "areas and their countries")
    let all = Lands.all(live: [("UK| SPORT", 10), ("UK| NEWS", 5), ("MT| TV", 3), ("24/7| KIDS", 7), ("DE| SPORT", 0)], films: [("EN - ACTION", 100), ("DE - KINO", 50), ("NETFLIX", 9)], series: [("KU| DRAMA", 4), ("EN - DRAMA", 30)])
    eq(all, [Lands.Land(code: "GB", channels: 15), Lands.Land(code: "MT", channels: 3), Lands.Land(code: "", channels: 7, films: 9), Lands.Land(code: "~EN", films: 100, series: 30, along: true), Lands.Land(code: "DE", films: 50), Lands.Land(code: "~KU", series: 4)], "what there is, and how much of it")
    eq(Lands.sum(all, uk), Lands.Land(code: "", channels: 22, films: 109, series: 30), "how much there is to see of the UK's"); eq(Lands.sum(all, Lands.Choice(["DE"])), Lands.Land(code: "", films: 50), "and of Germany's")
    eq(Lands.likely(all, region: "MT", languages: ["en-GB", "de"], watched: ["GB", "", "FR"]), ["MT", "GB"], "those that come first")
    eq(Lands.likely([Lands.Land(code: "~AR")], region: "EG", languages: [], watched: []), ["~AR"], "a country that's only there as part of an area")
    eq([[], [""], ["GB"], ["GB", ""], ["GB", "MT", ""], ["GB", "MT", "IT"], ["GB", "MT", "IT", "DE", "FR"]].map(Lands.words), ["None", "Everything else", "United Kingdom", "United Kingdom", "United Kingdom and Malta", "United Kingdom, Malta and Italy", "United Kingdom, Malta and 3 more"], "said in words")
    var s = Sieve(prefix: "p|live|", hidden: ["p|live|UK| NEWS", "q|live|UK| SPORT"], locked: ["p|live|MT| TV"], locks: true, adult: true, lands: uk, kind: .live)
    let (h, l) = s.parts(["UK| SPORT", "UK| NEWS", "MT| TV", "DE| SPORT", "XXX", "KIDS"])
    check(h == ["UK| NEWS", "MT| TV", "DE| SPORT"] && l == ["MT| TV", "XXX"] && !s.isOpen, "hidden, locked and from elsewhere")
    s = Sieve(prefix: "p|live|", hidden: ["q|live|UK| SPORT"]); check(s.isOpen && s.parts(["UK| SPORT"]) == ([], []), "what another playlist hides isn't hidden in this one")
}

// What a provider tells about a film.
do {
    func of(_ s: String) -> MediaExtras { MediaExtras.from(try! J.parse(s)) }
    let a = of(#"{"genre":"Sci-Fi, Thriller","cast":" Ava Morgan ","director":"Lena Hart","duration_secs":7440,"releasedate":"2025-03-14","mpaa_rating":"PG-13","backdrop_path":["","https://image.tmdb.org/t/p/original/a.jpg"]}"#)
    eq([a.genre, a.cast, a.director, a.runtime, a.released, a.ageRating, a.backdrop], ["Sci-Fi, Thriller", "Ava Morgan", "Lena Hart", "2h 4m", "2025-03-14", "PG-13", "https://image.tmdb.org/t/p/original/a.jpg"], "a film")
    eq(of(#"{"genre":"N/A","cast":"null","backdrop_path":[""],"duration":"00:00:00","duration_secs":0,"mpaa_rating":"NR","age":"0","country":"Unknown"}"#), MediaExtras(), "a film nothing is known of")
    eq(of("[]"), MediaExtras(), "no film")
    func big(_ json: String) -> Int64 { Weight.said(try! J.parse(json)) }
    eq(big(#"{"bitrate":4022,"duration_secs":7123}"#), 3_581_088_250, "how big a film is, from what comes each second and how long it takes")
    eq(big(#"{"bitrate":"4022000","duration":"01:58:43"}"#), 3_581_088_250, "said in bits, and in hours")
    eq(big(#"{"bitrate":0,"duration_secs":3600,"video":{"bit_rate":"3000000"},"audio":{"bit_rate":"192000"}}"#), 1_436_400_000, "said of picture and sound only")
    eq(big(#"{"duration_secs":3600,"video":{"tags":{"language":"eng","BPS-eng":"15000000"}},"audio":{"tags":{"BPS":"640000"}}}"#), 7_038_000_000, "noted in the file")
    eq(big(#"{"bitrate":192,"duration_secs":3600,"video":{"bit_rate":"3000000"},"audio":{"bit_rate":"192000"}}"#), 1_436_400_000, "the sound's in place of the whole")
    for none in [#"{"bitrate":4022}"#, #"{"duration_secs":7123}"#, #"{"bitrate":4022,"duration_secs":0,"duration":"00:00:00"}"#, #"{"bitrate":12,"duration_secs":7123}"#, #"{"bitrate":-5,"duration_secs":7123}"#, #"{"bitrate":"N/A","duration_secs":"7123"}"#, "[]", "{}", #"{"bitrate":9223372036854775807,"duration_secs":7123}"#, #"{"bitrate":4022,"duration_secs":9223372036854775807}"#] { eq(big(none), 0, "nothing is said of its size: \(none)") }
    for (n, w) in [(0, ""), (900_000, ""), (1_500_000, "2 MB"), (9_400_000, "9 MB"), (14_000_000, "10 MB"), (846_000_000, "850 MB"), (994_000_000, "990 MB"), (996_000_000, "1 GB"), (1_449_000_000, "1.4 GB"), (3_581_088_250, "3.6 GB"), (4_000_000_000, "4 GB"), (9_940_000_000, "9.9 GB"), (9_960_000_000, "10 GB"), (14_300_000_000, "14 GB"), (123_600_000_000, "124 GB")] as [(Int64, String)] { eq(Weight.words(n), w, "\(n) bytes") }
    eq(Weight.together([]), 0, "none"); eq(Weight.together([2, 4, 6]), 12, "a season"); eq(Weight.together([200, 0, 400, 0]), 1200, "half of it is known"); eq(Weight.together([200, 0, 0]), 0, "too little of it is known")
    for (said, shown) in [("02:04:11", "2h 4m"), ("01:00:00", "1h"), ("00:48:00", "48 min"), ("1:45", "1h 45m"), ("48:30", "48 min"), ("124", "2h 4m"), ("124 min", "2h 4m"), ("90 mins.", "1h 30m"), ("5400", "1h 30m"), ("abc", ""), ("1h 20m", "1h 20m")] {
        eq(of("{\"duration\":\"\(said)\"}").runtime, shown, "how long \(said) is")
    }
    eq(of(#"{"backdrop_path":["/abc.jpg"]}"#).backdrop, "https://image.tmdb.org/t/p/w1280/abc.jpg", "only a picture's name")
    eq(of(#"{"backdrop_path":"/images/a/b.jpg"}"#).backdrop, "", "a picture that can't be found")
    let o = "https://image.tmdb.org/t/p/original/abc.jpg"
    eq(PosterSize.fit(o, width: 336), "https://image.tmdb.org/t/p/w342/abc.jpg", "a small one of an original")
    eq(PosterSize.fit("https://image.tmdb.org/t/p/w600_and_h900_bestv2/abc.jpg", width: 336), "https://image.tmdb.org/t/p/w342/abc.jpg", "a small one of a large one")
    eq(PosterSize.fit("https://image.tmdb.org/t/p/w185/abc.jpg", width: 440), "https://image.tmdb.org/t/p/w500/abc.jpg", "a sharp one of a small one")
    eq(PosterSize.fit("https://image.tmdb.org/t/p/w342/abc.jpg", width: 336), nil, "the right one already")
    eq(PosterSize.fit(o, width: 2700), nil, "an original for a very large place")
    eq(PosterSize.fit("https://image.tmdb.org/t/p/w500/abc.jpg", width: 2700), "https://image.tmdb.org/t/p/w1280/abc.jpg", "the largest there is")
    for u in ["http://p/original/abc.jpg", "", "https://image.tmdb.org/t/p/", "https://image.tmdb.org/t/p/weird/abc.jpg"] { eq(PosterSize.fit(u, width: 300), nil, "no choice: \(u)") }
}

// What isn't for everyone in the room stays off the home
for g in ["XXX", "FOR ADULTS", "VOD | Adult", "18+", "UK | 18 +", "+18 Movies", "🆇🆇🆇 | HD", "Porn", "|EN| ᴬᴰᵁᴸᵀ"] { eq(Names.isForAdults(g), true, "for adults: \(g)") }
for g in ["Films 2018", "Kids", "118+ films", "Top 180", "VIP | SPORT", "Action", "DE | Action 2018", "Netflix", ""] { eq(Names.isForAdults(g), false, "for everyone: \(g)") }

// Whatever a provider sends, nothing stops the app: a sum that's too large or a place past the end would.
do {
    var seed: UInt64 = 5
    func dice(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((seed >> 33) % UInt64(n)) }
    let bits = ["UK", "US", "VIP", "V.I.P", "ⱽᴵᴾ", "🆅🅸🅿", "🇬🇧", "🇬", "|", "| ", ": ", " - ", "-", "–", "(", ")", "[", "]", "( )", "()", "[]", "(LIVE EVENT)", "###", "#", "★", "⚽", "\u{FE0F}", "\u{200D}", " ", "  ", "\u{A0}", "\t",
                "4K", "ᵁᴴᴰ", "³⁸⁴⁰ᴾ", "HD/RAW", "/", "HD", "HEVC", "24/7", "PPV", "SPORT", "One", "é", "Ä", "日本", "عربي", "(2024)", "[1999]", "S01E02", "+", "&", ".", ",", "'", "\"", "\u{FFFD}", "0", "12", "GREECE", "EX-YU", "EN", "AR|", "_", "*", "•", "▎", "►",
                "http://", "https", "?username=", "&password=", ":8080", "get.php", "Username:", "Pass", "\n", "=", "{utc}", "${start}", "2024-01-01 20:00:00", "2024-01-01:20-00", "99999999999999999999", "9223372036854775807", "-9223372036854775808", "%", "%zz", "1:2:3"]
    func made(_ n: Int) -> String { (0..<dice(n)).map { _ in bits[dice(bits.count)] }.joined() }
    for i in 0..<30_000 {
        let n = made(8)
        let c = Names.category(n)
        _ = (Names.channel(n), Names.film(n), Names.isHeading(n), Names.simple(n), Names.withoutVip(c), Names.country(n), Names.flag(n), Names.pin(c), Names.isVip(n), EpgMatcher.normalize(n))
        _ = (XtreamUrls.normalizeServer(n), XtreamUrls.tidyScheme(n), XtreamUrls.hasScheme(n), XtreamUrls.parseGetPhpLink(n), Base64Text.decodeIfEncoded(n), formDecode(n), n.oneLine)
        _ = (Catchup.lengthMs(id: n + "|\(n)|9223372036854775807", m3u: i % 2 == 0), Catchup.xtreamStartFromServer(n), XtreamParser.parseDuration(n), PosterSize.fit(n, width: Double(dice(3000))), XmltvTime.parse(n))
        if i % 20 == 0 { _ = (ProviderText.read(made(14)), Catchup.moveStart(n, minutes: 5), Catchup.later(id: "1|\(n)|60|\(n)", minutes: 7), Catchup.m3uUrl(channelUrl: n, type: ["xc", "fs", "append", "default", "shift", n][dice(6)], source: n, start: 1_700_000_000_000, stop: 1_700_003_600_000, now: 1_700_009_000_000)) }
        if i % 4 == 0 { _ = M3uParser.toLibrary(playlistId: "p", result: M3uParser.parse("#EXTM3U\n#EXTINF:-1 tvg-name=\"\(n)\" catchup-days=\"\(made(3))\" group-title=\"\(n)\",\(made(5))\n\(made(6))\n#EXTINF:0,\(made(5))\nhttp://h/series/u/p/\(n).mkv\n\(n)")) }
    }
    // Answers with other things in them than there should be, and with pieces missing.
    let odd = ["0", "-1", "1", "9223372036854775807", "-9223372036854775808", "99999999999999999999999", "1e300", "-1e300", "1.5", "null", "true", "\"\"", "\"x\"", "[]", "{}", "[[]]", "\"9223372036854775807\"", "\"-9223372036854775808\"", "\"99999999999999999\"", "\"1e18\"", "\"9223372036854775807:00:00\"", "\"9223372036854775807:00\"", "\"٣:٤\"", "[1,\"2\",null]", "\"\\ud800\"", "\"2024-01-01 20:00:00\""]
    let keys = ["user_info", "auth", "exp_date", "status", "max_connections", "allowed_output_formats", "server_info", "timezone", "stream_id", "series_id", "num", "name", "category_id", "category_ids", "category_name", "stream_icon", "cover", "epg_channel_id", "tv_archive", "tv_archive_duration", "rating", "added", "last_modified", "container_extension", "year",
                "episodes", "seasons", "season", "season_number", "episode_num", "id", "info", "duration_secs", "duration", "title", "epg_listings", "start_timestamp", "stop_timestamp", "start", "has_archive", "description", "genre", "cast", "backdrop_path", "releasedate", "plot", "bitrate", "video", "audio", "tags", "bit_rate", "BPS-eng"]
    func value(_ deep: Int) -> String {
        if deep > 0, dice(3) == 0 { return "[" + (0..<dice(3)).map { _ in value(deep - 1) }.joined(separator: ",") + "]" }
        if deep > 0, dice(2) == 0 { return object(deep - 1) }
        return odd[dice(odd.count)]
    }
    func object(_ deep: Int) -> String { "{" + (0..<(1 + dice(7))).map { _ in "\"\(keys[dice(keys.count)])\":\(value(deep))" }.joined(separator: ",") + "}" }
    let cats = ["1": "News", "0": ""]
    var read = 0
    for i in 0..<30_000 {
        var text = Array((i % 3 == 0 ? "[" + (0..<dice(4)).map { _ in object(2) }.joined(separator: ",") + "]" : object(3)).utf8)
        if i % 5 == 0, !text.isEmpty { for _ in 0..<(1 + dice(3)) { text[dice(text.count)] = UInt8(dice(256)) } }
        if i % 7 == 0 { text = Array(text.prefix(dice(text.count + 1))) }
        let data = Data(text)
        var all: [J] = J.list(data, only: XtreamParser.listed) ?? []
        if let j = try? J.parse(data) { all.append(j); all += j.array; all += j.fields.map { $0.1 }; read += 1 }
        for j in all {
            _ = (XtreamParser.parseLive(j, playlistId: "p", cats: cats, ext: "ts"), XtreamParser.parseMovie(j, playlistId: "p", cats: cats), XtreamParser.parseSeries(j, playlistId: "p", cats: cats))
            _ = (XtreamParser.parseSeriesInfo(j, playlistId: "p"), XtreamParser.parseEpgTable(j, channelId: "c"), XtreamParser.parseCategories(j), MediaExtras.from(j), MediaExtras.from(j["info"]))
            if let a = try? XtreamParser.parseAuth(j) { _ = (XtreamParser.ending(a.expiresAt), XtreamParser.formatDate(a.expiresAt)) }
        }
    }
    check(read > 10_000, "whatever a provider sends")
    for t in [Int.max, Int.min, 9_000_000_000_000_000, -1, 0] { _ = (XtreamParser.ending(t, now: 1_700_000_000_000), XtreamParser.formatDate(t)) }
}

struct SplitMix { var state: UInt64; mutating func next() -> UInt64 { state &+= 0x9E37_79B9_7F4A_7C15; var z = state; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) } }
// Sound: one unbroken line, whatever the times in the stream are
do {
    let R = 48_000.0
    func tone(_ hz: Double, _ from: Int, _ n: Int, _ loud: Float = 0.5) -> [Float] { (0..<n).flatMap { i -> [Float] in let v = Float(sin(2 * .pi * hz * Double(from + i) / R)) * loud; return [v, v] } }
    /// What's heard when it's all played at the places it's given: the sound, how often it wasn't joined to what was before, and the last place.
    func heard(_ s: [SoundLine.Stretch]) -> (all: [Float], holes: Int, over: Int) {
        var out: [Float] = [], holes = 0, over = 0, end = s.first?.start ?? 0
        for x in s { if x.start > end { holes += 1; out += [Float](repeating: 0, count: 2 * min(x.start - end, 480_000)) } else if x.start < end { over += 1 }; out += x.samples; end = x.end }
        return (out, holes, over)
    }
    /// The sharpest corner in it. A click is one, a tone hasn't any.
    func corner(_ a: [Float], skip: Int = 400) -> Float { var m: Float = 0; var i = 2 * skip; while i + 4 < a.count - 2 * skip { m = max(m, abs(a[i] - 2 * a[i + 2] + a[i + 4])); i += 2 }; return m }
    func play(_ line: inout SoundLine, _ pieces: Int, size: Int = 1024, from: Int = 0, hz: Double = 440, loud: Float = 0.5, at: (Int) -> Double?) -> [SoundLine.Stretch] {
        var out: [SoundLine.Stretch] = []
        for i in 0..<pieces { guard let t = at(i) else { continue }; let x = tone(hz, from + i * size, size, loud); out += x.withUnsafeBufferPointer { line.add($0.baseAddress!, count: size, at: t) } }
        return out
    }
    let calm = corner(tone(440, 0, 48_000))

    // A film in an MKV: every time is rounded to a thousandth of a second.
    func mkv(_ i: Int) -> Double { (Double(i) * 1024 / R * 1000).rounded() / 1000 }
    var wrong = 0; for i in 1..<2_800 where Int((mkv(i) * R).rounded()) != Int((mkv(i - 1) * R).rounded()) + 1024 { wrong += 1 }
    check(wrong > 2_000, "as it was: \(wrong) of 2800 pieces in a minute didn't follow the one before")
    var a = SoundLine(); var got = heard(play(&a, 2_800, at: mkv) + a.finish())
    eq(got.holes, 0, "a film: no holes"); eq(got.over, 0, "a film: nothing twice"); eq(a.breaks, 0, "a film: one line"); eq(a.nudges, 0, "a film: nothing to put right")
    eq(got.all.count, 2 * 2_800 * 1024, "a film: every sample is there")
    let want = tone(440, 0, 2_800 * 1024)
    check(zip(got.all, want).enumerated().allSatisfy { i, x in i < 400 || i > 2 * 2_800 * 1024 - 400 || x.0 == x.1 }, "a film: the sound is exactly what was in it")

    // Times that wander by up to 8 ms either way.
    var dice = SplitMix(state: 7)
    var b = SoundLine(); got = heard(play(&b, 3_000, at: { Double($0) * 1024 / R + Double(Int(dice.next() % 16_001) - 8_000) / 1e6 }) + b.finish())
    check(got.holes == 0 && got.over == 0 && b.breaks == 0 && corner(got.all) < calm * 1.05, "times that wander: \(got.holes) holes, corner \(corner(got.all)) of \(calm)")

    // A clock that's a little fast, for an hour: the sound follows the picture and nobody hears it.
    for ppm in [100.0, -100, 900, -900] {
        var c = SoundLine(), far = 0.0, holes = 0, end: Int?, sharp: Float = 0
        for i in 0..<(ppm.magnitude > 500 ? 20_000 : 168_750) {
            let t = Double(i) * 1024 / R * (1 + ppm / 1e6)
            let x = tone(440, i * 1024, 1024)
            for s in x.withUnsafeBufferPointer({ c.add($0.baseAddress!, count: 1024, at: t) }) { if let e = end, e != s.start { holes += 1 }; end = s.end; if i % 7 == 0 { sharp = max(sharp, corner(s.samples, skip: i < 50 ? 200 : 0)) } }
            if let e = end { far = max(far, abs(t * R - Double(e)) / R) }
        }
        check(holes == 0 && c.breaks == 0 && far < 0.13 && c.nudges > 0 && sharp < calm * 1.1, "a clock that's off by \(ppm) ppm: \(holes) holes, at most \(Int(far * 1000)) ms, \(c.nudges) samples put right, corner \(sharp) of \(calm)")
    }
    // How it sounds while it's put right: a high tone too.
    for hz in [100.0, 1_000, 6_000, 12_000] {
        var c = SoundLine(); let s = heard(play(&c, 900, hz: hz, at: { Double($0) * 1024 / R * (1 + ($0 > 60 ? 0.0009 : 0)) }) + c.finish())
        var most: Float = 0, sum = 0.0; for i in stride(from: 40_000, to: s.all.count - 40_000, by: 2) { most = max(most, abs(s.all[i])); sum += Double(s.all[i] * s.all[i]) }
        let level = (sum / Double((s.all.count - 80_000) / 2)).squareRoot() / (0.5 / 2.0.squareRoot())
        check(c.nudges > 100 && most < 0.503 && abs(level - 1) < 0.004, "\(Int(hz)) Hz while it's put right: \(c.nudges) samples, peak \(most), level \(level)")
    }

    // One piece got lost on the way: that isn't worth a hole.
    var d = SoundLine(); got = heard(play(&d, 2_000, at: { $0 == 500 ? nil : Double($0) * 1024 / R }) + d.finish())
    check(got.holes == 0 && d.breaks == 0 && d.nudges > 400, "a piece that got lost: \(got.holes) holes, \(d.nudges) samples put right")
    // A second of it is missing: then there's a hole of a second, and no click on either side.
    var e = SoundLine(); let hole = play(&e, 1_000, at: { $0 >= 500 && $0 < 547 ? nil : Double($0) * 1024 / R }) + e.finish(); got = heard(hole)
    check(got.holes == 1 && got.over == 0 && e.breaks == 1 && corner(got.all) < 0.02, "a second that's missing: \(got.holes) hole, corner \(corner(got.all))")
    eq(hole.first { $0.start >= 547 * 1024 }?.start, 547 * 1024, "after it, the sound is in its place again")
    // A channel's first pieces often don't say when they're to be heard, but for the very first.
    var k = SoundLine(), unsaid: [SoundLine.Stretch] = []
    check(k.next == nil, "a line that hasn't begun says nothing about what's next")
    for i in 0..<300 {
        guard let when = i > 0 && i < 10 ? k.next : 1 + Double(i) * 1024 / R else { continue }
        unsaid += tone(440, i * 1024, 1024).withUnsafeBufferPointer { k.add($0.baseAddress!, count: 1024, at: when) }
    }
    got = heard(unsaid + k.finish())
    check(got.holes == 0 && got.over == 0 && k.breaks == 0 && got.all.count == 2 * 300 * 1024, "pieces that don't say when: \(got.holes) holes, \(got.all.count / 2) samples")
    // The same comes again: it isn't heard twice.
    var f = SoundLine(); let twice = play(&f, 500, at: { Double($0) * 1024 / R }) + play(&f, 400, from: 450 * 1024, at: { Double($0 + 450) * 1024 / R }) + f.finish(); got = heard(twice)
    check(got.over == 0 && got.holes == 0 && twice.last!.end == 850 * 1024 && corner(got.all) < 0.02, "a second time: \(got.over) over one another, \(got.holes) holes, ends at \(twice.last!.end), corner \(corner(got.all))")
    // Pieces that came damaged are left out: the hole is filled, nothing clicks, and what follows is in its place at once.
    for (lost, size) in [(500..<501, 1536), (500..<503, 1024), (500..<504, 1024), (500..<501, 256), (500..<501, 100)] {
        var w = SoundLine(), parts: [SoundLine.Stretch] = []
        for i in 0..<1_000 {
            if lost.contains(i) { w.broken(); continue }
            parts += tone(440, i * size, size).withUnsafeBufferPointer { w.add($0.baseAddress!, count: size, at: Double(i * size) / R) }
        }
        parts += w.finish(); got = heard(parts)
        let all = got.all.count / 2, places = got.all.map(abs).max()!, gone = lost.count * size
        // How long it's really quiet: the filling dies away, and the next piece rises.
        var quiet = 0, longest = 0; for i in max(0, lost.lowerBound * size - 200)..<min(all, lost.upperBound * size + 700) { if abs(got.all[2 * i]) < 0.01 { quiet += 1; longest = max(longest, quiet) } else { quiet = 0 } }
        check(got.holes == 0 && got.over == 0 && w.breaks == 0 && w.nudges == 0 && (gone > 240 ? all == 1_000 * size && w.filled == 1 : w.filled == 0) && corner(got.all) < 0.02 && places <= 0.501 && longest < gone / 2 + 500, "\(lost.count) damaged of \(size): \(got.holes) holes, corner \(corner(got.all)), \(all) samples, quiet for \(longest)")
    }
    // Two in a row, and then again and again: every tenth piece.
    var often = SoundLine(), many: [SoundLine.Stretch] = []
    for i in 0..<2_000 { if i % 10 == 3 || i % 10 == 4 { often.broken() } else { many += tone(440, i * 1536, 1536).withUnsafeBufferPointer { often.add($0.baseAddress!, count: 1536, at: Double(i) * 1536 / R) } } }
    got = heard(many + often.finish()); check(got.holes == 0 && got.over == 0 && often.filled == 200 && corner(got.all) < 0.02, "damaged all the time: \(often.filled) filled, corner \(corner(got.all))")
    var judge = SoundLine(); _ = play(&judge, 100, loud: 0.1, at: { Double($0) * 1024 / R })
    func absurd(_ loud: Float) -> Bool { tone(700, 0, 1024, loud).withUnsafeBufferPointer { judge.absurd($0.baseAddress!, count: 1024) } }
    check(!absurd(0.1) && !absurd(0.16) && absurd(0.25) && absurd(1.4) && absurd(.nan) && SoundLine().absurd([0.1, 0.1], count: 1), "a damaged piece that's far too loud is known")

    // Another place in the film.
    f.reset(); let after = play(&f, 100, at: { 10 + Double($0) * 1024 / R }) + f.finish()
    eq(after.first?.start, 480_000, "after a skip back it begins where it was skipped to")

    // Surround sound that is too loud together: never above what there's room for, and still a clean tone.
    for loud in [0.3, 0.97, 1.4, 2.4] as [Float] {
        var g = SoundLine(); let s = heard(play(&g, 600, hz: 100, loud: loud, at: { Double($0) * 1024 / R }) + g.finish()).all
        let top = s.map(abs).max()!
        // What isn't the tone itself: the rest after taking the best fitting one out, over the last quarter.
        var c = 0.0, d = 0.0, p = 0.0, n = 0; let from = 480 * 960, to = 480 * 1_200
        for i in from..<to { let v = Double(s[2 * i]), w = 2 * .pi * 100 * Double(i) / R; c += v * cos(w); d += v * sin(w); p += v * v; n += 1 }
        let rest = (max(0, p - 2 * (c * c + d * d) / Double(n)) / p).squareRoot()
        check(top <= 0.981 && rest < 0.006 && (loud > 0.98 || abs(top - loud) < 0.001), "as loud as \(loud): at most \(top), \((rest * 100_000).rounded() / 1000) % that isn't the tone")
    }
    // A bang in quiet speech: the speech before it is as it was, and back to that soon after.
    var h = SoundLine(); let bang = heard(play(&h, 100, loud: 0.1, at: { Double($0) * 1024 / R }) + play(&h, 10, from: 102_400, loud: 2.2, at: { Double($0 + 100) * 1024 / R }) + play(&h, 300, from: 112_640, loud: 0.1, at: { Double($0 + 110) * 1024 / R }) + h.finish()).all
    func loudest(_ from: Int, _ n: Int) -> Float { bang[(2 * from)..<(2 * (from + n))].map(abs).max()! }
    check(loudest(0, 102_400) <= 0.98 && abs(loudest(50_000, 40_000) - 0.1) < 0.001 && loudest(102_400, 10_240) < 0.981 && abs(loudest(112_640 + 72_000, 40_000) - 0.1) < 0.002, "a bang: \(loudest(50_000, 40_000)) before, \(loudest(102_400, 10_240)) in it, \(loudest(112_640 + 72_000, 40_000)) soon after")

    // Anything at all: nothing stops it, and nothing is ever heard over something else.
    var x = SoundLine(), last = Int.min, bad = 0, total = 0
    for i in 0..<60_000 {
        let n = [1, 2, 7, 480, 1024, 1115, 1536, 2048, 9_000][Int(dice.next() % 9)]
        let w = Int(dice.next() % 40), t = w < 5 ? [Double.nan, .infinity, -1e300, Double(dice.next() % 100), -3][w] : Double(max(last, 0)) / R + Double(Int(dice.next() % 5_000) - 2_000) / 1e5
        var v = [Float](repeating: 0.2, count: 2 * n); if dice.next() % 9 == 0 { v[Int(dice.next() % UInt64(2 * n))] = [.nan, .infinity, -.infinity, 1e30, 3][Int(dice.next() % 5)] }
        for s in v.withUnsafeBufferPointer({ x.add($0.baseAddress!, count: n, at: t) }) + (dice.next() % 500 == 0 ? x.finish() : []) {
            if s.start < last || s.samples.isEmpty || s.samples.contains(where: { !(abs($0) <= 0.981) }) { bad += 1 }; last = s.end; total += s.samples.count
        }
        if dice.next() % 3_000 == 0 { x.reset(); last = Int.min }
    }
    check(bad == 0 && total > 10_000_000, "any sound at any time: \(bad) bad of \(total)")

    let began = Date(); var y = SoundLine(); let piece = tone(300, 0, 1024, 1.2)
    for i in 0..<84_375 { _ = piece.withUnsafeBufferPointer { y.add($0.baseAddress!, count: 1024, at: Double(i) * 1024 / R) } }
    print("half an hour of sound: \(Int(Date().timeIntervalSince(began) * 1000)) ms")
}

// The clock that picture and sound share, with channels and films as they arrive
do {
    struct Mux { var wobble = 0.0, lag = 0.0, burst = 0.0, speed = 8.0, live = true, soundFrom: Double? = nil, soundTo = 1e9, picturesTo = 1e9, room = 1.0, fps = 25.0; var holes: [(Double, Double)] = []; var gaps: [(Double, Double)] = []; var lost: [(Double, Double)] = []; var length = 1e9
        /// It comes in parts so long, each ready so much later than it should be at the most; `pace`: it's sent slower than it plays.
        var parts = 0.0, uneven = 0.0, pace = 1.0, head: Double? = nil
    }
    struct Seen { var began = -1.0, stops = 0, missing = 0.0, stood = 0.0, played = 0.0, at = 0.0, leapt = 0.0, times: [Double] = [], runs: [Double] = [] }
    /// Plays a minute of it, looking a hundred times a second. `old`: as it was decided before.
    func play(_ m: Mux, _ long: Double = 60, old: Bool = false) -> Seen {
        var r = ClockRule(live: m.live, head: m.head), seen = Seen(), now = 0.0, running = false, dry: Double? = nil, waitFrom = 0.0, got = 0.0, t = 0.0, since = 0.0, lateBy = SplitMix(state: 7), whole = 0.0, nextAt = 0.0
        var v = ClockRule.Side(exists: true), s = ClockRule.Side(exists: true)
        while t < long {
            t += 0.01
            // What's in a picture varies, and so does how long it takes to come.
            var sent = m.burst + t * m.pace - m.wobble * (1 - cos(t * .pi)) / 2
            if m.parts > 0 {
                while t >= nextAt { whole += 1; nextAt = whole * m.parts + m.uneven * Double(lateBy.next() % 1_000) / 1_000 }
                sent = m.burst + (whole - 1) * m.parts
            }
            if !m.holes.contains(where: { t >= $0.0 && t < $0.1 }) { got = min(m.length, got + (got < sent ? min(0.01 * m.speed, sent - got) : 0)) }
            // Pictures come one at a time; the sound for them comes later in the stream, and may be missing for a part.
            let seenTo = min(m.picturesTo, (got * m.fps).rounded(.down) / m.fps), limit = (running ? now : (v.first ?? 0)) + m.room
            var heard = min(got - m.lag, m.soundTo); for g in m.gaps where heard > g.0 && heard < g.1 { heard = g.0 }
            if got > 0 { if v.first == nil { v.first = 0 }; v.full = seenTo > limit; v.last = max(v.last, min(seenTo, limit)) ; v.waiting = seenTo > limit }
            let from = m.soundFrom ?? -m.lag
            if got > 0, heard > from { if s.first == nil { s.first = from; s.last = from }; if heard > s.last { r.soundCame(at: heard, read: seenTo); r.came(from: m.gaps.first { s.last >= $0.0 && s.last < $0.1 && heard >= $0.1 }?.1 ?? s.last, to: heard, now: running ? now : nil) }; s.last = max(s.last, heard) }
            for g in m.lost { if seenTo > g.0 { v.last = max(v.last, min(g.1, g.0)); if seenTo >= g.1 { v.gaps = [(g.0, g.1)] } }; if heard >= g.1 { s.gaps = [(g.0, g.1)] } }
            let end = got >= m.length; v.ended = end; s.ended = end; v.read = seenTo; s.read = s.first == nil ? 0 : heard
            if !old, running, let to = r.leap(at: now, picture: v, sound: s) { seen.leapt += to - now; now = to }
            if running {
                now += 0.01; seen.played += 0.01
                if now > s.last + 0.001, now < m.length - 0.05, now > from, now < m.soundTo, !m.gaps.contains(where: { now >= $0.0 && now <= $0.1 }) { seen.missing += 0.01 }
                if old ? (now > max(v.last, s.last) - 0.03 && !end) : r.runsDry(at: now, picture: v, sound: s, read: seenTo) { running = false; dry = now; waitFrom = t; seen.stops += 1; seen.times.append(t); seen.runs.append(t - since); r.stopped(at: t) }
            } else {
                let w = t - waitFrom
                if let d = dry {
                    seen.stood += 0.01
                    if old ? (max(v.last, s.last) - d > 1.2 || (w > 5 && max(v.last, s.last) - d > 0.2)) : r.goesOn(from: d, picture: v, sound: s, waited: w, end: end) { running = true; dry = nil; since = t }
                } else if old {
                    guard v.first != nil || s.first != nil, (v.first != nil && s.first != nil) || w > 4 else { continue }
                    let a = [v.first, s.first].compactMap { $0 }.max()!
                    if max(v.last, s.last) - a < (m.live ? 0.4 : 0.25), w < 2 { continue }
                    running = true; now = a; seen.began = t; seen.at = a
                } else if let a = r.start(picture: v, sound: s, read: seenTo, waited: w, end: end) { running = true; now = a; seen.began = t; seen.at = a; since = t }
            }
        }
        return seen
    }
    func told(_ x: Seen) -> String { String(format: "began after %.2f s at %.2f, %d stops (%.1f s), %.2f s without its sound", x.began, x.at, x.stops, x.stood, x.missing) }

    let quick = play(Mux(lag: 0.6, burst: 5)); check(quick.began < 0.4 && quick.stops == 0 && quick.missing == 0, "a channel that begins with a few seconds at once: \(told(quick))")
    for lag in [0.1, 0.45, 0.8, 1.5, 2.5] {
        let now = play(Mux(lag: lag)), before = play(Mux(lag: lag), old: true)
        print("  sound \(lag) s after the picture, nothing in store: \(told(now)); before: \(told(before))")
        check(now.missing < 0.02 && now.stops == 0 && now.began < lag + 1.4, "a channel whose sound comes \(lag) s after the picture: \(told(now))")
    }
    for lag in [0.1, 0.5, 1.2] {
        let uneven = play(Mux(wobble: 0.7, lag: lag, burst: 0.2)); check(uneven.stops == 0 && uneven.missing < 0.02 && uneven.began < lag + 2.2, "one that comes unevenly, sound \(lag) s after: \(told(uneven))")
    }
    // Hiccups: it stops, and goes on with both.
    for lag in [0.0, 0.5, 1.2] {
        let m = Mux(lag: lag, burst: 1.5, holes: [(10, 12.5), (30, 31), (40, 44)]), now = play(m), before = play(m, old: true)
        print("  hiccups, sound \(lag) s after: \(told(now)); before: \(told(before))")
        check(now.missing < 0.05 && now.stops <= 3 && now.stood < 9, "hiccups with the sound \(lag) s after: \(told(now))")
    }
    // Very large pictures: they come in parts of many seconds, never quite in time, and the phone has room for only a few of them.
    for (parts, uneven, burst) in [(10.0, 2.0, 1.0), (6, 1.5, 3), (10, 4, 6), (4, 1, 0.5)] {
        let m = Mux(lag: 1.2, burst: burst, speed: 3, room: 0.24, fps: 50, parts: parts, uneven: uneven, head: 2.5), now = play(m, 600), before = play(m, 600, old: true)
        print("  4K in parts of \(parts) s, up to \(uneven) s late: \(told(now)), at \(now.times.map { Int($0) }); before: \(before.stops) stops, the last at \(Int(before.times.last ?? 0))")
        check(now.stops <= 6 && now.missing < 0.05 && now.stood < 22 && (now.times.last ?? 0) < 240, "4K in parts of \(parts) s: \(told(now)), at \(now.times.map { Int($0) })")
    }
    // A line that's too slow for it: nothing helps, but it stops seldom, and then plays for a while.
    for pace in [0.9, 0.7, 0.4] {
        let m = Mux(lag: 0.8, burst: 3, speed: 3, room: 0.24, fps: 50, pace: pace, head: 2.5), now = play(m, 300), before = play(m, 300, old: true)
        print("  a line with \(pace) of what's needed: \(told(now)), played \(Int(now.played)) s; before: \(before.stops) stops, played \(Int(before.played)) s")
        check(now.runs.dropFirst(4).allSatisfy { $0 > 4 } && now.stops <= before.stops / 2 + 1 && now.played > 300 * pace - 30 && now.missing < 0.1, "a line with \(pace) of what's needed: \(told(now)), it played for \(now.runs.map { Int($0) }) s")
    }
    // Very far apart: the pictures wait for it, more than once if need be, and then it's all there.
    let far = play(Mux(lag: 7, burst: 1)); print("  sound 7 s after the picture: \(told(far))")
    do {
        // A film whose first picture comes two seconds after its sound, and a phone that takes only a second and a half of that.
        var r = ClockRule(); let v = ClockRule.Side(exists: true, first: 2, last: 3.2, full: true)
        check(r.start(picture: v, sound: .init(exists: true, first: 0, last: 1.0), read: 9, waited: 0.2, end: false) == nil, "a film's sound comes first: more is on its way")
        check(r.start(picture: v, sound: .init(exists: true, first: 0, last: 1.5, full: true), read: 9, waited: 0.2, end: false) == 0, "no room for more: it begins with the sound")
        check(r.start(picture: v, sound: .init(exists: true, first: 0, last: 2.5, full: true), read: 9, waited: 0.2, end: false) == 2, "with room it begins with both")
        // Everything of it is there but the sound: it has come in and the phone hasn't got round to it, or there isn't any here.
        let seen = ClockRule.Side(exists: true, first: 0, last: 1.2, full: true); var q = ClockRule()
        check(q.start(picture: seen, sound: .init(exists: true, waiting: true), read: 12, waited: 2, end: false) == nil && !q.silent, "a film's sound waits for its decoder, and the film for the sound")
        check(q.start(picture: seen, sound: .init(exists: true, waiting: true), read: 12, waited: 4.1, end: false) == 0 && q.silent, "but not for ever")
        var m = ClockRule()
        check(m.start(picture: seen, sound: .init(exists: true), read: 12, waited: 1.1, end: false) == 0 && m.silent, "where there's no sound a film begins without it")
    }
    check(far.stops <= 4 && far.missing < 6 && far.stood < 14, "a channel whose sound comes seven seconds after the picture: \(told(far))")
    // A part is lost on its way: it goes on with what comes after, and doesn't stand still for as long as that would have lasted.
    let lost = play(Mux(lag: 0.5, burst: 6, gaps: [(20, 25)], lost: [(20, 25)])); check(abs(lost.leapt - 5) < 0.1 && lost.stops == 0 && lost.missing < 0.02, "five seconds that were lost: \(told(lost)), leapt \(lost.leapt) s")
    // The sound isn't there: from the start, for a part, and from somewhere on.
    let none = play(Mux(burst: 3, soundFrom: 1e9)); check(none.began > 3.9 && none.began < 4.2 && none.stops == 0, "a channel without a sound: \(told(none))")
    let part = play(Mux(lag: 0.3, burst: 6, gaps: [(20, 26)])); check(part.stops == 0, "six seconds without sound, with more in store: \(told(part))")
    let thin = play(Mux(lag: 0.3, burst: 0.5, gaps: [(20, 30)])); check(thin.stops <= 1 && thin.stood < 3.3, "ten seconds without sound, with nothing in store: \(told(thin))")
    let ends = play(Mux(lag: 0.3, burst: 0.5, soundTo: 20)); check(ends.stops <= 1 && ends.stood < 3.3 && ends.played > 50, "the sound ends and the pictures don't: \(told(ends))")
    let freeze = play(Mux(lag: 0.3, burst: 1, picturesTo: 15)); check(freeze.stops == 0 && freeze.missing == 0, "the pictures end and the sound doesn't: \(told(freeze))")
    let slides = play(Mux(lag: 0.2, burst: 2, fps: 0.1)); check(slides.began < 1.8 && slides.stops == 0 && slides.missing == 0, "a radio station with a slide now and then: \(told(slides))")
    // Films.
    let film = play(Mux(lag: 0.2, burst: 40, live: false)); check(film.began < 0.2 && film.stops == 0 && film.missing == 0, "a film: \(told(film))")
    let quiet = play(Mux(burst: 40, live: false, soundFrom: 6)); check(quiet.at == 0 && quiet.began < 1.7 && quiet.stops == 0, "a film whose sound begins after six seconds: \(told(quiet))")
    let mute = play(Mux(burst: 40, live: false, soundFrom: 60)); check(mute.at == 0 && mute.began < 1.3 && mute.stops == 0, "a place in a film without sound for a minute: \(told(mute))")
    let short = play(Mux(lag: 0, burst: 40, live: false, length: 0.2)); check(short.began >= 0 && short.stops == 0, "a film of a fifth of a second: \(told(short))")
    let stalls = (0..<12).map { (k: Int) -> (Double, Double) in let from: Double = 5 + 4 * Double(k); return (from, from + 1.5) }
    let slow = play(Mux(lag: 0.5, burst: 1, live: false, holes: stalls)); check(slow.missing < 0.1, "a film over a poor connection: \(told(slow))")

    // Times that jump, with the sound a little behind the picture.
    var line = Timeline(), lastV = 0.0, lastA = 0.0, worst = 0.0, apart = 0.0, order: [(Int32, Double, Double)] = []
    let piece: Double = 1024.0 / 48000, picture = 0.04, begins: [Double] = [1000, 0, 5, 90_000, 3, 0]
    for (round, from) in begins.enumerated() {
        let base = Double(round) * 10
        for k in 0..<250 { let t = Double(k) * picture; order.append((0, from + t, base + t)) }
        for k in 0..<469 { let t = Double(k) * piece; order.append((1, from + t, base + t + 0.7)) }
    }
    order.sort { $0.2 < $1.2 }
    for (n, x) in order.enumerated() {
        let isPicture = x.0 == 0, lasts = isPicture ? picture : piece
        guard let t = line.place(x.1, of: x.0, lasts: lasts) else { worst = 99; continue }
        let step = t - (isPicture ? lastV : lastA) - lasts
        if n > 60 { worst = max(worst, abs(step)) }
        if isPicture { lastV = t } else { lastA = t; let belongs = 1000 + x.2 - 0.7; apart = max(apart, abs(t - belongs)) }
    }
    check(worst < 0.03 && apart < 0.05, String(format: "a channel in a loop: %.3f s at most between two packets, %.3f s from where it belongs", worst, apart))
    var two = Timeline(); _ = two.place(500, of: 0, lasts: 0.04); let own = two.place(3, of: 1, lasts: 0.02)!, next = two.place(3.02, of: 1, lasts: 0.02)!
    check(own == 500 && abs(next - 500.02) < 1e-9, "sound with a clock of its own")
    two.reconnected()
    check(two.place(495, of: 0, lasts: 0.04) == nil && two.place(500, of: 0, lasts: 0.04) == nil && two.place(500.04, of: 0, lasts: 0.04) == 500.04, "what was here before a new connection isn't played again")
    check(two.place(490, of: 0, lasts: 0.04).map { abs($0 - 500.08) < 1e-9 } == true, "but later on a time that jumps back a little is a new beginning")
    check(two.place(9, of: 1, lasts: 0.02).map { abs($0 - 506) < 1e-9 } == true, "five seconds that were lost stay where they were")
}

// Apple's question for stars: after a few good days, and not otherwise
do {
    var p = Praise(); let now = 1_800_000_000_000
    check(p.watched(minutes: 20, stops: 0, failed: false, day: 10) && p.watched(minutes: 30, stops: 0, failed: false, day: 10) && !p.mayAsk(version: "2.3.0", now: now), "stars: one good day isn't enough")
    check(p.watched(minutes: 12, stops: 1, failed: false, day: 11) && !p.mayAsk(version: "2.3.0", now: now), "stars: nor are two")
    check(!p.watched(minutes: 2, stops: 0, failed: false, day: 12) && p.days == [10, 11] && p.minutes == 62, "stars: a short look around says nothing")
    check(p.watched(minutes: 9, stops: 0, failed: false, day: 14) && p.mayAsk(version: "2.3.0", now: now), "stars: after the third they're asked for")
    check(Praise(p.data) == p && Praise(Data()) == Praise() && Praise(Data("old".utf8)) == Praise(), "stars: it's remembered")
    var bad = p; check(!bad.watched(minutes: 30, stops: 6, failed: false, day: 15) && bad.days.isEmpty && !bad.mayAsk(version: "2.3.0", now: now), "stars: a channel that stopped again and again: it begins anew")
    bad = p; check(!bad.watched(minutes: 40, stops: 0, failed: true, day: 15) && !bad.mayAsk(version: "2.3.0", now: now), "stars: and so it does after an error")
    p.ask(version: "2.3.0", now: now)
    check(!p.mayAsk(version: "2.3.1", now: now + 200 * 86_400_000) && !p.mayAsk(version: "2.4.0", now: now + 100 * 86_400_000) && p.mayAsk(version: "2.4.0", now: now + 121 * 86_400_000), "stars: once for a version, and months apart")
}

// Dolby sound that came whole, and that didn't
do {
    let pieces = [("AC-3, 48 kHz", "C3fjgwBAL4QpAk0Tx/JEhS+fOk0J89hvs6VLrfUqaky/spBB+EIA3FmisDmCoNEoZIB2TCexxbG6sKZfmrnSMkA1OwWshan6XCTXlIbSmSAIr9BDO+kEjAFoWAUm7JANyVruhKKu0LX/6Vu2RkgHH0Z5LKjvihVc91O8UyAA15c="),
        ("AC-3, 44.1 kHz", "C3cP/UFAL4QpAsCJx/OFeE/ccHzlPDSqqTmQgrvntYy/tPAks+icEa/Jw8CfuS//9Q3MQAETO/+LjV/4kNYANEIAy1DQDTs79ncbF2dcBsRW/wFQ4MQBPyjUhfpoSGzSDfI1P6o21QCWeQ524PHnadycsvcQLm1VQB3wunDn56cQA47MsOf2K2vA75c="),
        ("AC-3, 32 kHz", "C3cWB4BAL4QpA4CFk/PcKnESvlNODYrKIjjfWe0qdcy/uRDsA7dP0mEdA8eGDvZXTp9j5vLQhnYoJrlEAFftI7+We7wKPeiH5arFvlBr5D2ZBEhIwFAOwIuBBjoYH3I4edFrtNkXPmHs1IOwk2RiQAV9UXPVV2SDwp0vtl9tN2MGc0SZEawJkHUA7A29gO6j0+sMkL01sEeza+hKz6BF2g3UxABXxPj7R2lgajmgGu/y9C6wWpQ4mjER1yqAAHmS"),
        ("E-AC-3", "C3cAPzKHwAAABhgBJonj+SJCl8+dJoT57DfZ0qXW+pU1IQbwhAG4s0VgcwVBolE8jsjCexxbG6sKZfmrnXLUNT2C1kLU/S4Sa8pDaDOIRP9BDO+kEjAFoWAUnCxjcytd0JRV2ha//St2zLaOO0Z5LKjvihVc91O8Ds4AAAAAttc=")]
    func whole(_ d: [UInt8]) -> Bool? { d.withUnsafeBufferPointer { Dolby.whole($0.baseAddress!, count: d.count) } }
    var dice = SplitMix(state: 9)
    for (name, text) in pieces {
        let d = [UInt8](Data(base64Encoded: text)!)
        check(whole(d) == true && whole(d + d) == true && whole(d + [0, 0, 0]) == true, "\(name): it's whole, and two of them")
        var missed = 0
        for _ in 0..<300 {
            var x = d; let i = 2 + Int(dice.next() % UInt64(d.count - 2)); x[i] ^= UInt8(1 + dice.next() % 255); if whole(x) != false { missed += 1 }
            x = d + d; x.removeSubrange(40..<(40 + 60)); if whole(x) != false { missed += 1 }
        }
        check(missed <= 1 && whole(Array(d.dropLast(5))) == false && whole([UInt8](repeating: 7, count: 90)) == nil && whole([0x0B]) == nil, "\(name): every damaged one is noticed (\(missed) weren't)")
    }
    var usual = Dolby(), lying = Dolby(), hit = Dolby()
    check((0..<500).allSatisfy { usual.plays($0 % 9 != 5) == ($0 % 9 != 5) } && usual.counts, "one damaged now and then isn't played")
    check((0..<500).allSatisfy { _ in lying.plays(false) } && !lying.counts && lying.plays(nil), "a channel whose sums are all wrong is played")
    _ = hit.plays(true); let out = (0..<200).filter { _ in !hit.plays(false) }.count; check(out > 8 && out < 25 && hit.plays(false) && (0..<12).allSatisfy { _ in hit.plays(true) } && !hit.plays(false), "from somewhere on they're all wrong: \(out) weren't played")
}

// Pictures that come damaged, and more of them than the phone can make
do {
    /// A decoder: it needs a key picture first, gives up over a damaged one, and takes so long for each. `fake`: like FFmpeg's with the
    /// phone's, which begins anew when it's given something it can't use.
    struct Channel { var fps = 50.0, gop = 50, open = 0, every = 0, cost = 0.008, spare = 0.5, store = 5.0, phoneAfter = 0.0, never = false, known = true, large = true, from = 0, long = 40.0 }
    struct Told { var shown = 0, worst = 0.0, renewed = 0, skipped = 0, behind = 0.0, soft = 0 }
    func play(_ c: Channel, care: Bool = true) -> Told {
        // `whole`: it has everything since the last key picture; `chain`: and what came before that. `open`: so many after a key picture are shown before it.
        var r = PictureRule(known: c.known, large: c.large), t = 0.0, told = Told(), whole = false, chain = false, fed = -1, last = 0.0, byPhone = c.phoneAfter == 0 && !c.never, hands = 1.0
        if care { r.begins(at: 0) }
        for n in c.from..<Int(c.long * c.fps) {
            let i = n % c.gop, key = i == 0, leads = i > 0 && i <= c.open
            let at = Double(n - c.from + (key ? c.open : leads ? -1 : 0)) / c.fps, broken = c.every > 0 && n % c.every == c.every / 2, needed = n % 2 == 0
            // It has come in so long before its time; the phone takes no more than a quarter of a second ahead.
            t = max(t, at - 0.25)
            let step = care ? r.next(key: key, at: at, behind: t - at, clock: t) : .make
            switch step {
            case .skip: continue
            case .renew(let by): t += 0.03; whole = false; byPhone = by && !c.never && t > c.phoneAfter; if !by { hands = 3 }
            case .sparing: if !needed && !key { continue }
            case .begin: whole = false
            case .make: break
            }
            if key { chain = whole && fed == n - 1; whole = true }
            fed = n
            if (broken && byPhone) || !whole || (leads && !chain && byPhone) {
                // The phone's decoder begins anew each time, and that takes a while.
                t += byPhone ? 0.03 : 0.01; whole = false
                if care { r.failed(byPhone ? .picture : .data, clock: t) }
                continue
            }
            t += byPhone ? c.cost : 0.05 / hands
            if !byPhone { told.soft += 1 }
            if care { r.came(byPhone: byPhone, clock: t) }
            told.worst = max(told.worst, at - last); last = max(last, at)
            if t < at + 0.1 { told.shown += 1 }
            told.behind = max(0, t - at)
        }
        told.renewed = r.renewed; told.skipped = r.skipped
        return told
    }
    let fine = play(Channel()); check(fine.shown > 1_990 && fine.skipped == 0 && fine.renewed == 0, "a 4K channel as it should be: \(fine)")
    let begins = play(Channel(from: 13)); check(begins.shown > 1_930 && begins.skipped == 0 && begins.renewed == 0, "it begins with the first key picture: \(begins)")
    let hurt = play(Channel(every: 170)), before = play(Channel(every: 170), care: false)
    print("  damaged now and then: \(hurt); before: \(before)")
    check(hurt.worst < 1.05 && hurt.renewed == 0 && hurt.shown > 1_300 && hurt.behind < 0.05, "4K with a damaged picture now and then: \(hurt)")
    // Those right after a key picture lean on what was before it, as in nearly every channel in 4K.
    let opened = play(Channel(open: 3)); check(opened.shown > 1_980 && opened.skipped == 0 && opened.renewed == 0, "an open group as it should be: \(opened)")
    let sore = play(Channel(open: 3, every: 170)), stuck = play(Channel(open: 3, every: 170), care: false)
    print("  open groups, damaged now and then: \(sore); before: \(stuck)")
    check(sore.worst < 1.05 && sore.renewed == 0 && sore.shown > 1_280 && sore.behind < 0.05, "4K with open groups and a damaged picture now and then: \(sore)")
    let once = play(Channel(open: 3, every: 4_000, long: 60)), never = play(Channel(open: 3, every: 4_000, long: 60), care: false)
    print("  open groups, damaged a single time: \(once); before: \(never)")
    check(once.shown > 2_900 && once.worst < 1.15 && never.shown < 2_200, "a single damaged picture is over with the next key picture: \(once), before: \(never)")
    let enter = play(Channel(open: 3, from: 13)); check(enter.shown > 1_920 && enter.renewed == 0 && enter.behind < 0.05, "it begins with an open group: \(enter)")
    let long = play(Channel(gop: 500, every: 900, long: 60)), wild = play(Channel(gop: 500, every: 900, long: 60), care: false)
    print("  key pictures ten seconds apart, damaged now and then: \(long); before: \(wild)")
    check(long.renewed <= 1 && long.behind < 0.05, "key pictures ten seconds apart: \(long)")
    // The phone's decoder isn't free for the first seconds, or never.
    let taken = play(Channel(phoneAfter: 3)), left = play(Channel(phoneAfter: 3), care: false)
    print("  its decoder is taken for three seconds: \(taken); before: \(left)")
    check(taken.renewed >= 1 && taken.renewed <= 4 && taken.shown > 1_600 && taken.behind < 0.05, "the phone's decoder is free after three seconds: \(taken)")
    let none = play(Channel(never: true)), poor = play(Channel(never: true), care: false)
    print("  a kind its decoder can't make: \(none); before: \(poor)")
    check(none.renewed <= 6 && none.behind < 0.2 && none.worst < 2.2 && poor.behind > 20, "4K that the phone's decoder can't make: \(none)")
    // Just too slow for all of them: it saves on those that nothing needs.
    let tight = play(Channel(cost: 0.024)), late = play(Channel(cost: 0.024), care: false)
    print("  a phone that's a little too slow: \(tight); before: \(late)")
    check(tight.behind < 0.15 && tight.worst < 0.2 && tight.shown > 1_200 && late.behind > 5, "a phone that's a little too slow: \(tight)")
    let small = play(Channel(fps: 25, cost: 0.004, never: true, large: false)); check(small.renewed <= 1 && small.shown > 900, "a small picture is made by FFmpeg: \(small)")
    let other = play(Channel(fps: 25, never: true, known: false, large: false)); check(other.renewed == 0, "a kind that the phone doesn't know: \(other)")
    // An HD channel that's damaged again and again is better off with FFmpeg's decoder, which makes something of nearly everything.
    let rough = play(Channel(fps: 25, gop: 50, every: 60, large: false)); check(rough.renewed == 1 && rough.soft > 700 && rough.worst < 2.1, "an HD channel that's damaged again and again: \(rough)")
    let seldom = play(Channel(fps: 25, gop: 50, every: 510, large: false, long: 80)); check(seldom.renewed == 0 && seldom.soft == 0, "one that's damaged now and then stays with the phone's: \(seldom)")
    // What becomes of the decoder. Taken away, or silent: a new one with the next key picture. After a damaged one it goes on with the same.
    func rule(_ large: Bool) -> PictureRule { var r = PictureRule(known: true, large: large); r.begins(at: 0); _ = r.next(key: true, at: 0, behind: -1, clock: 0); r.came(byPhone: true, clock: 0.01); return r }
    for large in [true, false] {
        for (what, then) in [(PictureRule.Trouble.taken, PictureRule.Step.renew(byPhone: true)), (.silent, .renew(byPhone: true)), (.picture, .begin)] {
            var r = rule(large); r.failed(what, clock: 1)
            check(r.next(key: false, at: 1.1, behind: -1, clock: 1.1) == .skip && r.next(key: true, at: 2, behind: -1, clock: 1.2) == then, "after \(what): \(then)")
            check(r.next(key: false, at: 2.1, behind: -1, clock: 1.3) == .make, "and it goes on after \(what)")
        }
        var w = PictureRule(known: true, large: large); w.begins(at: 0); check(w.isWaiting, "it waits for the first key picture"); _ = w.next(key: true, at: 0, behind: -1, clock: 0); check(!w.isWaiting, "and begins with it")
        var r = rule(large); r.missed(); check(r.next(key: false, at: 0.1, behind: -1, clock: 0.1) == .make && r.damaged == 1, "one that no other needs is missed")
        r.spared(); check(r.skipped == 1, "and one left out")
        // An app that was away for a while: that says nothing against the phone's decoder.
        for i in 1...9 { r.failed(.taken, clock: Double(i)); _ = r.next(key: true, at: Double(i), behind: -1, clock: Double(i) + 0.1); r.came(byPhone: true, clock: Double(i) + 0.2) }
        r.failed(.picture, clock: 10); check(r.next(key: true, at: 11, behind: -1, clock: 11) == .begin, "taken away again and again, it's still the phone's")
        r = rule(large); var by: [Bool] = []
        for i in 1...4 {
            r.failed(.silent, clock: Double(i)); let s = r.next(key: true, at: Double(i), behind: -1, clock: Double(i) + 0.1)
            if case .renew(let b) = s { by.append(b) }
            r.came(byPhone: by.last ?? true, clock: Double(i) + 0.2)
        }
        eq(by, large ? [true, true, true, true] : [true, true, false], "silent again and again: \(large ? "there's no other for 4K" : "FFmpeg's from then on")")
        // One new decoder after another, and nothing comes of any
        r = rule(large); by = []
        for i in 1...5 { r.failed(.taken, clock: Double(i)); if case .renew(let b) = r.next(key: true, at: Double(i), behind: -1, clock: Double(i) + 0.5) { by.append(b); if !b { break } } }
        eq(by, [true, true, true, false], "after three in vain FFmpeg's makes them")
        // Gone for long: for 4K it's asked for once more after a while, and after a longer one each time that comes to nothing. Then it's there.
        r = rule(large); var asked: [Int] = [], soft = false
        for i in 1...400 {
            let c = Double(i), there = i > 250
            if !soft, !there { r.failed(.taken, clock: c) }
            if case .renew(let b) = r.next(key: true, at: c, behind: -1, clock: c + 0.1) { soft = !b; if b { asked.append(i) } }
            if soft || there { r.came(byPhone: !soft, clock: c + 0.2) }
        }
        check(large ? asked.count == 6 && asked[3] < 30 && asked[4] - asked[3] > 38 && asked[5] - asked[4] > 78 && asked[5] < 160 || asked.count == 7 && !soft : asked == [1, 2, 3], "gone for long\(large ? " in 4K" : ""): asked for at \(asked), at the end by the \(soft ? "app" : "phone")")
        // No key picture for a long time: FFmpeg's makes what it can, and the phone's is asked again for 4K when there is one.
        r = PictureRule(known: true, large: large); r.begins(at: 0)
        check((1..<60).allSatisfy { r.next(key: false, at: Double($0) / 10, behind: -1, clock: Double($0) / 10) == .skip } && r.next(key: false, at: 6.1, behind: -1, clock: 6.1) == .begin, "without a key picture it begins after six seconds")
        r.soft(); r.came(byPhone: false, clock: 6.2)
        check(r.next(key: false, at: 7, behind: -1, clock: 8) == .make, "and goes on"); r.came(byPhone: false, clock: 8.1)
        let there: PictureRule.Step = r.next(key: true, at: 9, behind: -1, clock: 9)
        check(there == (large ? PictureRule.Step.renew(byPhone: true) : .make), "with FFmpeg's until there's one: \(there)")
        r = rule(large); r.settles(); r.failed(.silent, clock: 1); check(r.next(key: true, at: 2, behind: -1, clock: 2) == .begin, "it stays with what it has")
        // A key picture that's damaged: the last good one stays until the next, if that isn't far.
        func keys(_ at: [Double?], hurt: Set<Int> = []) -> PictureRule { var r = rule(large); for (i, t) in at.enumerated() { r.saw(keyAt: t, whole: !hurt.contains(i)) }; return r }
        r = keys([0, 2, 4], hurt: [2]); check(r.believes && r.waitsOver(still: 0.04, clock: 4), "two seconds apart: one is waited over")
        r.saw(keyAt: 6, whole: false); check(!r.waitsOver(still: 2.04, clock: 6), "but not two")
        for t in [8.0, 10] { r.saw(keyAt: t) }; r.saw(keyAt: 12, whole: false); check(!r.waitsOver(still: 0.04, clock: 12) && r.waitsOver(still: 0.04, clock: 24.5), "and not again so soon")
        r = keys([0, 2, 4], hurt: [2]); check(!r.waitsOver(still: 1.1, clock: 4), "it has been there for long already")
        r = keys([0, 10, 20], hurt: [2]); check(!r.waitsOver(still: 0.04, clock: 20), "ten seconds apart: it's taken as it is")
        r.failed(.picture, clock: 1); check(r.next(key: false, at: 30, behind: -1, clock: 15.9) == .skip && r.next(key: false, at: 31, behind: -1, clock: 16.1) == .begin, "and there it waits for longer")
        // A channel that says it of every one, or of the first
        r = keys([0, 2, 4, 6], hurt: [0, 1, 2, 3]); check(!r.believes && !r.waitsOver(still: 0.04, clock: 6), "all of them are said to be damaged"); r = keys([0], hurt: [0]); check(!r.believes, "the first one")
        // And one where a lot is damaged
        r.sawDamage(); r.saw(keyAt: 2, whole: false); check(r.believes, "others are as well"); for t in [4.0, 6, 8] { r.saw(keyAt: t, whole: false) }; check(!r.believes, "not any more")
        // The stream begins again somewhere else: that says nothing.
        r = keys([50, 52, 0, 2, nil, 4], hurt: [5]); check(r.waitsOver(still: 0.9, clock: 1), "still two seconds apart")
    }
    // Whole pictures in H.264, whether they're marked or not: IDR, I (7 and 2), P (5 and 0), B (6 and 1).
    for (slice, whole) in [([0x65, 0x88, 0x84, 0x26], true), ([0x41, 0x88, 0xBB, 0x02], true), ([0x61, 0xB0, 0x11, 0x22], true), ([0x41, 0x98, 0x23, 0x6C], false), ([0x41, 0xC0, 0x23, 0x6C], false), ([0x01, 0x9C, 0x23, 0x6C], false), ([0x01, 0xA0, 0x23, 0x6C], false)] as [([UInt8], Bool)] {
        for before in [[], [0, 0, 0, 1, 9, 0x10], [0, 0, 1, 9, 0xF0, 0, 0, 1, 0x67, 0x64, 0, 0x0A, 0xAC, 0, 0, 1, 0x68, 0xEB, 0, 0, 1, 6, 5, 0xFF, 7]] as [[UInt8]] {
            let d = before + [0, 0, 1] + slice + [UInt8](repeating: 0x55, count: 20)
            check(d.withUnsafeBufferPointer { WholePicture.h264($0.baseAddress!, count: d.count) } == whole, "a picture that begins with \(slice)")
        }
    }
    check([0x05, 0x65, 0, 0].withUnsafeBufferPointer { !WholePicture.h264($0.baseAddress!, count: 4) } && [0, 0, 1, 0x41].withUnsafeBufferPointer { !WholePicture.h264($0.baseAddress!, count: 4) }, "too short to be a picture")
    check(PictureRule.ahead(bytes: 24_900_000) == 12 && PictureRule.ahead(bytes: 12_400_000) == 16 && PictureRule.ahead(bytes: 1_400_000) == 224 && PictureRule.ahead(bytes: 0) == 240, "so many pictures ahead")

    // How fast it comes in.
    func flow(_ pace: Double, _ rate: Double, parts: Double = 0, secs: Double = 40) -> Flow {
        var f = Flow(), t = 0.0, at = 0.0
        while t < secs { t += 0.05; let to = parts > 0 ? (t / parts).rounded(.down) * parts * pace : t * pace; if to > at { f.came(Int((to - at) * rate / 8), at: to, clock: t); at = to } }
        return f
    }
    let ok = flow(1, 25e6).speeds(clock: 40)!, bad = flow(0.7, 25e6)
    check(abs(ok.needs - 25e6) < 5e5 && abs(ok.comes - 25e6) < 8e5 && !flow(1, 25e6).slow(clock: 40), "a line that's fast enough: \(ok)")
    let told = bad.speeds(clock: 40)!; check(bad.slow(clock: 40) && abs(told.needs - 25e6) < 5e5 && abs(told.comes - 17.5e6) < 8e5, "one that isn't: \(told)")
    check(!flow(1, 25e6, parts: 4).slow(clock: 40) && Flow().speeds(clock: 3) == nil && !flow(0.7, 25e6, secs: 5).slow(clock: 5), "parts of four seconds, and too early to tell")
    var jump = flow(1, 25e6); jump.came(1_000, at: 5, clock: 40.1); check(jump.speeds(clock: 41) == nil, "another place begins anew"); jump.rested(); check(jump.speeds(clock: 60) == nil, "nothing was wanted")
}

// A film that comes in several pieces at a time
do {
    typealias S = Pieces.Span
    var p = Pieces(size: 1_000); eq(p.gaps, [S(from: 0, to: 1_000)], "nothing is there")
    p.add(S(from: 100, to: 200)); p.add(S(from: 400, to: 500)); p.add(S(from: 200, to: 250)); p.add(S(from: 7, to: 7))
    eq(p.done, [S(from: 100, to: 250), S(from: 400, to: 500)], "two that touch are one"); eq(p.gaps, [S(from: 0, to: 100), S(from: 250, to: 400), S(from: 500, to: 1_000)], "what's missing")
    check(p.bytes == 250 && !p.isWhole, "a quarter of it")
    // The next connection takes the first part that nobody is at, and then half of the longest.
    let a = p.next(busy: [S(from: 20, to: 100)], least: 50), b = p.next(busy: [S(from: 0, to: 100), S(from: 250, to: 400), S(from: 500, to: 1_000)], least: 50)
    check(a?.span == S(from: 0, to: 20) && a?.from == nil, "the first that nobody is at: \(String(describing: a))"); check(b?.span == S(from: 750, to: 1_000) && b?.from == 2, "half of the longest: \(String(describing: b))")
    check(p.next(busy: [S(from: 0, to: 100), S(from: 250, to: 400), S(from: 910, to: 1_000)], least: 100)?.span == S(from: 500, to: 910), "that one"); var q = p; q.add(S(from: 0, to: 900))
    check(q.next(busy: [S(from: 900, to: 1_000)], least: 60) == nil && q.next(busy: [], least: 60)?.span == S(from: 900, to: 1_000), "it isn't worth it for a little"); q.add(S(from: 890, to: 1_000)); check(q.isWhole && q.gaps.isEmpty, "all of it")
    check(Pieces().next(busy: [], least: 1) == nil && !Pieces().isWhole, "how large it is isn't known"); eq((try? JSONDecoder().decode(Pieces.self, from: JSONEncoder().encode(p))) ?? Pieces(), p, "written down and read again")
    // Whatever the order in which they come, in the end it's whole, and every byte is counted once.
    var seed: UInt64 = 7; func die(_ n: Int64) -> Int64 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int64((seed >> 33) % UInt64(n)) }
    for _ in 0..<40 {
        var r = Pieces(size: 5_000), map = [Bool](repeating: false, count: 5_000)
        for _ in 0..<60 { let f = die(5_000), t = min(5_000, f + die(400)); r.add(S(from: f, to: t)); for i in f..<t { map[Int(i)] = true } }
        check(r.bytes == Int64(map.filter { $0 }.count) && r.gaps.reduce(0) { $0 + $1.count } == 5_000 - r.bytes, "counted once")
        while let n = r.next(busy: [], least: 1) { r.add(n.span) }; check(r.isWhole && r.done == [S(from: 0, to: 5_000)], "whole")
    }
    for (s, r) in [("bytes 100-199/1000", (100, 1_000)), ("bytes=0-9/10", (0, 10)), ("Bytes 5-6/ 70", (5, 70))] as [(String, (Int64, Int64))] { let g = Pieces.read(s); check(g?.from == r.0 && g?.size == r.1, s) }
    for s in [nil, "", "bytes */1000", "bytes 1-2/*", "bytes 900-/800", "1/2-3"] as [String?] { check(Pieces.read(s) == nil, "\(s ?? "nothing") says nothing") }

    var pace = Pace(); for i in 0...100 { pace.came(100_000, clock: Double(i) / 10) }; let even = pace.speed(over: 5, clock: 10); check(abs(even - 1e6) < 6e4, "a million a second: \(even)")
    check(pace.speed(over: 5, clock: 13) < 5e5 && pace.speed(over: 5, clock: 40) < 1e5 && Pace().speed(over: 5, clock: 3) == 0, "nothing came any more")

    /// A provider that slows down: how long it takes for so much, and how often it was asked. `share`: of what's asked for comes fast.
    func fetch(_ size: Double, fast: Double, slow: Double, share: Double, line: Double = .infinity, wait: Double = 2.5, asks: Bool = true) -> (took: Double, asked: Int) {
        var s = Slowdown(), t = 0.0, got = 0.0, asked = 1, began = 0.0, from = 0.0, pace = Pace(), best = 0.0
        while got < size, t < 20_000 {
            t += 0.5; if t < began { continue }
            let n = min(line, got - from < share * (size - from) ? fast : slow) * 0.5; got += n; pace.came(Int64(n), clock: t)
            if t - began > 3 { best = max(best, pace.speed(over: 4, clock: t)) }
            if asks, s.asksAgain(now: pace.speed(over: 6, clock: t), just: pace.speed(over: 2, clock: t), best: best, age: t - began, brought: Int64(got - from), left: Int64(size - got), clock: t) { asked += 1; began = t + wait; from = got; pace = Pace(); best = 0 }
        }
        return (t, asked)
    }
    let slows = fetch(2e9, fast: 1.2e7, slow: 1.2e6, share: 0.2), was = fetch(2e9, fast: 1.2e7, slow: 1.2e6, share: 0.2, asks: false)
    print("  a film of 2 GB, a fifth of it fast: \(slows), without asking again: \(was)"); check(slows.took < was.took / 4 && slows.asked < 30, "it's asked for again: \(slows)")
    let steady = fetch(1e9, fast: 5e6, slow: 5e6, share: 1); check(steady.asked == 1, "as fast as ever: \(steady)")
    // One that lets nobody in again for minutes: that's not worth it, and it isn't tried again and again.
    let strict = fetch(2e9, fast: 1.2e7, slow: 5e6, share: 0.05, wait: 90), left = fetch(2e9, fast: 1.2e7, slow: 5e6, share: 0.05, asks: false)
    print("  one that lets nobody in for a minute and a half: \(strict), without asking again: \(left)"); check(strict.asked <= 4 && strict.took < left.took + 200, "it isn't asked again and again: \(strict)")

    eq([1, 2, 2, 3, 3, 4, 5, 8, 0, 100].enumerated().map { Lanes.count(allowed: $0.element, others: [0, 0, 1, 0, 2, 0, 0, 1, 0, 0][$0.offset]) }, [1, 2, 1, 2, 1, 3, 4, 4, 1, 4], "how many at a time")
    eq([Lanes.left(9_000_000, at: 1_000_000), Lanes.left(600_000_000, at: 10_000_000), Lanes.left(6_100_000_000, at: 1_000_000), Lanes.left(5, at: 0)], ["less than a minute left", "1 min left", "1 h 42 min left", nil], "how long it still takes")
    eq([950, 480_000, 994_000, 1_240_000, 9_800_000, 24_600_000].map { Lanes.speed($0) }, ["1 KB/s", "480 KB/s", "994 KB/s", "1.2 MB/s", "9.8 MB/s", "25 MB/s"], "how fast")
}

// Loud and quiet channels, equally loud
do {
    struct Dice { var state: UInt64; mutating func next() -> Double { state &+= 0x9E37_79B9_7F4A_7C15; var z = state; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992 } }
    /// Something like speech: noise in syllables, with a pause now and then.
    func speech(_ seconds: Double, _ loudness: Double, seed: UInt64 = 1) -> [Float] {
        var d = Dice(state: seed), low = 0.0, out: [Float] = []
        let n = Int(seconds * 48_000); out.reserveCapacity(2 * n)
        for i in 0..<n {
            let t = Double(i) / 48_000, noise = d.next() + d.next() + d.next() - 1.5
            low += (2 * noise - low) * 0.15
            let syllable = 0.35 + 0.65 * abs(sin(2 * Double.pi * 2.2 * t)), pause = t.truncatingRemainder(dividingBy: 5) > 4.4 ? 0.01 : 1.0
            let v = Float(low * syllable * pause * loudness); out.append(v); out.append(v)
        }
        return out
    }
    func lufs(_ a: ArraySlice<Float>) -> Double { var m = Evener(); let b = Array(a); b.withUnsafeBufferPointer { p in var i = 0; while i + 240 <= b.count / 2 { _ = m.listen(p.baseAddress! + 2 * i, frames: 240); i += 240 } }; return m.loudness }
    func through(_ a: [Float], _ line: inout SoundLine) -> [Float] {
        var out: [Float] = []; out.reserveCapacity(a.count)
        a.withUnsafeBufferPointer { p in var i = 0; while i < a.count / 2 { let n = min(1024, a.count / 2 - i); for s in line.add(p.baseAddress! + 2 * i, count: n, at: Double(i) / 48_000) { out += s.samples }; i += n } }
        for s in line.finish() { out += s.samples }
        return out
    }
    let tone = (0..<(48_000 * 8)).map { Float(sin(2 * Double.pi * 997 * Double($0 / 2) / 48_000) * 0.1) }
    let said = lufs(tone[...]); check(abs(said + 20) < 0.1, "a tone of -20 dB on both sides is -20 LUFS (\(said))")
    for loudness in [0.05, 0.12, 0.3, 0.8, 1.6] {
        let a = speech(25, loudness); var line = SoundLine(); line.even(true)
        let out = through(a, &line), before = lufs(a[(2 * 48_000 * 8)...]), after = lufs(out[(2 * 48_000 * 12)...])
        let wanted = before + min(Evener.most, max(Evener.least, Evener.target - before)), top = out.map { abs($0) }.max() ?? 9
        check(out.count == a.count && abs(after - wanted) < 1.5 && top <= 1, String(format: "speech at %.1f LUFS comes out at %.1f, at most %.2f", before, after, top))
        if loudness == 0.8 {
            // On again: right at once. After a skip: as before.
            let known = line.evened; check(known != nil, "that's worth remembering")
            var again = SoundLine(); again.even(true, remembered: known); let first = lufs(through(speech(3, loudness, seed: 7), &again)[...]); check(abs(first - Evener.target) < 2, String(format: "the same channel again begins at %.1f", first))
            line.reset(); check(line.evens, "a skip leaves it on"); let skipped = lufs(through(speech(3, loudness, seed: 8), &line)[...]); check(abs(skipped - Evener.target) < 2, String(format: "after a skip it's at %.1f", skipped))
        }
    }
    var line = SoundLine(); line.even(true)
    let out = through(speech(15, 0.12) + speech(12, 1.2, seed: 5) + speech(30, 0.12, seed: 6), &line)
    func at(_ from: Double, _ to: Double) -> Double { lufs(out[(2 * Int(from * 48_000))..<(2 * Int(to * 48_000))]) }
    let film = at(8, 15), advert = at(17, 27), after = at(45, 57)
    check(abs(film - advert) < 3 && abs(film - after) < 2, String(format: "a film %.1f, a loud advert %.1f, the film again %.1f", film, advert, after))
    // Off: every sample as it was. Turned on and off in the middle: no corner that a tone hasn't.
    var plain = SoundLine(); let quiet = speech(4, 0.2), same = through(quiet, &plain); check(zip(quiet, same).dropFirst(400).dropLast(400).allSatisfy { $0 == $1 }, "without it nothing is changed")
    var third = SoundLine(), joined: [Float] = []; let hum = (0..<(48_000 * 24)).map { Float(sin(2 * Double.pi * 300 * Double($0 / 2) / 48_000) * 0.02) }
    hum.withUnsafeBufferPointer { p in for k in 0..<(hum.count / 2048) { if k == 200 { third.even(true) }; if k == 480 { third.even(false) }; for s in third.add(p.baseAddress! + 2048 * k, count: 1024, at: Double(k * 1024) / 48_000) { joined += s.samples } } }
    var corner: Float = 0, most: Float = 0; var i = 800; while i + 4 < joined.count { corner = max(corner, abs(joined[i] - 2 * joined[i + 2] + joined[i + 4])); most = max(most, abs(joined[i])); i += 2 }
    let step = 2 * Double.pi * 300 / 48_000, own = Double(most) * step * step; check(Double(corner) < own + 0.0006 && most > 0.04, "turning it on and off can't be heard: \(corner), the tone's own is \(own)")
}

// What is being played, in words
eq(Details.picture(width: 1920, height: 1080, interlaced: false, perSecond: 49.98, codec: "h264"), "1920 × 1080, 50 pictures a second, H.264", "a picture in words")
eq(Details.picture(width: 720, height: 576, interlaced: true, perSecond: 25, codec: "mpeg2video"), "720 × 576 interlaced, 25 pictures a second, MPEG-2", "an old one")
eq(Details.picture(width: 0, height: 0, interlaced: false, perSecond: 0, codec: ""), "", "none")
eq(Details.sound(codec: "ac3", channels: 6, hz: 48_000), "Dolby Digital 5.1, 48 kHz", "sound in words")
eq(Details.sound(codec: "aac", channels: 2, hz: 44_100), "AAC stereo, 44.1 kHz", "and stereo")
eq(Details.megabits(bytes: 5_000_000, seconds: 8), "5.0 Mbit/s", "how fast"); eq(Details.megabits(bytes: 25_000_000, seconds: 8), "25 Mbit/s", "and faster")
check(Details.megabits(bytes: 1, seconds: 0) == "" && Details.evened(1) == "as it is" && Details.evened(1.6) == "4 dB louder" && Details.evened(0.5) == "6 dB quieter" && Details.evened(0) == "as it is", "louder and quieter")
check(Details.tooSlow(comes: 14.2e6, needs: 26.4e6) == "14 of the 26 Mbit/s it needs" && Details.tooSlow(comes: 2.06e6, needs: 4.4e6) == "2.1 of the 4.4 Mbit/s it needs" && Details.tooSlow(comes: 1, needs: 0) == "", "how much too slow")
check(Details.damaged(sound: 0, pictures: 0) == "" && Details.damaged(sound: 1, pictures: 0) == "1 piece of sound" && Details.damaged(sound: 12, pictures: 1) == "12 pieces of sound, 1 picture", "what came damaged")
check(Details.sentAs("mov,mp4,m4a,3gp,3g2,mj2") == "MP4" && Details.sentAs("matroska,webm") == "MKV" && Details.sentAs("hls") == "HLS, in short parts" && Details.sentAs("mpegts") == "MPEG-TS" && Details.sentAs("avi") == "AVI" && Details.sentAs("") == "", "how it's packed")

// Words and lips
do {
    var s = AppSettings(); s.moveLips(nil, by: 150); s.moveLips("p|live|7", by: -50)
    check(s.lips(of: "p|live|7") == 100 && s.lips(of: "x") == 150, "for one and for everything")
    check((try? JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))) == s, "kept"); check((try? JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))) == AppSettings(), "older settings open")
    s.moveLips("p|live|7", by: 50); check(s.lipsOf.isEmpty, "nothing isn't kept"); s.moveLips(nil, by: 99_999); eq(s.lips, 3_000, "at most three seconds")
    for i in 0..<400 { s.moveLips("c\(i)", by: 50) }; check(s.lipsOf.count == 300 && s.lipsOf["c399"] == 50, "not more than a few hundred")
    eq(MediaRef(playlistId: "p", kind: .catchup, id: "7|2026-01-01:20-00|60").soundKey(parent: ""), "p|live|7", "a recording is like its channel")
    eq(MediaRef(playlistId: "p", kind: .episode, id: "9").soundKey(parent: "p|series|3"), "p|series|3", "episodes are like each other"); eq(MediaRef(playlistId: "p", kind: .movie, id: "9").soundKey(parent: ""), "p|movie|9", "a film")
    check(AppSettings.lipsText(150) == "150 ms later" && AppSettings.lipsText(-50) == "50 ms sooner" && AppSettings.lipsText(0) == "as it comes", "in words")
}

// Languages: what the sound was put to, and which subtitles are on
do {
    for (code, short) in [("eng", "en"), ("en-GB", "en"), ("EN", "en"), ("gre", "el"), ("ell", "el"), ("ger", "de"), ("deu", "de"), ("fre", "fr"), ("und", ""), ("", ""), ("mul", ""), ("qqx", "qqx"), ("english", ""), ("pt_BR", "pt"), ("chi", "zh"), ("-", "")] {
        eq(Languages.short(code), short, "the language \(code)")
    }
    check(Languages.name("el") == "Greek" && Languages.name("en") == "English" && Languages.name("qqx").count == 3, "in words: \(Languages.name("el")), \(Languages.name("qqx"))")
    var s = AppSettings(); s.soundIn = "el"; s.words = .largest; s.wordsBoxed = true
    s.setSubtitles("p|series|3", SubtitleChoice(language: "en", name: "SDH | loud")); s.setSubtitles("p|movie|9", SubtitleChoice())
    check((try? JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))) == s, "languages are kept")
    check(s.subtitles(of: "p|series|3") == SubtitleChoice(language: "en", name: "SDH | loud") && s.subtitles(of: "p|movie|9") == SubtitleChoice() && s.subtitles(of: "x") == nil, "which are on for what")
    s.setSubtitles("p|movie|9", nil); check(s.subtitles(of: "p|movie|9") == nil, "off again"); for i in 0..<400 { s.setSubtitles("c\(i)", SubtitleChoice(language: "en")) }; check(s.subtitlesOf.count == 300 && s.subtitlesOf["c399"] != nil, "for not more than a few hundred")
    let all = [(id: 2, language: "en", name: ""), (id: 3, language: "en", name: "SDH"), (id: 4, language: "el", name: "")]
    eq(SubtitleChoice(language: "en", name: "SDH").best(of: all), 3, "the same ones"); eq(SubtitleChoice(language: "en", name: "Forced").best(of: all), 2, "others in that language")
    eq(SubtitleChoice(language: "fr").best(of: all), nil, "none in that language"); eq(SubtitleChoice().best(of: all), nil, "nobody said which"); eq(SubtitleChoice().best(of: [all[0]]), 2, "the only ones there are"); eq(SubtitleChoice(name: "English").best(of: [(id: 7, language: "", name: "Greek"), (id: 8, language: "", name: "English")]), 8, "by their name")
    eq(WordSize.allCases.map(\.label), ["Small", "Normal", "Large", "Very large"], "how large")
}

// A guide that is an hour off
do {
    let hour = 3_600_000, now = 1_766_840_400_000, file = tmp.appendingPathComponent("shifted.guide"), w = try! GuideWriter(file)
    let c = w.channel("a")
    for k in -3..<6 { Array("Hour \(k)".utf8).withUnsafeBufferPointer { w.add(c, from: now + k * hour, to: now + (k + 1) * hour, title: $0, words: UnsafeBufferPointer(rebasing: $0[0..<0])) } }
    try! w.finish(madeAt: now, key: 1, warning: "")
    for minutes in [0, 60, -90, 720] {
        let by = minutes * 60_000, g = EpgData(file, shift: by)!, n = g.number("a")!, l = g.list(n)
        check(g.until == now + 6 * hour + by && l.map(\.start) == (-3..<6).map { now + $0 * hour + by } && l.map(\.stop) == (-2..<7).map { now + $0 * hour + by }, "a guide moved by \(minutes) minutes")
        check(g.nowNext(n, now: now + 2 * hour + by + 1).0?.title == "Hour 2" && g.span(n)?.from == now - 3 * hour + by, "what's on in it")
        var known: [Int32: Bool] = [:]; let found = g.find(n, from: now + by, to: now + 9 * hour + by, known: &known) { $0 == "Hour 2" }
        check(found.map(\.start) == [now + 2 * hour + by], "found in it")
    }
    let p = Programme(channelId: "a", start: now, stop: now + hour, title: "News", hasArchive: true, serverStart: "2026-12-31:23-30")
    eq(p.moved(90).serverStart, "2027-01-01:01-00", "the provider's own clock goes with it"); check(p.moved(0) == p && p.moved(-60).start == now - hour && p.moved(-60).stop == now, "and the times")
    // Playlists that were saved before there was such a thing.
    let old = #"{"id":"p","name":"TV","type":"xtream","source":"http://a","username":"u","password":"p","epgUrl":"","addedAt":1,"expiresAt":0,"advertisedEpgUrl":""}"#
    let read = try? JSONDecoder().decode(Playlist.self, from: Data(old.utf8)); check(read?.guideShift == 0, "an old playlist opens")
    var moved = read!; moved.guideMinutes = -30; check((try? JSONDecoder().decode(Playlist.self, from: JSONEncoder().encode(moved)))?.guideShift == -30, "and keeps what it's moved by")
}

// Favourite channels are put in another order; the film and the other playlist's channel between them stay where they are
do {
    func f(_ p: String, _ k: ContentKind, _ id: String) -> Favourite { Favourite(ref: MediaRef(playlistId: p, kind: k, id: id), title: id) }
    let mixed = [f("p", .live, "a"), f("p", .movie, "m"), f("p", .live, "b"), f("q", .live, "a"), f("p", .live, "c")], key = { (id: String) in "p|\(ContentKind.live.rawValue)|\(id)" }
    check(mixed.inOrder([key("c"), key("a"), key("b")]).map(\.title) == ["c", "m", "a", "a", "b"], "favourites in their own order")
    check(mixed.inOrder([key("b"), key("x"), key("a"), key("b")]).map(\.title) == ["b", "m", "a", "a", "c"], "one that's gone, and one twice")
    check(mixed.inOrder([]) == mixed, "nothing changes nothing")
}

// Pictures in HEVC taken apart, for the phone's own decoder
do {
    func bytes(_ h: String) -> [UInt8] { stride(from: 0, to: h.count, by: 2).map { i in UInt8(h.dropFirst(i).prefix(2), radix: 16)! } }
    let vps = bytes("40010c01ffff01600000030090000003000003003f959409"), sps = bytes("42010101600000030090000003000003003fa005020171f2e595952930bc05a02000000300200000030321"), pps = bytes("4401c073c189")
    let s = Hevc.Shape(sps); check(s?.width == 640 && s?.height == 360 && s?.bits == 8 && s?.chroma == 1 && s?.waiting == 2 && s?.number == 0, "a small one: \(String(describing: s))")
    let k = Hevc.Shape(bytes("420101022000000300900000030000030096a001e020021c4d965654a4c2f016a122012080000003008000000c84")); check(k?.width == 3840 && k?.height == 2160 && k?.bits == 10 && k?.waiting == 2, "one in 4K with ten bits: \(String(describing: k))")
    let c = Hevc.Shape(bytes("420101016000000300900000030000030078a003c0801107cb96e92930bc05a02000000300200000030321")); check(c?.width == 1920 && c?.height == 1080 && c?.waiting == 0, "one with a border that isn't shown: \(String(describing: c))")
    let e = Hevc.Shape(bytes("42010101600000030090000003000003005da00280802d1f5965664a4c2f016808000003000800000300c840")); check(e?.width == 1280 && e?.height == 718, "an odd height: \(String(describing: e))")
    for n in 0..<sps.count - 1 { _ = Hevc.Shape(Array(sps.prefix(n))) }
    check(Hevc.Shape(Array(sps.prefix(14))) == nil && Hevc.Shape([]) == nil && Hevc.Shape(vps) != s, "half of one says nothing")

    // The way they come in a channel, and in a film
    let start: [UInt8] = [0, 0, 0, 1], short: [UInt8] = [0, 0, 1]
    let key: [UInt8] = [0x2A, 0x01, 0xAC, 5, 6, 0, 0, 3, 1, 9], more: [UInt8] = [0x2A, 0x01, 0x20, 7, 7], leaning: [UInt8] = [0x12, 0x01, 0xD0, 1, 2, 3], spare: [UInt8] = [0x00, 0x01, 0xE0, 4, 4], aud: [UInt8] = [0x46, 0x01, 0x50], note: [UInt8] = [0x4E, 0x01, 5, 5, 5, 0x80]
    let layer: [UInt8] = [0x2A, 0x09, 0xAC, 5, 5], over: [UInt8] = [0x48, 0x01, 0x80]
    var first: [UInt8] = []
    for p in [aud, vps, sps, pps] { first += start; first += p }
    for p in [note, key, layer, more] { first += short; first += p }
    first += [0, 0, 0]
    let parts = first.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, first.count, lengthSize: 0) }
    eq(parts.map { Array(first[$0]) }, [aud, vps, sps, pps, note, key, layer, more], "its parts")
    var l = first.withUnsafeBufferPointer { Hevc.look($0.baseAddress!, parts) }
    check(l.isKey && l.begins && !l.isAside && !l.isSpare && l.kind == 21 && l.parts.map { Array(first[$0]) } == [key, more] && l.size == key.count + more.count + 8 && l.sets.count == 3 && !l.fresh && !l.isCut, "a key picture: \(l)")
    func what(_ a: [[UInt8]]) -> Hevc.Look { let d = a.flatMap { start + $0 }; return d.withUnsafeBufferPointer { Hevc.look($0.baseAddress!, Hevc.parts($0.baseAddress!, d.count, lengthSize: 0)) } }
    l = what([aud, leaning]); check(l.isAside && !l.isKey && !l.isSpare && l.begins, "one that leans on what was before")
    l = what([spare]); check(l.isSpare && !l.isAside && !l.isKey, "one that no other needs")
    l = what([more]); check(!l.begins && l.isKey, "its beginning is missing")
    l = what([over, key]); check(l.fresh && l.isKey && l.isCut && !l.ends, "after an end")
    l = what([key, over]); check(!l.fresh && l.ends && !l.isCut, "before an end")
    l = what([[0x20, 0x01, 0xAC, 5, 6]]); check(l.isKey && l.isCut, "where two pieces were put together")
    check(what([aud, note]).kind == 63 && what([]).parts.isEmpty, "no picture at all")
    func long(_ a: [[UInt8]], _ n: Int) -> [UInt8] {
        var out: [UInt8] = []
        for p in a { for i in (0..<n).reversed() { out.append(UInt8(p.count >> (i * 8) & 255)) }; out += p }
        return out
    }
    for n in [1, 2, 4] {
        let d = long([aud, key, more], n), r = d.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, d.count, lengthSize: n) }
        eq(r.map { Array(d[$0]) }, [aud, key, more], "with \(n) bytes of length")
        let cut = Array(d.dropLast(2)); eq(cut.withUnsafeBufferPointer { Hevc.parts($0.baseAddress!, cut.count, lengthSize: n) }.count, 2, "a part that isn't all there is left out")
    }

    // What describes them
    var sets = Hevc.Sets(); check(!sets.isComplete && sets.shape == nil, "nothing yet")
    check(sets.take(vps) && sets.take(sps) && !sets.isComplete && sets.take(pps) && sets.isComplete, "all three"); check(!sets.take(pps) && !sets.take(vps), "the same again is nothing new")
    eq(sets.inOrder, [vps, sps, pps], "in their order"); eq(sets.shape?.width, 640, "and what they say")
    let second = bytes("44014073c189"); check(sets.take(second) && sets.inOrder == [vps, sps, pps, second], "a second one of a kind")
    check(sets.take(bytes("4401c073c18a")) && sets.inOrder.count == 4, "one takes another's place"); check(!sets.take(key) && !sets.take([]) && !sets.take([0x42, 1, 1]), "these aren't any")
    let whole = Hevc.Sets.from([vps, sps, pps].flatMap { start + $0 }); check(whole.lengthSize == 0 && whole.sets.inOrder == [vps, sps, pps], "at a channel's beginning")
    var box = [UInt8](repeating: 0, count: 23); box[0] = 1; box[21] = 0x0F; box[22] = 3
    for p in [vps, sps, pps] { let head: [UInt8] = [p[0] >> 1, 0, 1, UInt8(p.count >> 8), UInt8(p.count & 255)]; box += head + p }
    let film = Hevc.Sets.from(box); check(film.lengthSize == 4 && film.sets == whole.sets, "at a film's")
    for n in 0..<box.count { _ = Hevc.Sets.from(Array(box.prefix(n))) }
    check(!Hevc.Sets.from(Array(box.prefix(90))).sets.isComplete && Hevc.Sets.from([]).lengthSize == 0, "one that's cut off")
    // The light: the notes of two films in HDR, and nothing where there's nothing
    var light = Hevc.Light(); check(light.isEmpty, "nothing said")
    light.read(bytes("4e01900403e8019080")); light.read(bytes("4e01891833c286c41d4c0bb884d03e803d13404200989680000003003280"))
    check(light.level == [3, 0xE8, 1, 0x90] && light.screen == bytes("33c286c41d4c0bb884d03e803d1340420098968000000032") && light.curve == nil, "how bright it gets: \(light)")
    light = .init(); light.read(bytes("4e0193011280")); check(light.curve == 18 && !light.isEmpty, "in HLG after all")
    let story = [UInt8](repeating: 0xFF, count: 9) + [9] + [UInt8](repeating: 0x41, count: 9 * 255 + 9)
    light = .init(); light.read([0x4E, 1, 5] + story + [0x93, 1, 16, 0x80]); check(light.curve == 16, "after a long story: \(light)")
    light = .init(); for n in 0..<12 { light.read(Array(bytes("4e0193011280").prefix(n))); light.read(Array(bytes("4e01900403e8019080").prefix(n))) }; light.read([0x4E, 1, 255, 255]); check(light.level != nil, "halves of them do no harm")
    l = what([note, key]); check(l.notes.count == 1, "notes that come with a picture")
    // Noise is taken apart without harm
    var noise = SystemRandomNumberGenerator()
    for _ in 0..<300 {
        let some: [UInt8] = [0, 0, 0, 1, 3, 0x42, 0x40, 0x44]
        var d: [UInt8] = []
        for _ in 0..<Int.random(in: 0...200, using: &noise) { d.append(Int.random(in: 0...8, using: &noise) == 0 ? UInt8.random(in: 0...255, using: &noise) : some.randomElement(using: &noise)!) }
        for n in [0, 1, 2, 4] {
            d.withUnsafeBufferPointer { b in
                guard let p = b.baseAddress else { return }
                let r = Hevc.parts(p, d.count, lengthSize: n), inside = r.allSatisfy { $0.lowerBound >= 0 && $0.upperBound <= d.count && $0.count > 2 }
                check(inside, "parts of noise"); _ = Hevc.look(p, r)
                for x in r { var s = Hevc.Sets(), l = Hevc.Light(); s.take(Array(d[x])); _ = s.shape; l.read(Array(d[x])) }
            }
        }
        _ = Hevc.Sets.from(d)
    }

    // A part is missing now and then, or it only says so
    var seldom = Rumour(), always = Rumour(), stops = Rumour()
    check((0..<900).allSatisfy { seldom.holds($0 % 7 == 0) == ($0 % 7 == 0) } && !seldom.holds(false), "one that's missing now and then")
    let believed = (0..<900).filter { _ in always.holds(true) }.count; check(believed < 25, "a channel that says so of every picture is believed \(believed) times")
    for _ in 0..<100 { _ = stops.holds(true) }; for _ in 0..<60 { _ = stops.holds(false) }; check(stops.holds(true), "when that's over it's believed again")

    // They're made in another order than they're shown in
    var o = Order<Int>(), shown: [Int] = []
    for (i, at) in [0, 4, 2, 1, 3, 8, 6, 5, 7].enumerated() { shown += o.add(i, at: Double(at), waiting: 2).map { Int($0.at) } }
    eq(shown, [0, 1, 2, 3, 4, 5, 6], "in the order they're shown in"); eq(o.rest().map { Int($0.at) }, [7, 8], "and the last of them"); eq(o.count, 0, "then there's none left")
    // A channel says that none has to wait, and two have to
    var wrong = Order<Int>(), seen: [Int] = [], late = 0
    for g in 0..<20 { for at in [0, 4, 2, 1, 3] { for x in wrong.add(0, at: Double(g * 5 + at), waiting: 0) { if Int(x.at) < seen.last ?? -1 { late += 1 }; seen.append(Int(x.at)) } } }
    check((2...3).contains(wrong.more) && late < 3 && Set(seen).count > 95, "a channel that says the wrong order is put right: \(late) too late, \(wrong.more) more have to wait")
    let n = wrong.more; wrong.begin(); check(wrong.count == 0 && wrong.more == n && wrong.add(1, at: -5, waiting: 0).isEmpty && wrong.more == n, "and that's remembered")
    var plain = Order<Int>(); check((0..<5).allSatisfy { plain.add($0, at: Double($0), waiting: 0).map(\.what) == [$0] }, "nothing waits where nothing has to")
}

// The same channel with other kinds of picture
do {
    var n = 0
    func ch(_ name: String, _ group: String = "UK| SPORT") -> Channel { n += 1; return Channel(ref: MediaRef(playlistId: "p", kind: .live, id: "\(n)"), name: name, group: group) }
    let uhd = ch("UK| SPORT ONE MAIN EVENT ᵁᴴᴰ ³⁸⁴⁰ᴾ"), sd = ch("UK: Sport One Main Event SD"), other = ch("UK| SPORT ONE NEWS FHD"), raw = ch("UK| SPORT ONE MAIN EVENT FHD ᴿᴬᵂ"), full = ch("SPORT ONE MAIN EVENT FHD"), hd = ch("GB - SPORT ONE MAIN EVENT HD"),
        backup = ch("UK| SPORT ONE MAIN EVENT HD (BACKUP)"), german = ch("DE| SPORT ONE MAIN EVENT FHD", "DE| SPORT"), hevc = ch("UK| 𝗦𝗣𝗢𝗥𝗧 𝗢𝗡𝗘 𝗠𝗔𝗜𝗡 𝗘𝗩𝗘𝗡𝗧 HEVC"), title = ch("##### SPORT ONE MAIN EVENT #####"), plus = ch("UK| SPORT ONE MAIN EVENT +1 HD"), twin = ch("UK| SPORT ONE MAIN EVENT HD", "VIP| UK SPORT")
    let all = [uhd, sd, other, raw, full, hd, backup, german, hevc, title, plus, twin], v = Versions.of(hd, in: all)
    eq(v.map(\.called), ["4K", "Full HD RAW", "Full HD", "HD, Sport", "HD, backup", "HD, VIP UK Sport", "HEVC", "SD"], "the versions of a channel, the best first"); check(!v.contains { [other, german, title, plus].contains($0.channel) }, "without those of another country, or another channel")
    for c in [uhd, sd, full, hevc] { check(Versions.of(c, in: all).map(\.id) == v.map(\.id), "the same from each of them") }
    check(Versions.of(other, in: all).isEmpty && Versions.of(title, in: all).isEmpty && Versions.of(german, in: all).isEmpty && Versions.of(plus, in: all).isEmpty, "one that's there once")
    // What the line can carry
    eq(Versions.lighter(than: uhd, comes: 14e6, in: v)?.called, "Full HD", "14 of the 26 it needs"); eq(Versions.lighter(than: uhd, comes: 7e6, in: v)?.channel.name, hd.name, "7 of them"); eq(Versions.lighter(than: uhd, comes: 1e6, in: v)?.called, "SD", "next to nothing")
    eq(Versions.lighter(than: uhd, comes: 40e6, in: v)?.called, "Full HD RAW", "more than enough"); check(Versions.lighter(than: sd, comes: 1e6, in: v) == nil, "nothing is lighter than SD")
    let bare = ch("UK| LONE STAR"), small = ch("UK| LONE STAR HD"), pair = Versions.of(bare, in: [bare, small]); eq(pair.map(\.called), ["Normal", "HD"], "one that doesn't say")
    check(Versions.lighter(than: bare, comes: 12e6, lines: 2160, in: pair)?.channel == small && Versions.lighter(than: bare, lines: 576, in: pair) == nil, "then the picture itself does")
    eq(Versions.instead(of: sd, in: v)?.called, "HEVC", "for one that doesn't play"); eq(Versions.instead(of: hd, in: v)?.called, "HEVC", "a lighter one first"); check(Versions.instead(of: other, in: []) == nil, "or none")
    let light = ch("UK| LONE STAR FHD HEVC"), four = [ch("UK| LONE STAR 4K"), small, light, ch("UK| LONE STAR SD")]; eq(Versions.lighter(than: four[0], comes: 6e6, in: Versions.of(four[0], in: four))?.called, "Full HD HEVC", "a better picture that takes less")
    // Where nobody says whose it is
    let a = ch("KANAL 5 HD", "Sport"), b = ch("SE| KANAL 5 FHD", "SE| X"), d = ch("DK| KANAL 5 HD", "DK| X")
    eq(Versions.of(a, in: [a, b]).count, 2, "with only one to choose from"); eq(Versions.of(a, in: [a, b, d]).count, 0, "but not with two"); eq(Versions.of(b, in: [a, b, d]).count, 0, "nor from the other side")
    let gr = ch("GR| ΑΝΤΕΝΝΑ HD", "GR| Κανάλια"), gr2 = ch("GR| ΑΝΤΕΝΝΑ ᶠᴴᴰ", "GR| Κανάλια"); eq(Versions.of(gr, in: [gr, gr2, a]).map(\.called), ["Full HD", "HD"], "in Greek")
    let glued = ch("DE| SPORT1 HD", "DE| X"), apart = ch("DE| SPORT 1 FHD", "DE| X"); eq(Versions.of(glued, in: [glued, apart]).count, 2, "SPORT1 is SPORT 1"); eq(Versions.of(apart, in: [glued, apart]).count, 2, "and the other way round")
    // A very large list
    let many = (0..<60_000).map { i in Channel(ref: MediaRef(playlistId: "p", kind: .live, id: "m\(i)"), name: "UK| SPORT CHANNEL \(i / 3) " + ["ᵁᴴᴰ", "FHD", "HD"][i % 3], group: "UK| SPORT") }, t = Date(), got = Versions.of(many[30_001], in: many), took = Date().timeIntervalSince(t)
    eq(got.map(\.called), ["4K", "Full HD", "HD"], "among sixty thousand"); print("versions among 60,000: \(Int(took * 1000)) ms"); check(took < 3, "soon enough")
}

// The same film with other kinds of picture
do {
    var n = 0
    func film(_ name: String, _ group: String = "EN | ACTION", _ year: String = "") -> Movie { n += 1; return Movie(ref: MediaRef(playlistId: "p", kind: .movie, id: "\(n)"), name: name, group: group, year: year) }
    let plain = film("Dune (2021)"), uhd = film("4K - Dune (2021)", "VIP 4K MOVIES"), again = film("Dune (2021)", "EN | LATEST"), full = film("EN - Dune (2021) FHD", "VOD | EN - SCI-FI"), german = film("DE - Dune (2021) FHD", "VOD | DE - ACTION"), old = film("Dune (1984) 4K"), part = film("Dune: Part Two (2024) 4K"), off = film("Dune 4K (2020)", "VOD | UK - NEW"), none = film("Dune 4K")
    let all = [plain, uhd, again, full, german, old, part, off, none], v = Versions.of(plain, in: all)
    eq(v.map(\.called), ["4K", "Full HD", "Normal"], "the kinds of picture of a film"); eq(v.map(\.movie.id), [uhd.id, full.id, plain.id], "one of each, and the one that was asked for")
    eq(Versions.of(again, in: all).map(\.movie.id), [uhd.id, full.id, again.id], "from another of its places too"); eq(Versions.of(off, in: all).first?.movie.id, off.id, "its own 4K")
    check(Versions.of(german, in: all).isEmpty && Versions.of(old, in: all).isEmpty && Versions.of(part, in: all).isEmpty && Versions.of(none, in: all).isEmpty, "not in another language, not another film")
    let said = MediaExtras(genre: "Drama", cast: "Ava", director: "Lena", runtime: "2h", country: "IE", ageRating: "12", released: "2025", backdrop: "http://p/w", trailer: "x")
    var some = MediaExtras(); some.runtime = "2h 1m"; var both = said; both.runtime = "2h 1m"; check(MediaExtras().or(said) == said && said.or(MediaExtras()) == said && some.or(said) == both, "what one of them doesn't say, the other does")
    for (g, t) in [("VOD | DE - ACTION", "DE"), ("EN | ACTION", "EN"), ("UK| NEW", "EN"), ("FILMS NL 4K", "NL"), ("4K MOVIES", ""), ("VIP 4K MOVIES", ""), ("Movies in English", ""), ("AR | FILMS", "AR")] { eq(Names.tongue(g), t, "the language of \(g)") }
}

// Downloads the way they're shown: a series' episodes together, in their order
do {
    func film(_ id: Int, _ there: Bool = true) -> DownloadRecord { DownloadRecord(ref: MediaRef(playlistId: "p", kind: .movie, id: "\(id)"), title: "Film \(id)", image: "f\(id)", fileName: there ? "f" : "", bytes: 10, addedAt: 1000) }
    func part(_ s: String, _ season: Int, _ n: Int, _ there: Bool = true, says: String? = nil) -> DownloadRecord {
        DownloadRecord(ref: MediaRef(playlistId: "p", kind: .episode, id: "\(s)\(season)\(n)"), title: "E\(n)", subtitle: says ?? "\(s), S\(season) E\(n)", image: "still", parentId: "p|series|\(s)", poster: n == 2 ? "poster" : nil, fileName: there ? "f" : "", bytes: 100, addedAt: 1000)
    }
    let p = Kept.place(part("Harbour, South", 2, 13)), old = Kept.place(part("x", 1, 4, says: "Cold Water  ·  S1 E4"))
    check(p?.series == "Harbour, South" && p?.season == 2 && p?.number == 13 && old?.series == "Cold Water" && old?.season == 1 && old?.number == 4, "which episode it is")
    check(Kept.place(film(1)) == nil && Kept.place(part("x", 1, 1, says: "The Show")) == nil && Kept.place(part("x", 1, 1, says: "The Show, Sx E1")) == nil, "and where nothing says so")
    let all = [film(9, false), part("Relay", 2, 1, false), part("Tide", 1, 1), film(8), part("Relay", 1, 10), part("Relay", 1, 2), part("Relay", 1, 1), film(7)], l = Kept.lines(all)
    eq(l.map(\.series), ["", "Relay", "", "", ""], "a series is one line, where the newest of its episodes is"); eq(l.map(\.id), ["p|movie|9", "p|series|Relay", "p|episode|Tide11", "p|movie|8", "p|movie|7"], "films and a single episode are lines of their own")
    eq(l[1].records.map(\.title), ["E1", "E2", "E10", "E1"], "its episodes follow one another"); check(l[1].bytes == 300 && l[1].poster == "poster" && l[2].poster == "still", "how much of it is there, and its poster")
    eq(Kept.episodes(of: "p|series|Relay", in: all).map { Kept.place($0)!.number }, [1, 2, 10], "what can be watched without internet"); check(Kept.episodes(of: "", in: all).isEmpty && Kept.lines([]).isEmpty, "nothing of nothing")
    // Two that don't say which one they are: the older one first, after the others
    let odd = [part("A", 1, 7, says: "Something"), part("A", 1, 8, says: "Something"), part("A", 3, 1)]
    eq(Kept.lines(odd)[0].records.map(\.title), ["E1", "E8", "E7"], "those that don't say come last"); eq(Kept.lines(odd)[0].series, "A", "the name from the one that does")
    // Watched to the end since it was asked for
    func seen(_ r: DownloadRecord, _ to: Int, _ at: Int) -> WatchEntry { WatchEntry(ref: r.ref, title: "", positionMs: to, durationMs: 100, updatedAt: at) }
    let h = [seen(all[3], 97, 2000), seen(all[4], 60, 2000), seen(all[5], 100, 900), seen(all[6], 96, 5000), seen(all[1], 99, 3000)]
    eq(Kept.watched(all, h).map(\.id), [all[3].id, all[6].id], "watched to the end, not half, not before, and there"); eq(Kept.watched(all, h, before: 2500).map(\.id), [all[3].id], "a while ago"); check(Kept.watched(all, []).isEmpty, "nothing watched")
    // What older versions saved opens
    let saved = Data(#"[{"ref":{"playlistId":"p","kind":"movie","id":"3","ext":"","directUrl":"","userAgent":"","referrer":""},"title":"T","subtitle":"","image":"","parentId":"","fileName":"a.mkv","bytes":5,"addedAt":7,"failure":""}]"#.utf8)
    let back = try? JSONDecoder().decode([DownloadRecord].self, from: saved); check(back?.first?.isDone == true && back?.first?.poster == nil, "older downloads are still there")
}

do {
    let k = Versions.same("UK| SKY SPORTS 1 ᵁᴴᴰ", "UK| SPORTS")
    for n in ["UK: Sky Sports 1 HD", "UK| SKY SPORTS 1 FHD", "Sky Sports 1"] { eq(Versions.same(n, "UK| SPORTS"), k, "\(n) is the same channel") }
    for (n, g) in [("UK| SKY SPORTS 2 HD", "UK| SPORTS"), ("DE| SKY SPORTS 1 HD", "DE| SPORT"), ("UK| SKY SPORTS 1 +1", "UK| SPORTS")] { check(Versions.same(n, g) != k, "\(n) is another") }
}

// What comes next in a series
do {
    func ep(_ s: String, _ season: Int, _ n: Int, _ far: Int = 0, at: Int = 0, id: String? = nil) -> WatchEntry {
        WatchEntry(ref: MediaRef(playlistId: "p", kind: .episode, id: id ?? "\(s)\(season)\(n)"), title: "E\(n)", subtitle: "\(s), S\(season) E\(n)", positionMs: far * 1000, durationMs: far > 0 ? 100_000 : 0, updatedAt: at, parentId: "p|series|\(s)")
    }
    func film(_ id: String, _ far: Int, at: Int) -> WatchEntry { WatchEntry(ref: MediaRef(playlistId: "p", kind: .movie, id: id), title: id, positionMs: far * 1000, durationMs: 100_000, updatedAt: at) }
    func channel(_ id: Int, at: Int) -> WatchEntry { WatchEntry(ref: MediaRef(playlistId: "p", kind: .live, id: "\(id)"), title: "C\(id)", updatedAt: at) }
    let relay = [ep("Relay", 1, 1), ep("Relay", 1, 2), ep("Relay", 2, 1)], tide = [ep("Tide", 1, 1), ep("Tide", 1, 2)]
    // The first of Relay is over, the second of Tide is half watched, and so is a film.
    var h = [channel(1, at: 900), ep("Relay", 1, 1, 97, at: 800), film("dune", 40, at: 700), ep("Tide", 1, 2, 50, at: 600), ep("Tide", 1, 1, 30, at: 500), film("over", 98, at: 400), film("begun", 1, at: 300)]
    eq(Following.lines(h, [:]).map(\.entry.title), ["dune", "E2"], "what was begun, once for each series"); eq(Following.toAsk(h, [:], now: 1000) { _ in 5 }.map(\.title), ["E1"], "the next one after the one that's over isn't known yet")
    check(Following.toAsk(h, [:], now: 1000) { _ in nil }.isEmpty, "a series that's gone isn't asked for")
    var n = Following.answer(h[1], relay, was: nil, changed: 5, now: 1000); check(n.next?.id == relay[1].id && !n.isNew && n.after == h[1].id, "the one after it")
    var l = Following.lines(h, ["p|series|Relay": n]); eq(l.map(\.entry.id), [relay[1].id, h[2].id, h[3].id], "it's in the place of the one that's over"); eq(l.map(\.why), [.next, .begun, .begun], "and it's the next one"); eq(l[0].entry.updatedAt, 800, "as long ago as that")
    check(Following.toAsk(h, ["p|series|Relay": n], now: 99_000_000_000) { _ in 9 }.isEmpty, "then there's nothing to ask")
    // From one season to the next, and at the end of it all
    n = Following.answer(ep("Relay", 1, 2, 96), relay, was: n, changed: 5, now: 1000); check(n.next?.id == relay[2].id && !n.isNew, "on with the next season")
    let last = ep("Relay", 2, 1, 99, at: 2000); n = Following.answer(last, relay, was: n, changed: 5, now: 2100); check(n.next == nil && !n.isNew, "that was the last one")
    h = [last] + h; var known = ["p|series|Relay": n]; eq(Following.lines(h, known).map(\.entry.title), ["dune", "E2"], "nothing more of it for now")
    check(Following.toAsk(h, known, now: 3000) { _ in 5 }.isEmpty, "not asked again for nothing"); eq(Following.toAsk(h, known, now: 3000) { _ in 6 }.map(\.id), [last.id], "the provider changed the series")
    check(Following.toAsk(h, known, now: 3000) { _ in 0 }.isEmpty, "it doesn't say when: not every minute"); eq(Following.toAsk(h, known, now: 90_000_000) { _ in 0 }.map(\.id), [last.id], "but once a day")
    n = Following.answer(last, relay, was: n, changed: 6, now: 4000); check(n.next == nil && n.changed == 6, "changed, but no more of it")
    n = Following.answer(last, relay + [ep("Relay", 2, 2)], was: n, changed: 7, now: 9000); known["p|series|Relay"] = n; check(n.next?.title == "E2" && n.isNew, "a new one")
    l = Following.lines(h, known); check(l.first?.why == .new && l.first?.entry.updatedAt == 9000 && l.count == 3, "it's the first of all")
    var held = NextUp(after: last.id); held.kept = true; check(Following.answer(last, relay, was: held, changed: 7, now: 1).kept == true && Following.answer(h[2], relay, was: held, changed: 7, now: 1).kept == nil, "that it's kept on the phone counts for the one that was watched there")
    // It was watched for a moment, then to its end
    var new = ep("Relay", 2, 2, 0, at: 9500); l = Following.lines([new] + h, known); check(l.first?.entry.id == new.id && l.first?.why == .next, "hardly begun, it's still the next one"); check(Following.lines([ep("Else", 1, 1, 0, at: 9500)], [:]).isEmpty, "but one that was only looked at isn't")
    new = ep("Relay", 2, 2, 99, at: 9600); check(!Following.lines([new] + h, known).contains { $0.entry.parentId == "p|series|Relay" }, "that one is over too"); eq(Following.toAsk([new] + h, known, now: 9700) { _ in 7 }.map(\.id), [new.id], "and what comes after it is asked for")
    // Taken away
    var gone = h; gone[0].aside = true; check(Following.lines(gone, known).map(\.entry.title) == ["dune", "E2"] && Following.toAsk(gone, known, now: 99_000_000_000) { _ in 9 }.isEmpty, "taken away, it stays away"); gone[3].aside = true; eq(Following.lines(gone, known).map(\.entry.title), ["E2"], "a film too")
    // A provider that put the series in anew: other numbers, the same episodes
    let anew = [ep("Relay", 1, 1, id: "901"), ep("Relay", 1, 2, id: "902")]; eq(Following.answer(ep("Relay", 1, 1, 97), anew, was: nil, changed: 1, now: 1).next?.ref.id, "902", "found by season and number")
    check(Following.answer(ep("Tide", 4, 4, 97), tide, was: nil, changed: 1, now: 1).next == nil, "not where it isn't")
    // Kept ready on the phone
    let many = (1...6).map { ep("Long", 1, $0) }; eq(Following.wanted(after: many[1], 3, in: many, have: [many[3].id]).map(\.title), ["E3", "E5"], "the next three, without the one that's there"); check(Following.wanted(after: many[5], 3, in: many, have: []).isEmpty && Following.wanted(after: many[0], 0, in: many, have: []).isEmpty, "none after the last, and none when it's off")
    // A hundred channels don't push a film out
    let long = (0..<100).map { channel($0, at: 10_000 - $0) } + [film("dune", 40, at: 1)] + (0..<600).map { film("f\($0)", 50, at: 0) }, kept = Following.trimmed(long)
    eq(kept.filter { $0.ref.kind == .live }.count, 60, "the last sixty channels"); check(kept.contains { $0.title == "dune" } && kept.count == 560, "and five hundred others")
    let old = Data(#"[{"ref":{"playlistId":"p","kind":"movie","id":"3","ext":"","directUrl":"","userAgent":"","referrer":""},"title":"T","subtitle":"","image":"","positionMs":5,"durationMs":9,"updatedAt":7,"parentId":""}]"#.utf8)
    check((try? JSONDecoder().decode([WatchEntry].self, from: old))?.first?.title == "T", "older histories open"); check((try? JSONDecoder().decode([String: NextUp].self, from: JSONEncoder().encode(known))) == known, "and what comes next is kept")
}

// What happened to a stream
do {
    var b = Logbook(most: 10); check(b.isEmpty && b.text.isEmpty, "nothing has happened yet")
    b.add("asked for", at: 0); b.add("stops", at: 12.34); b.add("stops", at: 13); b.add("stops", at: 20.06)
    eq(b.text, "    0.0  asked for\n   12.3  stops (3 times, until 20.1)", "the same again is one line")
    for i in 0..<30 { b.add("n\(i)", at: 30 + Double(i)) }
    let l = b.text.components(separatedBy: "\n"); eq(l.count, 11, "no more than there's room for"); check(l[0].hasSuffix("asked for") && l[1].contains("stops") && l[2] == "         (22 more)" && l.last!.hasSuffix("n29"), "how it began, and the end of it")
    b = Logbook(); for i in 0..<9 { b.add("a picture at \(i) came to nothing", at: Double(i), kind: "nothing") }
    check(b.text.components(separatedBy: "\n").count == 6 && b.text.hasSuffix("nothing: 9 in all"), "of many the first five, and how many")
    b = Logbook(); b.add("Server returned 403 http://a.example:8080/live/me/secret/1.ts forbidden", at: 1); eq(b.text, "    1.0  Server returned 403 (address) forbidden", "never an address")
    var p = Playbook(most: 2); let t = Date(timeIntervalSince1970: 0), clock = { (_: Date) in "18:42" }
    p.add(.init(title: "Gone", at: t, log: "x"), lasted: 1); for i in 1...3 { p.add(.init(title: "C\(i)", at: t, log: "log \(i)"), lasted: 9) }
    eq(p.text(.init(title: "Now", at: t, log: "on"), clock: clock), "18:42  C2\nlog 2\n\n18:42  C3\nlog 3\n\n18:42  Now\non", "the last ones, and what's on")
    check(Playbook().text(clock: clock).isEmpty, "nothing was played")
}

// What was chosen in the version before this one
do {
    let d = JSONDecoder(), old = try! d.decode(AppSettings.self, from: Data(#"{"activePlaylistId":"p1","liveFormat":"hls","playerEngine":"standard","use24h":false,"autoplayNext":true,"hiddenGroups":["p1|live|X"],"lockedGroups":[],"lockAdult":true,"pinHash":"h"}"#.utf8))
    check(old.playerEngine == .riggy && old.liveFormat == .hls && !old.use24h && old.hiddenGroups == ["p1|live|X"] && old.pinHash == "h" && old.layout == .modern, "settings of 1.0.3: everything stays, except the player")
    var now = old; now.playerEngine = .standard
    check((try? d.decode(AppSettings.self, from: JSONEncoder().encode(now)))?.playerEngine == .standard, "and the player that's chosen now stays too")
}

// HLS in several qualities
do {
    let pieces = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXTINF:6.0,\n1.ts\n"
    check(HlsList(pieces, from: "http://a/x.m3u8") == nil && HlsList("", from: "http://a") == nil && HlsList("<html>No</html>", from: "http://a") == nil, "a list of pieces has no qualities")
    let three = "#EXTM3U\r\n#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=900000,RESOLUTION=640x360,CODECS=\"avc1.42c01f,mp4a.40.2\"\r\nlow/live.m3u8\r\n#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080\r\n/top/live.m3u8?a=b,c\r\n#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720\r\n\r\nhttps://other.example/mid.m3u8\r\n"
    let l = HlsList(three, from: "https://tv.example:8443/ch/7/master.m3u8?token=1/2")!
    eq(l.qualities.map(\.address), ["https://tv.example:8443/ch/7/low/live.m3u8", "https://tv.example:8443/top/live.m3u8?a=b,c", "https://other.example/mid.m3u8"], "where the qualities are")
    eq(l.qualities.map(\.height), [360, 1080, 720], "how large they are"); eq(l.qualities[0].codecs, "avc1.42c01f,mp4a.40.2", "a comma in a value")
    check(l.best().height == 1080 && l.best(careful: true).height == 720 && l.best(most: 3_000_000).height == 720 && l.best(most: 1_000_000).height == 360 && l.best(most: 1000).height == 360, "the best one that comes in fast enough")
    check(l.isLighter(than: l.best(), most: 5_000_000) && !l.isLighter(than: l.qualities[0], most: 500_000), "whether there's a lighter one")
    eq(l.only(l.best(), live: true), "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080\nhttps://tv.example:8443/top/live.m3u8?a=b,c\n", "a list with only that one")
    // Its sound beside it, in four languages, and in what only new phones can play; larger than a phone can show; and only sound.
    var beside = "#EXTM3U\n#EXT-X-VERSION:6\n"
    for (n, lang) in ["en", "de", "ell", "fr"].enumerated() { beside += "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aac\",NAME=\"Sound \(n)\",LANGUAGE=\"\(lang)\",DEFAULT=\(n == 1 ? "YES" : "NO"),AUTOSELECT=YES,URI=\"../audio/\(lang).m3u8\"\n" }
    beside += "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"ec3\",NAME=\"Loud\",DEFAULT=YES,URI=\"../audio/loud.m3u8\"\n#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"subs\",NAME=\"English\",LANGUAGE=\"en\",URI=\"subs.m3u8\"\n#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=100,URI=\"i.m3u8\"\n"
    for (b, r, c) in [(128_000, "", "mp4a.40.2"), (3_000_000, "1280x720", "avc1.64001f,mp4a.40.2"), (4_000_000, "1920x1080", "hvc1.2.4.L123.B0,mp4a.40.2"), (3_500_000, "1920x1080", "av01.0.08M.08,mp4a.40.2"), (8_000_000, "3840x2160", "hvc1.2.4.L153.B0,mp4a.40.2")] {
        beside += "#EXT-X-STREAM-INF:BANDWIDTH=\(b)" + (r.isEmpty ? "" : ",RESOLUTION=\(r)") + ",CODECS=\"\(c)\",AUDIO=\"aac\",SUBTITLES=\"subs\"\nv/\(b).m3u8\n"
    }
    let m = HlsList(beside, from: "http://a.example/show/v1/master.m3u8")!, best = m.best()
    check(m.qualities.count == 5 && best.bits == 4_000_000 && m.best(most: 200_000).bits == 3_000_000 && !m.qualities[0].hasPicture && m.qualities[3].strange, "what any phone can play: \(best.bits)")
    let only = m.only(best, live: true, speaks: "el")
    check(only.contains("URI=\"http://a.example/show/audio/ell.m3u8\"") && only.contains("/show/audio/de.m3u8") && only.contains("/show/audio/en.m3u8") && !only.contains("fr.m3u8") && !only.contains("loud") && !only.contains("subs.m3u8") && !only.contains("I-FRAME"), "its sound comes along: the wanted language, the usual one, and one more")
    check(only.hasSuffix("http://a.example/show/v1/v/4000000.m3u8\n") && only.hasPrefix("#EXTM3U\n#EXT-X-VERSION:6\n") && m.only(best, live: false).contains("http://a.example/show/v1/subs.m3u8"), "a film's subtitles as well")
    eq(HlsList(only, from: "data:x")?.qualities.map(\.address), ["http://a.example/show/v1/v/4000000.m3u8"], "and it's a list like any other")
    let sound = HlsList("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000,CODECS=\"mp4a.40.5\"\na.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS=\"mp4a.40.2\"\nb.m3u8", from: "http://radio")!
    eq(sound.best().address, "http://radio/b.m3u8", "a radio station has no picture")
    for (base, to, want) in [("http://a/b/c.m3u8", "x.ts", "http://a/b/x.ts"), ("http://a/b/c.m3u8?q=/z/", "../x.ts?k=../y", "http://a/x.ts?k=../y"), ("https://a:1/b", "//c/d", "https://c/d"), ("http://a/b.m3u8", "../../x", "http://a/x"),
                             ("http://a/b/c.m3u8?t=1", "?t=2", "http://a/b/c.m3u8?t=2"), ("http://a", "x", "http://a/x"), ("http://a/b/", "./x", "http://a/b/x"), ("http://a/b/c", "x?u=http://z/y", "http://a/b/x?u=http://z/y")] { eq(HlsList.join(base, to), want, "\(to) from \(base)") }
}

// MARK: the shape of the picture

do {
    func at(_ s: PictureShape, _ w: Double, _ h: Double, _ f: Bool = false) -> [Int] { let p = s.place(width: w, height: h, fills: f); return [p.x, p.y, p.width, p.height].map { Int($0.rounded()) } }
    eq(at(.sent, 390, 844), [0, 0, 390, 844], "as it's sent it has the whole place, and keeps its shape in it"); eq(at(.screen, 390, 844), [0, 0, 390, 844], "stretched it fills it")
    eq(at(.wide, 390, 844), [0, 312, 390, 219], "16:9 on an upright phone"); eq(at(.old, 844, 390), [162, 0, 520, 390], "4:3 on one held sideways"); eq(at(.old, 844, 390, true), [0, -122, 844, 633], "4:3 that fills it")
    eq(at(.wide, 160, 90), [0, 0, 160, 90], "the small window"); eq(at(.wide, 0, 0), [0, 0, 0, 0], "no place at all")
    var s = AppSettings(); s.shapeOf["a"] = .old; let back = try! JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)); check(back == s && (try? JSONDecoder().decode(AppSettings.self, from: Data("{\"shapeOf\":{\"a\":\"round\"}}".utf8)))?.shapeOf.isEmpty == true, "it's kept, and what isn't known is left out")
}

// MARK: where it crashed

do {
    func tree(_ names: [(String, Int)]) -> String { names.reversed().reduce("") { inner, f in "{\"binaryName\":\"\(f.0)\",\"offsetIntoBinaryTextSegment\":\(f.1),\"sampleCount\":1" + (inner.isEmpty ? "}" : ",\"subFrames\":[" + inner + "]}") } }
    func json(_ a: String, _ b: String) -> Data { Data("{\"callStackPerThread\":true,\"callStacks\":[{\"threadAttributed\":false,\"callStackRootFrames\":[\(a)]},{\"threadAttributed\":true,\"callStackRootFrames\":[\(b)]}]}".utf8) }
    let other = tree([("libsystem_kernel.dylib", 1)])
    eq(CrashTale.frames(json(other, tree([("RiggyIPTV", 4711), ("UIKitCore", 22), ("dyld", 3)]))), ["RiggyIPTV+4711", "UIKitCore+22", "dyld+3"], "the thread that crashed, where it was first")
    eq(CrashTale.frames(json(other, tree([("dyld", 3), ("UIKitCore", 22), ("RiggyIPTV", 4711)]))), ["RiggyIPTV+4711", "UIKitCore+22", "dyld+3"], "told the other way round it's the same")
    eq(CrashTale.frames(Data("nonsense".utf8)), [], "nothing out of nothing")
}

// MARK: playlists on somebody's other devices

do {
    func p(_ id: String, _ server: String, _ user: String = "u", _ t: PlaylistType = .xtream) -> Playlist { Playlist(id: id, name: "TV " + id, type: t, source: server, username: t == .xtream ? user : "", password: t == .xtream ? "pw" : "") }
    func fav(_ p: Playlist, _ id: String, _ k: ContentKind = .live) -> Favourite { Favourite(ref: MediaRef(playlistId: p.id, kind: k, id: id), title: "x") }
    let a = p("a", "http://one.tv:80"), b = p("b", "http://two.tv/list.m3u", "", .m3uUrl), file = p("c", "file", "", .m3uFile), other = p("z", "http://one.tv:80")
    let ipad = Offer(a, favourites: [fav(a, "5"), fav(a, "7"), fav(b, "1"), fav(a, "9", .movie)], by: "ipad", on: "iPad")!, link = Offer(b, favourites: [], by: "ipad", on: "iPad")!
    check(Offer(file, favourites: [], by: "me", on: "iPhone") == nil, "one from a file is only where it is")
    eq(ipad.playlist?.favourites[.live], ["5", "7"], "its favourites come along, and nobody else's"); eq(ipad.playlist?.password, "pw", "and all it takes")
    eq(try! JSONDecoder().decode(Offer.self, from: JSONEncoder().encode(ipad)), ipad, "as it's kept"); eq(Offer(a, favourites: [fav(a, "5"), fav(a, "7"), fav(b, "1"), fav(a, "9", .movie)], by: "ipad", on: "iPad"), ipad, "the same again is the same")
    eq(Elsewhere.offers([ipad, link], here: [], me: "me", not: []).map(\.id), ["a", "b"], "a new device is offered both"); eq(Elsewhere.offers([ipad, link], here: [other], me: "me", not: []).map(\.id), ["b"], "the same login is here already")
    eq(Elsewhere.offers([ipad, link], here: [], me: "ipad", not: []).count, 0, "nobody is offered what's theirs"); eq(Elsewhere.offers([ipad, link], here: [], me: "me", not: [Elsewhere.key(b)]).map(\.id), ["a"], "not what was waved away")
    let phone = Offer(other, favourites: [], by: "phone", on: "iPhone")!; eq(Elsewhere.offers([ipad, phone], here: [], me: "me", not: []).count, 1, "the same one from two devices is there once")
    let mine = Offer(b, favourites: [], by: "me", on: "iPhone")!; eq(Elsewhere.news([mine], there: [], me: "me"), [mine], "others hear of it"); eq(Elsewhere.news([mine], there: [mine], me: "me").count, 0, "once"); eq(Elsewhere.news([mine], there: [link], me: "me").count, 0, "not when another has said it")
    let more = Offer(b, favourites: [fav(b, "3")], by: "me", on: "iPhone")!; eq(Elsewhere.news([more], there: [mine], me: "me"), [more], "and again when there's something new")
    eq(Elsewhere.about(Elsewhere.key(a), [ipad, link, phone]).map(\.by), ["ipad", "phone"], "a deleted one is taken back everywhere")
    let many = (0..<3_000).map { fav(a, "\(100_000 + $0)") }, big = Offer(a, favourites: many, by: "me", on: "iPhone")!
    check(big.what.utf8.count <= 3_600 && (big.playlist?.favourites[.live]?.count ?? 0) > 300, "as many favourites as fit: \(big.playlist?.favourites[.live]?.count ?? 0) in \(big.what.utf8.count) bytes")
    var s = AppSettings(); check(s.withOthers, "it's on from the start"); s.withOthers = false; s.offersNot = ["x"]; eq(try! JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)), s, "and kept")
}

// MARK: what's being watched on somebody's other devices

do {
    let now = 1_798_740_000_000, day = 86_400_000
    func p(_ id: String, _ server: String) -> Playlist { Playlist(id: id, name: "TV", type: .xtream, source: server, username: "u", password: "pw") }
    func e(_ list: String, _ id: String, _ kind: ContentKind, _ at: Int, _ pos: Int = 600_000, parent: String = "", image: String = "http://x/p.jpg") -> WatchEntry { WatchEntry(ref: MediaRef(playlistId: list, kind: kind, id: id, ext: "mkv"), title: "Film \(id)", image: image, positionMs: pos, durationMs: 1_200_000, updatedAt: at, parentId: parent) }
    let phone = p("a", "http://one.tv:80"), pad = p("zz", "http://one.tv:80"), other = p("b", "http://two.tv")
    let watched = [e("a", "1", .movie, now - 5_000), e("a", "31", .episode, now - 9_000, parent: "a|series|3"), e("a", "30", .episode, now - 90_000, parent: "a|series|3"), e("a", "7", .live, now), e("a", "2", .movie, now - 60 * day), e("a", "4", .movie, now - day, 0), e("b", "9", .movie, now - day, image: String(repeating: "x", count: 400))]
    let m = Elsewhere.midway(watched, [phone, other], by: "phone", now: now)
    eq(m.all.map(\.entry.ref.id), ["1", "31", "9"], "films and the last episode of a series; no channels, nothing old, nothing that has hardly begun"); check(m.all[2].entry.image.isEmpty && m.all.allSatisfy { $0.entry.ref.playlistId.isEmpty }, "small enough, and without this phone's own numbers")
    eq(try! JSONDecoder().decode(Midway.self, from: JSONEncoder().encode(m)), m, "as it's kept")
    func there(_ h: [WatchEntry], since: Int = 0, me: String = "pad") -> [WatchEntry] { Elsewhere.further([m], me: me, history: h, playlists: [pad], since: since) }
    let got = there([]); eq(got.map(\.id), ["zz|movie|1", "zz|episode|31"], "on the iPad, with its own numbers; and nothing of a playlist it hasn't got"); eq(got[1].parentId, "zz|series|3", "the series too"); eq(got[0].positionMs, 600_000, "from where it was")
    eq(there([e("zz", "1", .movie, now)]).map(\.ref.id), ["31"], "what was watched here since stays"); eq(there([e("zz", "1", .movie, now - day)]).count, 2, "what was watched there since comes"); eq(there(got).count, 0, "once")
    eq(there([], since: now - 7_000).map(\.ref.id), ["1"], "what was cleared away doesn't come back"); eq(there([], me: "phone").count, 0, "nobody is told what they know")
    func after(_ t: Int) -> [String] { Elsewhere.further([m], me: "pad", history: [], playlists: [pad], since: 0, without: ["zz|movie|1": t]).map(\.ref.id) }
    eq(after(now), ["31"], "nor does the one thing that was taken out"); eq(after(now - day), ["1", "31"], "unless it was watched again since")
    let long = (0..<40).map { e("a", "\(1000 + $0)", .movie, now - $0 * 1000, image: "http://pictures.example/" + String(repeating: "p", count: 180)) }, few = Elsewhere.midway(long, [phone], by: "phone", now: now)
    check(few.all.count >= 6 && few.all.count <= 12 && (try! JSONEncoder().encode(few)).count <= 3_800, "as many as fit: \(few.all.count)")
}

// MARK: what's on tonight

do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Malta")!
    func at(_ h: Int, _ m: Int = 0, day: Int = 31) -> Int { Int(cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!.timeIntervalSince1970 * 1000) }
    func p(_ t: String, _ h: Int, _ m: Int, _ long: Int) -> Programme { Programme(channelId: "c", start: at(h, m), stop: at(h, m) + long * 60_000, title: t) }
    let one = [p("Lunch", 12, 0, 120), p("News", 19, 0, 20), p("Quiz", 19, 20, 40), p("The Big Film", 20, 0, 150), p("Late Show", 22, 30, 60), p("Night Film", 23, 30, 120)]
    let two = [p("Matchday", 18, 45, 135), p("Highlights", 21, 0, 60), p("the big film", 22, 0, 150)], three = [p("Cooking", 19, 30, 30)]
    func said(_ now: Int, _ most: Int = 12) -> [String] { Tonight.pick([one, two, three], now: now, most: most, calendar: cal).map { "\($0.channel) \($0.programme.title)" } }
    eq(said(at(9)), ["2 Cooking", "0 The Big Film", "1 Highlights", "0 Late Show"], "in the morning: two of each, the longest, by time, and nothing twice")
    eq(said(at(9), 3), ["2 Cooking", "0 The Big Film", "1 Highlights"], "everybody's best before anybody's second")
    eq(said(at(20, 30)), ["1 Highlights", "1 the big film", "0 Late Show"], "what's still to come")
    check(!said(at(20, 30)).contains("0 The Big Film") && said(at(20, 30)).contains("0 Late Show"), "what has begun isn't there any more: \(said(at(20, 30)))")
    eq(said(at(23, 20)), [], "the evening is over"); eq(said(at(2)), [], "at two in the morning nobody asks"); eq(Tonight.pick([], now: at(9), calendar: cal).count, 0, "no channels")
}

// MARK: which day the guide shows

do {
    func at(_ h: Int, _ m: Int = 0) -> Int { (h * 60 + m) * 60_000 }
    func day(_ from: Int, _ minutes: Int, now: Int, asked: Int? = nil) -> Int { Int((Double(GuideDay.moment(from: from, to: from + minutes * 60_000, now: now, asked: asked)) / 86_400_000).rounded(.down)) }
    eq(day(at(23, 30), 76, now: at(24, 3)), 1, "three minutes past midnight, with half an hour of the evening before: today")
    eq(day(at(23, 30), 240, now: at(24, 3)), 1, "and on a wide screen"); eq(day(at(22, 30), 240, now: at(23)), 0, "eleven at night on a wide screen, where most of it is tomorrow: today")
    eq(day(at(23, 30), 76, now: at(23, 50)), 0, "ten to twelve"); eq(day(at(23), 76, now: at(12)), 0, "moved to eleven at night"); eq(day(at(23, 40), 76, now: at(12)), 1, "moved on until tomorrow fills it")
    eq(day(at(20), 240, now: at(23, 50)), 0, "moved back from midnight"); eq(day(at(47, 30), 76, now: at(23, 50), asked: at(36)), 1, "the day that was asked for is the one that's lit")
}

// MARK: how long a recording is

do {
    /// Packets of television: every tenth has a clock in it, and there's another programme with another clock.
    func stretch(_ secs: ClosedRange<Double>, pid: Int = 0x100, junk: Int = 0) -> Data {
        var d = Data(repeating: 0x55, count: junk); let n = Int((secs.upperBound - secs.lowerBound) * 100)
        for i in 0...n {
            var p = [UInt8](repeating: 0xFF, count: 188); let mine = i % 10 == 0, other = i % 10 == 5, id = other ? 0x200 : pid
            p[0] = 0x47; p[1] = UInt8(id >> 8); p[2] = UInt8(id & 0xFF); p[3] = mine || other ? 0x30 : 0x10
            if mine || other {
                let t = Int((secs.lowerBound + Double(i) / 100 + (other ? 5_000 : 0)) * 90_000) % (1 << 33)
                p[4] = 7; p[5] = 0x10; p[6] = UInt8(t >> 25 & 0xFF); p[7] = UInt8(t >> 17 & 0xFF); p[8] = UInt8(t >> 9 & 0xFF); p[9] = UInt8(t >> 1 & 0xFF); p[10] = UInt8((t & 1) << 7) | 0x7E
            }
            d.append(contentsOf: p)
        }
        return d
    }
    let a = stretch(1_000...1_060); check(TsClock.first(a)?.at == 1_000 && TsClock.first(a)?.pid == 0x100 && abs((TsClock.last(a, pid: 0x100) ?? 0) - 1_060) < 0.11, "the first clock and the last of the same programme")
    check(TsClock.first(stretch(7...9, junk: 77))?.at == 7 && TsClock.first(Data(repeating: 0x47, count: 90)) == nil && TsClock.first(Data(repeating: 1, count: 9_000)) == nil, "it finds where it begins, or nothing")
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("clock-\(getpid()).ts"); defer { try? FileManager.default.removeItem(at: f) }
    let long = stretch(100...400); try! long.write(to: f)
    check(abs((TsClock.seconds(f, bytes: Int64(long.count)) ?? 0) - 300) < 0.3, "five minutes in a file: \(TsClock.seconds(f, bytes: Int64(long.count)) ?? -1)")
    let half = Int64(long.count / 2); check(abs((TsClock.seconds(f, bytes: half) ?? 0) - 150) < 0.3, "half of it so far"); check(TsClock.seconds(f, bytes: 1_000) == nil, "too little to tell")
    try! (stretch((TsClock.round - 30)...(TsClock.round + 40))).write(to: f); check(abs((TsClock.seconds(f, bytes: Int64((try? Data(contentsOf: f).count) ?? 0)) ?? 0) - 70) < 0.3, "over the end of the clock")
    check(TsClock.whole(bytes: 100, seconds: 10, length: 60) == 600 && TsClock.whole(bytes: 100, seconds: 70, length: 60) == 100 && TsClock.whole(bytes: 100, seconds: 1, length: 60) == nil, "how large it will be")
}

// MARK: a check of the connection

do {
    let day = 86_400_000, now = 1_798_740_000_000
    var c = Checkup(home: 94e6, provider: 48e6, answer: 0.2, ends: now + 60 * day, allowed: 2, others: 1, stops: 0, minutes: 42, now: now)
    eq(c.verdict.title, "Everything is fine", "a good line and a good provider"); check(c.verdict.mark == .good && c.rows.allSatisfy { $0.mark == .good }, "all is good: \(c.rows.map(\.detail))")
    eq(c.rows.map(\.detail), ["Wi-Fi, 94 Mbit/s", "Answers in 0.2 seconds", "Until 1 March 2027, 1 of 2 connections in use elsewhere", "48 Mbit/s, enough for 4K", "Played without a stop for 42 minutes"], "what it says")
    c.stops = 9; eq(c.verdict.title, "It's fine right now", "it isn't always")
    c.provider = 6e6; eq(c.verdict.title, "Your provider is slow at the moment", "the provider is to blame"); check(c.verdict.text.contains("94 Mbit/s") && c.verdict.text.contains("6.0 Mbit/s") && c.verdict.text.contains("in SD"), c.verdict.text)
    c.home = 7.5e6; eq(c.verdict.title, "Your internet is slow at the moment", "their own line is"); c.line = .mobile; check(c.verdict.text.contains("Try Wi-Fi"), "with advice for mobile data")
    c.home = 24e6; c.provider = 20e6; eq(c.verdict.title, "Fine for Full HD, slow for 4K", "in between"); check(c.verdict.text.contains("your internet brings"), "because of the line"); c.home = 200e6; check(c.verdict.text.contains("sends only 20"), "or of the provider")
    c.home = nil; check(c.verdict.text.hasPrefix("It sends 20 Mbit/s."), "when nothing else could be measured")
    c.others = 2; eq(c.verdict.title, "Somebody else is watching", "no connection is left"); c.allowed = 1; c.others = 1; check(c.verdict.text.contains("one connection, and it's in use on another"), c.verdict.text)
    c.ends = now - day; eq(c.verdict.title, "Your subscription has ended", "it's over"); check(c.verdict.text.contains("30 December 2026"), c.verdict.text)
    c = Checkup(home: 50e6, trouble: .silent, now: now); eq(c.verdict.title, "Your provider doesn't answer", "their server is down"); check(!c.verdict.text.contains("VPN"), "no word of a VPN"); c.vpn = true; check(c.verdict.text.contains("VPN") && c.rows.contains { $0.title == "VPN" }, "unless there is one")
    c.home = nil; eq(c.verdict.title, "Your internet doesn't answer", "neither does anything else"); c.line = .none; eq(c.verdict.title, "This iPhone is offline", "offline"); check(c.rows.last?.title == "VPN", "and then there's nothing more to say")
    eq(Checkup(home: 50e6, trouble: .login).verdict.title, "Your provider doesn't know this login", "a wrong login"); eq(Checkup(home: 50e6, trouble: .answered(502)).verdict.title, "Your provider's server has a problem", "502")
    eq(Checkup(home: 50e6, answer: 0.4).verdict.title, "Your provider answers", "nothing to measure"); eq(Checkup(home: 2e6, answer: 0.4).verdict.title, "Your internet is slow at the moment", "but a slow line shows")
    c = Checkup(home: 40e6); c.alone = true; eq(c.verdict.title, "Your internet is fine", "without a playlist"); c.home = nil; eq(c.verdict.title, "Nothing could be measured", "nor anything else")
    // Speeds: it gets going first, and what's half a second old says nothing.
    let steady = (1...70).map { (at: Double($0) / 10, bytes: $0 * 500_000) }; eq(Checkup.pace(steady).map { Int($0 / 1e6) }, 40, "an even speed")
    var slowly: [(at: Double, bytes: Int)] = []
    for i in 1...70 { let n: Int = i < 12 ? i * 50_000 : 550_000 + (i - 11) * 500_000; slowly.append((at: Double(i) / 10, bytes: n)) }
    check((Checkup.pace(slowly) ?? 0) > 38e6, "one that gets going: \(Checkup.pace(slowly) ?? 0)")
    check(Checkup.pace([(at: 0.1, bytes: 5_000_000)]) == nil && Checkup.pace([]) == nil, "too short to tell")
}

// MARK: channels that are named to Siri

do {
    eq(Spoken.words("UK: ITV2 +1 FHD"), ["uk", "itv", "2", "plus", "1", "fhd"], "the words of a name")
    eq(Spoken.words("BBC One"), Spoken.words("bbc 1"), "a number is a number"); eq(Spoken.words("Sky Cinema 4K"), ["sky", "cinema", "4k"], "4K is one word")
    let names = ["BBC One", "BBC One HD", "BBC Two", "ITV", "ITV2", "ITV2 +1", "Sky Sports News", "Sky Sports Main Event", "Sky Sports Main Event 4K", "Sky Sports F1", "Channel 4", "Channel 5", "E4", "Film4", "MTV", "Τηλεόραση 1", "TNT Sports 1", "TNT Sports 10", "Discovery Channel", "The Food Network"]
    var all = names.enumerated().map { Spoken.Entry(key: "\($0.offset)", name: $0.element, group: "UK") }
    func first(_ t: String) -> String { Spoken.find(t, in: all).first?.name ?? "-" }
    eq(first("BBC 1"), "BBC One", "BBC 1"); eq(first("bbc one"), "BBC One", "bbc one"); eq(first("BBC one HD"), "BBC One HD", "with its quality")
    eq(first("ITV 2"), "ITV2", "ITV 2"); eq(first("ITV"), "ITV", "ITV"); eq(first("ITV two plus one"), "ITV2 +1", "an hour later")
    eq(first("sky sports main event"), "Sky Sports Main Event", "the plain one"); eq(first("sky sports main event in 4K"), "Sky Sports Main Event 4K", "in 4K")
    eq(first("main event"), "Sky Sports Main Event", "a part of it"); eq(first("F1"), "Sky Sports F1", "F1"); eq(first("channel 4"), "Channel 4", "Channel 4"); eq(first("Channel five"), "Channel 5", "Channel five")
    eq(first("Film 4"), "Film4", "Film 4"); eq(first("TNT Sports one"), "TNT Sports 1", "1, not 10"); eq(first("discovery"), "Discovery Channel", "without the word channel"); eq(first("food network"), "The Food Network", "nor the")
    eq(first("τηλεοραση ένα"), "-", "(other languages' numbers aren't known)"); eq(first("τηλεοραση"), "Τηλεόραση 1", "Greek"); eq(first("nonsense"), "-", "nothing is nothing"); eq(first("the channel"), "-", "nor is that a name")
    all[7].mine = 0; all[8].mine = 30; eq(first("sky sports main event"), "Sky Sports Main Event 4K", "one that's a favourite comes first")
    all[0].mine = 3; all[4].mine = 9; eq(Spoken.mine(all).map(\.name), ["Sky Sports Main Event 4K", "ITV2", "BBC One"], "theirs")
    let e = Spoken.entry(Spoken.id(all[2])); check(e.key == "2" && e.name == "BBC Two", "what a shortcut keeps")
    let many = (0..<60_000).map { Spoken.Entry(key: "\($0)", name: "UK| CHANNEL NUMBER \($0) FHD", group: "x") }, t = Date()
    let hit = Spoken.find("number 41234", in: many).first?.key; print("one of sixty thousand is found in", String(format: "%.2f", Date().timeIntervalSince(t)), "s"); check(hit == "41234" && Date().timeIntervalSince(t) < 5, "one of sixty thousand, after \(String(format: "%.2f", Date().timeIntervalSince(t))) s")
}

// MARK: the key to what's saved, on somebody's next phone

do {
    /// What a person has in iCloud, and a phone of theirs. What's "sealed" says which key it's sealed with.
    final class Cloud { var items: [String: Data] = [:] }
    final class Phone {
        var keys: [String: (Data, loose: Bool)] = [:], shelf: [String: String] = [:], shut = false, sees = true, puts = 0
        let cloud: Cloud
        init(_ c: Cloud) { cloud = c }
        var made = 0
        lazy var ring = KeyRing(
            chest: .init(read: { [self] n, across in shut ? .shut : (across ? (sees ? cloud.items[n] : nil) : keys[n]?.0).map { .key($0) } ?? .none },
                         put: { [self] n, across, k in puts += 1; if across { guard sees else { return false }; cloud.items[n] = k } else { keys[n] = (k, true) }; return true },
                         loosen: { [self] n in if let k = keys[n] { keys[n] = (k.0, true) } },
                         remove: { [self] n, across in if across { cloud.items[n] = nil } else { keys[n] = nil } }),
            shelf: .init(names: { [self] in Array(shelf.keys) }, read: { [self] in shelf[$0] }, write: { [self] in shelf[$0] = $1 }),
            called: { String(decoding: $0.reversed(), as: UTF8.self) }, fresh: { [self] in made += 1; return Data("k\(made)\(Int.random(in: 1_000_000...9_999_999))".utf8) })
        func save(_ name: String, _ text: String) { if let k = ring.key() { shelf[KeyRing.kept + name] = String(decoding: k, as: UTF8.self) + ":" + text } }
        func load(_ name: String) -> String? { guard let k = ring.key(), let v = shelf[KeyRing.kept + name], v.hasPrefix(String(decoding: k, as: UTF8.self) + ":") else { return nil }; return v.split(separator: ":", maxSplits: 1).last.map(String.init) }
        /// Another one, set up from this one's backup; or held next to it, and then the keys that may come along too.
        func next(beside: Bool = false) -> Phone { let p = Phone(cloud); p.shelf = shelf; if beside { p.keys = keys.filter { $0.value.loose } }; return p }
    }
    var a = Phone(Cloud()); a.save("playlists", "mine"); let k = a.ring.key()
    check(a.load("playlists") == "mine" && a.cloud.items.count == 1 && a.cloud.items.values.first == k && a.shelf[KeyRing.note] != nil, "a new key has a copy in iCloud")
    let puts = a.puts; check(a.ring.key() == k && a.puts == puts && a.made == 1, "and that's done once")
    var b = a.next(); check(b.load("playlists") == "mine" && b.keys[KeyRing.local]?.0 == k && b.made == 0, "another phone from a backup: everything is there")
    b.save("playlists", "more"); check(b.load("playlists") == "more" && a.load("playlists") == "mine" && a.cloud.items.count == 1, "and each goes on by itself")
    b = a.next(beside: true); b.sees = false; check(b.load("playlists") == "mine" && b.made == 0, "phone to phone, without iCloud")

    // As the versions before 2.3 kept it: for one phone only, and without a name for it.
    a = Phone(Cloud()); a.keys[KeyRing.local] = (Data("old".utf8), false); a.shelf[KeyRing.kept + "playlists"] = "old:mine"
    b = Phone(Cloud()); b.shelf = a.shelf; check(b.load("playlists") == nil, "(that was lost with the phone)")
    check(a.load("playlists") == "mine" && a.keys[KeyRing.local]?.loose == true && a.cloud.items.count == 1, "the key of an older version may come along from now on")
    check(a.next().load("playlists") == "mine" && a.next(beside: true).load("playlists") == "mine", "and does")

    // iCloud takes its time.
    b = a.next(); b.sees = false; b.save("settings", "new")
    check(b.load("playlists") == nil && b.load("settings") == "new" && b.ring.waits && b.made == 1, "without the key the app is new, and what came waits")
    check(b.ring.comeBack() == nil && b.load("settings") == "new", "nothing changes while it isn't there")
    b.sees = true; b.save("favourites", "x"); let useless = a.cloud.items.count
    check(b.ring.comeBack() != nil && b.load("playlists") == "mine" && b.load("settings") == nil && b.load("favourites") == nil && !b.ring.waits, "then everything is back as it was")
    check(useless == 2 && a.cloud.items.count == 1 && !b.shelf.keys.contains { $0.hasPrefix(KeyRing.aside) }, "and nothing is left over")
    check(b.next().load("playlists") == "mine", "the phone after that has it too")
    b = a.next(); b.sees = false; b.save("playlists", "second"); let c = b.next(); c.sees = false; c.save("playlists", "third")
    check(c.shelf.keys.filter { $0.hasPrefix(KeyRing.aside) }.count <= 1 && c.load("playlists") == "third", "two phones on, only one waits")

    a = Phone(Cloud()); a.save("playlists", "mine"); let before = a.shelf; a.shut = true
    check(a.ring.key() == nil && a.shelf == before && a.made == 1, "after a restart nothing happens until the phone is unlocked")
    b = a.next(); b.shut = true; check(b.ring.key() == nil && b.shelf == before && b.made == 0, "nor on another phone"); b.shut = false; check(b.load("playlists") == "mine", "and then it's there")
    b.ring.forget(); check(b.shelf.isEmpty && b.keys.isEmpty && b.cloud.items.isEmpty, "erased is erased, in iCloud as well"); check(b.ring.key() != nil && b.load("playlists") == nil, "and it begins anew")
}

#if canImport(CryptoKit)
// From this phone to the TV
do {
    let tv = Pairing.generate(), page = Pairing.link(pageUrl: "https://x.github.io/add/", tv), own = "riggyiptv://tv" + page[page.firstIndex(of: "#")!...]
    let a = Pairing.television(page), b = Pairing.television(own); check(a == b && a?.topic == tv.topic && a?.code == tv.deviceCode && a?.publicKey == tv.publicKeyRaw, "the TV in a link")
    for bad in ["", "riggyiptv://tv", "riggyiptv://tv#t=rgy123&k=abc", own.replacingOccurrences(of: "t=rgy", with: "t=xyz"), String(own.replacingOccurrences(of: "k=", with: "k=AAAA"))] { check(Pairing.television(bad) == nil, "no TV in \(bad.prefix(40))") }
    eq(Pairing.television(own.replacingOccurrences(of: "d=RIG", with: "d=FAKE"))?.code, tv.deviceCode, "a link can't pretend to be another TV")
    var p = Playlist(id: "1", name: "Θάλασσα TV", type: .xtream, source: "http://a.example:8080", username: "me", password: "s\"e/c&r=t", epgUrl: "http://g/x.xml")
    let got = try! Pairing.parsePlaylist(try! Pairing.decrypt(tv, message: try! Pairing.message(p, for: a!)))
    check(got.type == "xtream" && got.name == p.name && got.server == p.source && got.username == "me" && got.password == p.password && got.epgUrl == p.epgUrl, "a playlist arrives as it was")
    p = Playlist(id: "2", name: "List", type: .m3uUrl, source: "https://a/b.m3u?x=1&y=2"); eq((try? Pairing.parsePlaylist(try Pairing.decrypt(tv, message: try Pairing.message(p, for: a!))))?.url, p.source, "a link too")
    p = Playlist(id: "3", name: "File", type: .m3uFile, source: "x.m3u"); check((try? Pairing.message(p, for: a!)) == nil, "a file stays here")
    // Favourites come along, as many as fit
    p = Playlist(id: "5", name: "TV", type: .xtream, source: "http://a", username: "u", password: "p")
    let hearts = (0..<900).map { i in Favourite(ref: MediaRef(playlistId: i % 50 == 0 ? "other" : "5", kind: i % 3 == 0 ? .movie : .live, id: "\(100_000 + i)"), title: "T\(i)", addedAt: i) }
    let few = try! Pairing.parsePlaylist(try! Pairing.decrypt(tv, message: try! Pairing.message(p, for: a!, favourites: Array(hearts.prefix(10)))))
    check(few.favourites == [.live: ["100001", "100002", "100004", "100005", "100007", "100008"], .movie: ["100003", "100006", "100009"]], "favourites arrive in their order, without those of another playlist")
    check(few.ownOrder && !got.ownOrder, "and there they're shown in it")
    let full = try! Pairing.message(p, for: a!, favourites: hearts), many = try! Pairing.parsePlaylist(try! Pairing.decrypt(tv, message: full))
    check(full.count <= 4000 && many.favourites.values.reduce(0) { $0 + $1.count } > 200 && many.username == "u", "as many as there's room for: \(many.favourites.values.reduce(0) { $0 + $1.count })")
    p = Playlist(id: "4", name: "Long", type: .m3uUrl, source: "https://a/" + String(repeating: "x", count: 4000)); check((try? Pairing.message(p, for: a!)) == nil, "and so does what's too long for the relay")
}
#endif

print("\(passes) checks passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
