package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.StringReader
import java.util.zip.GZIPOutputStream

class JsonTest {
    @Test fun parsesNestedValues() {
        val v = JsonValue.parse("""{"a":1,"b":"x\"yé","c":[true,false,null],"d":{"e":-2.5e1}}""")
        assertEquals(1, v["a"].int())
        assertEquals("x\"yé", v["b"].str())
        assertTrue(v["c"][0].bool())
        assertTrue(v["c"][2].isNull)
        assertEquals(-25.0, v["d"]["e"].double(), 0.0001)
        assertTrue(v["missing"]["deep"].isNull)
    }

    @Test fun lenientNumbersAsStrings() {
        val v = JsonValue.parse("""{"id":"42","n":" 7 ","f":"3.9"}""")
        assertEquals(42L, v["id"].long())
        assertEquals(7, v["n"].int())
        assertEquals(3L, v["f"].long())
    }

    @Test fun roundTripEscapes() {
        val obj = jsonOf("s" to "line\nbreak \"q\" \\ tab\t", "n" to 5L, "l" to listOf("a", null, true))
        val back = JsonValue.parse(obj.toJson())
        assertEquals("line\nbreak \"q\" \\ tab\t", back["s"].str())
        assertEquals(5, back["n"].int())
        assertTrue(back["l"][1].isNull)
    }

    @Test fun streamsTopLevelArray() {
        val seen = ArrayList<String>()
        val rest = JsonParser(StringReader("""[ {"id":1}, {"id":2} ,{"id":3}]""")).streamArray { seen += it["id"].str() }
        assertNull(rest)
        assertEquals(listOf("1", "2", "3"), seen)
    }

    @Test fun streamArrayReturnsNonArrayDocument() {
        val rest = JsonParser(StringReader("""{"user_info":{"auth":0}}""")).streamArray { fail("no items expected") }
        assertNotNull(rest)
        assertEquals(0, rest!!["user_info"]["auth"].int(5))
    }

    @Test fun emptyAndMalformedInputFail() {
        for (bad in listOf("", "   ", "{\"a\":", "[1,2", "<html>", "{\"a\" 1}")) {
            try { JsonValue.parse(bad); fail("should fail: $bad") } catch (_: JsonException) { }
        }
    }

    @Test fun handlesLargeArrayAcrossBufferBoundaries() {
        val sb = StringBuilder("[")
        for (i in 0 until 5000) { if (i > 0) sb.append(','); sb.append("{\"stream_id\":$i,\"name\":\"Channel number $i with a long name\"}") }
        sb.append(']')
        var n = 0
        JsonParser(StringReader(sb.toString())).streamArray { n++ }
        assertEquals(5000, n)
    }
}

class M3uTest {
    private val sample = """
        #EXTM3U url-tvg="http://epg.example.com/guide.xml.gz,http://other"
        #EXTINF:-1 tvg-id="bbc1.uk" tvg-name="BBC One" tvg-logo="http://l/bbc.png" group-title="UK, General",BBC One, HD
        http://host/live/u/p/1.ts
        #EXTINF:-1 group-title="News"
        #EXTVLCOPT:http-user-agent=MyAgent/1.0
        #EXTVLCOPT:http-referrer=http://ref.example
        http://host/news.m3u8
        #EXTINF:0,No Group Channel
        #EXTGRP:Sports
        http://host/sports|User-Agent=PipeUA&Referer=http://pipe
        #EXTINF:-1 group-title="Films",The Matrix (1999)
        http://host/movie/u/p/55.mkv
        #EXTINF:-1 group-title="Shows",Big Show S01 E02 The Second
        http://host/series/u/p/901.mp4
        #EXTINF:-1 group-title="Shows",Big Show S01E01
        http://host/series/u/p/900.mp4
        #EXTINF:-1 group-title="Shows",Big Show - S02E01
        http://host/series/u/p/902.mp4
        http://host/orphan/stream.ts
    """.trimIndent()

    @Test fun parsesAttributesNamesAndHeaders() {
        val r = M3uParser.parse("﻿" + sample)
        assertEquals("http://epg.example.com/guide.xml.gz", r.epgUrl)
        assertEquals(8, r.entries.size)
        val bbc = r.entries[0]
        assertEquals("BBC One, HD", bbc.name) // comma in title kept; comma inside quotes ignored
        assertEquals("UK, General", bbc.group)
        assertEquals("bbc1.uk", bbc.tvgId)
        assertEquals("http://l/bbc.png", bbc.logo)
        val news = r.entries[1]
        assertEquals("MyAgent/1.0", news.userAgent)
        assertEquals("http://ref.example", news.referrer)
        val sports = r.entries[2]
        assertEquals("Sports", sports.group)
        assertEquals("http://host/sports", sports.url)
        assertEquals("PipeUA", sports.userAgent)
        assertEquals("http://pipe", sports.referrer)
        assertEquals("stream.ts", r.entries.last().name)
    }

    @Test fun buildsLibraryWithSeriesSeasons() {
        val lib = M3uParser.toLibrary("p1", M3uParser.parse(sample))
        assertEquals(4, lib.live.channels.size)
        assertEquals(listOf("UK, General", "News", "Sports", "Uncategorised"), lib.live.groups)
        assertEquals(1, lib.movies.movies.size)
        assertEquals("1999", lib.movies.movies[0].year)
        assertEquals(1, lib.series.series.size)
        val show = lib.series.series[0]
        assertEquals("Big Show", show.name)
        val seasons = lib.seasons[show.ref.id]!!
        assertEquals(listOf(1, 2), seasons.map { it.number })
        assertEquals(listOf(1, 2), seasons[0].episodes.map { it.number })
        assertEquals("The Second", seasons[0].episodes[1].title)
        assertEquals("http://host/series/u/p/900.mp4", seasons[0].episodes[0].ref.directUrl)
    }

    @Test fun duplicateUrlsGetUniqueIds() {
        val text = "#EXTM3U\n#EXTINF:-1 group-title=\"A\",One\nhttp://h/1.ts\n#EXTINF:-1 group-title=\"B\",One\nhttp://h/1.ts\n#EXTINF:-1 group-title=\"C\",One\nhttp://h/1.ts\n"
        val lib = M3uParser.toLibrary("p", M3uParser.parse(text))
        assertEquals(3, lib.live.channels.size)
        assertEquals(3, lib.live.channels.map { it.ref.key }.toSet().size)
        assertTrue(lib.live.channels.all { it.ref.directUrl == "http://h/1.ts" })
    }

    @Test fun stableIdsAreDeterministic() {
        assertEquals(stableId("abc"), stableId("abc"))
        assertFalse(stableId("abc") == stableId("abd"))
    }

    @Test fun kindDetection() {
        assertEquals(ContentKind.MOVIE, M3uParser.kindOf("http://h/movie/u/p/1.mp4"))
        assertEquals(ContentKind.EPISODE, M3uParser.kindOf("http://h/series/u/p/1.mkv"))
        assertEquals(ContentKind.LIVE, M3uParser.kindOf("http://h/live/u/p/1.mp4"))
        assertEquals(ContentKind.MOVIE, M3uParser.kindOf("http://h/files/film.MKV?token=1"))
        assertEquals(ContentKind.LIVE, M3uParser.kindOf("http://h/hls/index.m3u8"))
    }
}

class XtreamTest {
    @Test fun normalizesServer() {
        assertEquals("http://h.com:8080", XtreamUrls.normalizeServer(" http://h.com:8080/ "))
        assertEquals("http://h.com:8080", XtreamUrls.normalizeServer("http://h.com:8080/player_api.php?username=a"))
        assertEquals("https://h.com", XtreamUrls.normalizeServer("https://h.com/get.php?username=a&password=b&type=m3u_plus"))
    }

    @Test fun recognisesGetPhpLinks() {
        val l = XtreamUrls.parseGetPhpLink("http://h.com:80/get.php?username=bob&password=p%40ss&type=m3u_plus&output=ts")!!
        assertEquals("http://h.com:80", l.server)
        assertEquals("bob", l.username)
        assertEquals("p@ss", l.password)
        assertNull(XtreamUrls.parseGetPhpLink("http://h.com/list.m3u"))
        assertNull(XtreamUrls.parseGetPhpLink("http://h.com/get.php?username=bob"))
    }

    @Test fun buildsEncodedUrls() {
        val a = XtreamAccount("http://h.com:8080/", "us er", "p&ss")
        assertEquals("http://h.com:8080/player_api.php?username=us+er&password=p%26ss&action=get_live_streams", a.apiUrl("get_live_streams"))
        assertEquals("http://h.com:8080/live/us+er/p%26ss/12.ts", a.liveUrl("12", "ts"))
        assertEquals("http://h.com:8080/series/us+er/p%26ss/7.mkv", a.episodeUrl("7", "mkv"))
    }

    @Test fun authStates() {
        val now = 1_700_000_000_000L
        val ok = XtreamParser.parseAuth(JsonValue.parse("""{"user_info":{"auth":1,"status":"Active","exp_date":"1800000000","max_connections":"2","allowed_output_formats":["m3u8","ts"]}}"""), now)
        assertEquals(1_800_000_000_000L, ok.expiresAt)
        assertEquals(2, ok.maxConnections)
        assertEquals(listOf("m3u8", "ts"), ok.allowedFormats)
        val unlimited = XtreamParser.parseAuth(JsonValue.parse("""{"user_info":{"auth":1,"status":"Active","exp_date":null}}"""), now)
        assertEquals(0L, unlimited.expiresAt)
        fun failsWith(json: String, word: String) {
            try { XtreamParser.parseAuth(JsonValue.parse(json), now); fail("expected failure") }
            catch (e: UserFacingException) { assertTrue(e.message, e.message!!.contains(word, ignoreCase = true)) }
        }
        failsWith("""{"user_info":{"auth":0}}""", "refused")
        failsWith("""{"user_info":{"auth":1,"status":"Expired","exp_date":"1600000000"}}""", "expired")
        failsWith("""{"user_info":{"auth":1,"status":"Active","exp_date":"1600000000"}}""", "expired")
        failsWith("""{"user_info":{"auth":1,"status":"Banned"}}""", "disabled")
        failsWith("""{"error":"x"}""", "Xtream")
        failsWith("""[]""", "Xtream")
    }

    @Test fun chooseLiveFormat() {
        assertEquals("ts", XtreamUrls.chooseLiveExt(LiveFormat.AUTO, emptyList()))
        assertEquals("m3u8", XtreamUrls.chooseLiveExt(LiveFormat.AUTO, listOf("m3u8")))
        assertEquals("ts", XtreamUrls.chooseLiveExt(LiveFormat.AUTO, listOf("M3U8", "TS")))
        assertEquals("m3u8", XtreamUrls.chooseLiveExt(LiveFormat.HLS, listOf("ts")))
    }

    @Test fun parsesCatalogueItems() {
        val cats = XtreamParser.parseCategories(JsonValue.parse("""[{"category_id":"5","category_name":"Sport"},{"category_id":6,"category_name":""}]"""))
        assertEquals("Sport", cats["5"])
        assertEquals("Other", cats["6"])
        val ch = XtreamParser.parseLive(JsonValue.parse("""{"num":3,"name":" Sky ","stream_id":101,"stream_icon":"i","epg_channel_id":"sky.uk","category_id":"5"}"""), "p", cats, "ts")!!
        assertEquals("Sky", ch.name); assertEquals("Sport", ch.group); assertEquals("101", ch.ref.id); assertEquals(3, ch.number)
        val noCat = XtreamParser.parseLive(JsonValue.parse("""{"name":"X","stream_id":"9","category_ids":[77]}"""), "p", cats, "ts")!!
        assertEquals("Live TV", noCat.group)
        assertNull(XtreamParser.parseLive(JsonValue.parse("""{"name":"no id"}"""), "p", cats, "ts"))
        val mv = XtreamParser.parseMovie(JsonValue.parse("""{"stream_id":"8","name":"Film (2020)","container_extension":"mkv","rating":"7.25"}"""), "p", cats)!!
        assertEquals("mkv", mv.ref.ext); assertEquals("2020", mv.year); assertEquals("7.3", mv.rating)
        val sr = XtreamParser.parseSeries(JsonValue.parse("""{"series_id":44,"name":"Show","cover":"c","releaseDate":"2019-05-01","rating":"8"}"""), "p", cats)!!
        assertEquals("44", sr.ref.id); assertEquals("2019", sr.year); assertEquals("8", sr.rating)
    }

    @Test fun seriesInfoObjectForm() {
        val json = """{"seasons":[{"season_number":1,"name":"Series One"}],"episodes":{"2":[{"id":"21","episode_num":"2","title":"B","container_extension":"mkv","info":{"duration":"00:45:10"}},{"id":"20","episode_num":1,"title":"A","info":{"duration_secs":"2700","movie_image":"img"}}],"1":[{"id":"10","episode_num":1,"title":"","info":[]}]}}"""
        val seasons = XtreamParser.parseSeriesInfo(JsonValue.parse(json), "p")
        assertEquals(listOf(1, 2), seasons.map { it.number })
        assertEquals("Series One", seasons[0].name)
        assertEquals("Season 2", seasons[1].name)
        assertEquals("Episode 1", seasons[0].episodes[0].title)
        assertEquals(listOf("20", "21"), seasons[1].episodes.map { it.ref.id })
        assertEquals(2700, seasons[1].episodes[0].durationSecs)
        assertEquals(2710, seasons[1].episodes[1].durationSecs)
        assertEquals("mkv", seasons[1].episodes[1].ref.ext)
        assertEquals(ContentKind.EPISODE, seasons[1].episodes[1].ref.kind)
    }

    @Test fun seriesInfoArrayForms() {
        val nested = XtreamParser.parseSeriesInfo(JsonValue.parse("""{"episodes":[[{"id":"1","episode_num":1}],[{"id":"2","episode_num":1}]]}"""), "p")
        assertEquals(listOf(1, 2), nested.map { it.number })
        val flat = XtreamParser.parseSeriesInfo(JsonValue.parse("""{"episodes":[{"id":"1","episode_num":1,"season":3},{"id":"2","episode_num":2,"season":3}]}"""), "p")
        assertEquals(1, flat.size); assertEquals(3, flat[0].number); assertEquals(2, flat[0].episodes.size)
        assertTrue(XtreamParser.parseSeriesInfo(JsonValue.parse("""{"episodes":null}"""), "p").isEmpty())
    }
}

class EpgTest {
    private val now = XmltvTime.parse("20250101120000 +0000")
    private val xml = """<?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE tv SYSTEM "xmltv.dtd">
        <tv>
          <channel id="BBC1.uk"><display-name>BBC One</display-name><display-name>BBC 1</display-name></channel>
          <channel id="itv.uk"><display-name>ITV 1 HD</display-name></channel>
          <channel id="unwanted"><display-name>Nobody</display-name></channel>
          <programme start="20250101110000 +0000" stop="20250101123000 +0000" channel="BBC1.uk"><title lang="en">News &amp; Weather</title><desc>Daily news</desc></programme>
          <programme start="20250101123000 +0000" stop="20250101130000 +0000" channel="BBC1.uk"><title>Next Show</title></programme>
          <programme start="20250101130000 +0100" stop="20250101140000 +0100" channel="itv.uk"><title>ITV Show</title></programme>
          <programme start="20250101120000 +0000" stop="20250101130000 +0000" channel="unwanted"><title>Hidden</title></programme>
          <programme start="20240101120000 +0000" stop="20240101130000 +0000" channel="BBC1.uk"><title>Too Old</title></programme>
        </tv>"""

    private val channels = listOf(
        Channel(MediaRef("p", ContentKind.LIVE, "1"), "UK: BBC One FHD", "UK", epgId = ""),
        Channel(MediaRef("p", ContentKind.LIVE, "2"), "ITV", "UK", epgId = "ITV.uk"),
        Channel(MediaRef("p", ContentKind.LIVE, "3"), "No Guide", "UK")
    )

    @Test fun timeParsing() {
        assertEquals(XmltvTime.parse("20250101120000 +0000"), XmltvTime.parse("20250101130000 +0100"))
        assertEquals(XmltvTime.parse("20250101120000"), XmltvTime.parse("202501011200"))
        assertEquals(0L, XmltvTime.parse("garbage"))
    }

    @Test fun normalizeNames() {
        assertEquals("bbcone", EpgMatcher.normalize("UK: BBC One FHD"))
        assertEquals("bbcone", EpgMatcher.normalize("|UK| BBC ONE HD"))
        assertEquals("itv1", EpgMatcher.normalize("ITV 1 HD"))
        assertEquals("skysportsmainevent", EpgMatcher.normalize("Sky Sports Main Event 4K"))
    }

    private fun parse(bytes: ByteArray) =
        XmltvParser(now).parse(ByteArrayInputStream(bytes), EpgMatcher.wantedPredicate(channels))

    @Test fun parsesFiltersAndMatches() {
        val epg = parse(xml.toByteArray())
        assertEquals(setOf("bbc1.uk", "itv.uk"), epg.programmes.keys)
        assertEquals(listOf("News & Weather", "Next Show"), epg.programmes["bbc1.uk"]!!.map { it.title })
        assertEquals("Daily news", epg.programmes["bbc1.uk"]!![0].description)
        val map = EpgMatcher.match(channels, epg)
        assertEquals("bbc1.uk", map["p|LIVE|1"])  // by display name
        assertEquals("itv.uk", map["p|LIVE|2"])   // by id, case-insensitive
        assertNull(map["p|LIVE|3"])
        val (cur, next) = EpgMatcher.nowNext(epg.programmes["bbc1.uk"], now)
        assertEquals("News & Weather", cur?.title)
        assertEquals("Next Show", next?.title)
        val (cur2, next2) = EpgMatcher.nowNext(epg.programmes["itv.uk"], now) // ITV show is 12:00-13:00 UTC
        assertEquals("ITV Show", cur2?.title)
        assertNull(next2)
    }

    @Test fun readsGzip() {
        val bos = ByteArrayOutputStream()
        GZIPOutputStream(bos).use { it.write(xml.toByteArray()) }
        assertEquals(3, parse(bos.toByteArray()).programmeCount)
    }

    @Test fun damagedGuideKeepsParsedProgrammes() {
        val broken = xml.replace("</tv>", "<programme start=\"bad").toByteArray()
        val epg = parse(broken)
        assertEquals(3, epg.programmeCount)
        assertTrue(epg.warning.isNotEmpty())
    }

    @Test fun invalidGuideFails() {
        try { parse("<html><body>not a guide".toByteArray()); fail() } catch (_: UserFacingException) { }
    }

    @Test fun nowNextBeforeFirstProgramme() {
        val list = listOf(Programme("c", now + 60_000, now + 120_000, "Later"))
        val (cur, next) = EpgMatcher.nowNext(list, now)
        assertNull(cur); assertEquals("Later", next?.title)
        assertEquals(Pair<Programme?, Programme?>(null, null), EpgMatcher.nowNext(emptyList(), now))
    }
}

class SafetyAndCodecTest {
    @Test fun redactsCredentials() {
        val s = Redact.text("GET http://h:8080/player_api.php?username=bob&password=secret1&action=x and http://h/live/bob/secret1/1.ts http://u:pw@h/x", listOf("secret1"))
        assertFalse(s.contains("secret1"))
        assertFalse(s.contains("bob"))
        assertFalse(s.contains("u:pw"))
        assertTrue(s.contains("action=x"))
    }

    @Test fun friendlyErrorsNeverLeakSecrets() {
        val msg = Errors.friendly(java.io.IOException("failed http://h/movie/bob/hunter22/1.mp4"), listOf("hunter22"))
        assertFalse(msg.contains("hunter22"))
        assertTrue(Errors.friendly(HttpStatusException(403)).contains("refused"))
        assertTrue(Errors.friendly(java.net.UnknownHostException("x")).contains("couldn't be found"))
    }

    @Test fun playlistsRoundTrip() {
        val p = listOf(
            Playlist("a", "My \"list\"", PlaylistType.XTREAM, "http://h:80", "u", "p&ss", "http://epg", 5L, 9L),
            Playlist("b", "File", PlaylistType.M3U_FILE, "b.m3u")
        )
        assertEquals(p, Codec.playlistsFromJson(Codec.playlistsToJson(p)))
    }

    @Test fun historyFavouritesSettingsRoundTrip() {
        val ref = MediaRef("p", ContentKind.EPISODE, "7", "mkv", "", "UA", "R")
        val h = listOf(WatchEntry(ref, "T", "S1 E2", "img", 1000L, 5000L, 77L, "p|SERIES|4"))
        assertEquals(h, Codec.historyFromJson(Codec.historyToJson(h)))
        val f = listOf(Favourite(ref, "T", "i", "g", 3L))
        assertEquals(f, Codec.favouritesFromJson(Codec.favouritesToJson(f)))
        val s = AppSettings("p", LiveFormat.HLS, false)
        assertEquals(s, Codec.settingsFromJson(Codec.settingsToJson(s)))
        assertEquals(AppSettings(), Codec.settingsFromJson("{}"))
    }

    @Test fun libraryHelpers() {
        val a = WatchEntry(MediaRef("p", ContentKind.LIVE, "1"), "A")
        val b = WatchEntry(MediaRef("p", ContentKind.LIVE, "2"), "B")
        val list = Library.upsertHistory(Library.upsertHistory(Library.upsertHistory(emptyList(), a), b), a.copy(title = "A2"))
        assertEquals(listOf("A2", "B"), list.map { it.title })
        val many = (1..100).fold(emptyList<WatchEntry>()) { acc, i -> Library.upsertHistory(acc, WatchEntry(MediaRef("p", ContentKind.LIVE, "$i"), "$i")) }
        assertEquals(Library.HISTORY_LIMIT, many.size)
        val fav = Favourite(MediaRef("p", ContentKind.MOVIE, "1"), "F")
        assertEquals(1, Library.toggleFavourite(emptyList(), fav).size)
        assertEquals(0, Library.toggleFavourite(listOf(fav), fav).size)
        assertTrue(Library.matches("Película Acción HD", "pelicula accion"))
        assertFalse(Library.matches("BBC One", "bbc two"))
        assertEquals(0L, Library.resumePosition(WatchEntry(MediaRef("p", ContentKind.MOVIE, "1"), "m", positionMs = 10_000, durationMs = 100_000)))
        assertEquals(60_000L, Library.resumePosition(WatchEntry(MediaRef("p", ContentKind.MOVIE, "1"), "m", positionMs = 60_000, durationMs = 100_000)))
        assertEquals(0L, Library.resumePosition(WatchEntry(MediaRef("p", ContentKind.MOVIE, "1"), "m", positionMs = 99_000, durationMs = 100_000)))
    }
}
