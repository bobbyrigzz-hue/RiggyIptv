// Command-line checks for the shared core logic. CI compiles this together with Shared/Core on macOS:
//   swiftc -O Shared/Core/*.swift Tests/main.swift -o corechecks && ./corechecks
import Foundation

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
let xmlFile = tmp.appendingPathComponent("guide-test.xml")
try! xml.write(to: xmlFile, atomically: true, encoding: .utf8)
let guideChannels = [Channel(ref: MediaRef(playlistId: "p", kind: .live, id: "1"), name: "BBC One", group: "UK", epgId: "")]
let gz = tmp.appendingPathComponent("guide-test.xml.gz")
try? FileManager.default.removeItem(at: gz)
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
proc.arguments = ["-k", "-f", xmlFile.path]
try! proc.run(); proc.waitUntilExit()
check(Gzip.isGzip(gz), "gzip detected")
let unz = tmp.appendingPathComponent("guide-test-out.xml")
try! Gzip.gunzip(gz, to: unz)
eq(try! String(contentsOf: unz), xml, "gunzip round trip")
let epg = try! XmltvParser(now: nowMs(), wanted: EpgMatcher.wantedPredicate(guideChannels)).parse(fileAt: unz)
eq(epg.programmeCount, 1, "xmltv keeps wanted channel only")
let match = EpgMatcher.match(guideChannels, epg)
eq(match[guideChannels[0].id] ?? "", "bbc1.uk", "epg matched by name")
eq(EpgMatcher.nowNext(epg.programmes["bbc1.uk"], now: nowMs()).0?.title ?? "", "Now Show", "epg now")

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
}

// A VIP package is often made of channels that have a category of their own too. Panels tell that in several ways.
do {
    let cats = XtreamParser.parseCategories(try! J.parse(#"[{"category_id":"9","category_name":"VIP| UK"},{"category_id":"5","category_name":"Sport"},{"category_id":6,"category_name":"News"},{"category_id":"7","category_name":"VIP| EMPTY"}]"#))
    let names = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0.name) })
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

print("\(passes) checks passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
