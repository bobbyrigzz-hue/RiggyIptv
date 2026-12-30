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

class ErrorsTest {
    @Test fun aConnectionThatEndsIsSaidInWords() {
        for (e in listOf(java.io.EOFException(), java.net.SocketException("Connection reset"), java.io.IOException("Unexpected end of file from server"), java.io.IOException("unexpected end of stream on http://x/..."), java.net.SocketException("Software caused connection abort")))
            assertEquals("The provider's server broke off the connection. Try again in a moment.", Errors.friendly(e))
        assertEquals("There's no internet connection. Check this device's network settings.", Errors.friendly(java.net.ConnectException("Network is unreachable")))
        assertEquals("Couldn't connect to the server. Check the address and port, or try again later.", Errors.friendly(java.net.ConnectException("Connection refused")))
        assertEquals("Network error: Strange", Errors.friendly(java.io.IOException("Strange")))
    }
}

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

    /** What is done by hand says the same as the expressions it took the place of, for a hundred thousand odd names. */
    @Test fun byHandIsTheSame() {
        val attr = Regex("([A-Za-z0-9_-]+)=\"([^\"]*)\"")
        val episode = Regex("""^(.*?)[\s._\-|:]*[Ss](\d{1,2})[\s._\-]*[Ee](\d{1,3})(?![\p{L}\p{N}_])(.*)$""")
        val year = Regex("""\((19|20)\d{2}\)""")
        val start = Regex("""^(\d{4}-\d{2}-\d{2})[ T](\d{2}):(\d{2})""")
        val r = java.util.Random(7)
        fun made(bits: List<String>) = buildString { repeat(1 + r.nextInt(9)) { append(bits[r.nextInt(bits.size)]) } }
        val names = listOf("S", "s", "E", "e", "S01", "s2", "E05", "e123", "E1234", "S123", " ", "  ", ".", "_", "-", "|", ":", "The Show", "x", "é", "(2024)", "(1999", "(2019)", "(1850)", "(20", ")", "7", "12", "ε", "&")
        val heads = listOf("tvg-id", "group-title", "=", "\"", "=\"", "\"", " ", ",", "a", "-1", "x_y", "News | UK", "é", "=\"\"", " tvg-logo=\"http://h/a.png\"", "URL-TVG")
        val times = listOf("2024-01-01", " ", "T", "20:05", ":00", "2024", "-", "1", "x", "20-05", "٢")
        repeat(100_000) {
            val n = made(names)
            assertEquals(n, year.find(n)?.value?.trim('(', ')').orEmpty(), M3uParser.yearOf(n))
            val a = episode.find(n)?.groupValues; val b = M3uParser.episode(n)
            assertEquals(n, a?.let { listOf(it[1], it[2].toInt(), it[3].toInt(), it[4]) }, b?.let { listOf(it.series, it.season, it.number, it.rest) })
            val h = made(heads)
            assertEquals(h, attr.findAll(h).associate { it.groupValues[1].lowercase() to it.groupValues[2].trim() }, M3uParser.attributes(h))
            val t = made(times)
            assertEquals(t, start.find(t.trim())?.let { "${it.groupValues[1]}:${it.groupValues[2]}-${it.groupValues[3]}" }.orEmpty(), Catchup.xtreamStartFromServer(t))
            assertEquals(java.security.MessageDigest.getInstance("SHA-1").digest(n.toByteArray()).take(10).joinToString("") { "%02x".format(it) }, stableId(n))
        }
    }

    @Test fun numbersAreTheSame() {
        val r = java.util.Random(3)
        val bits = listOf("1", "2", "0", "7", "12", ".", "-", "+", "e", "E", " ", "9.5")
        repeat(100_000) {
            val t = buildString { repeat(1 + r.nextInt(6)) { append(bits[r.nextInt(bits.size)]) } }
            assertEquals(t, t.toDoubleOrNull(), numberOf(t))
        }
        assertEquals(listOf(null, null, null, null, 6.8, 0.0, 10.0), listOf("", " ", "N/A", "8/10", " 6.8\n", "0", "10").map(::numberOf))
        assertEquals(7L, JsonValue.Str("7.9").long()); assertEquals(3L, JsonValue.Str("").long(3)); assertEquals(3.0, JsonValue.Str("?").double(3.0), 0.0)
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

    /** A VIP package is often made of channels that have a category of their own too. Panels tell that in several ways. */
    @Test fun thingsCanBeInSeveralCategories() {
        val cats = XtreamParser.parseCategories(JsonValue.parse("""[{"category_id":"9","category_name":"VIP| UK"},{"category_id":"5","category_name":"Sport"},{"category_id":6,"category_name":"News"},{"category_id":"7","category_name":"VIP| EMPTY"}]"""))
        fun live(s: String) = XtreamParser.parseLive(JsonValue.parse(s), "p", cats, "ts")!!
        fun groups(c: Channel) = listOf(c.group) + c.also
        assertEquals(listOf("Sport", "VIP| UK"), groups(live("""{"stream_id":1,"category_id":"5","category_ids":[5,9]}""")))
        assertEquals("the number may be a list", listOf("Sport", "VIP| UK"), groups(live("""{"stream_id":1,"category_id":"[5,9]"}""")))
        assertEquals(listOf("Sport", "VIP| UK"), groups(live("""{"stream_id":1,"category_id":5,"category_ids":"[\"5\",\"9\"]"}""")))
        assertEquals("only the list", listOf("News", "VIP| UK"), groups(live("""{"stream_id":1,"category_id":null,"category_ids":["6","9"]}""")))
        assertEquals("an unknown number is passed over", listOf("VIP| UK"), groups(live("""{"stream_id":1,"category_id":"77","category_ids":[77,9]}""")))
        assertEquals(listOf("Sport"), groups(live("""{"stream_id":1,"category_id":"5","category_ids":[5]}""")))
        assertEquals("an unknown number alone", listOf("Live TV"), groups(live("""{"stream_id":1,"category_id":"12"}""")))

        val lines = listOf("""{"stream_id":1,"name":"A","category_id":"5"}""", """{"stream_id":2,"name":"B","category_id":"6"}""", """{"stream_id":1,"name":"A","category_id":"9"}""", """{"stream_id":1,"name":"A","category_id":"9"}""").map(::live)
        val once = XtreamParser.onceLive(lines)
        assertEquals("a line for every category is one channel", listOf(listOf("Sport", "VIP| UK"), listOf("News")), once.map(::groups))
        val used = tally(once, { it.group }, { it.also })
        assertEquals(mapOf("Sport" to 1, "VIP| UK" to 1, "News" to 1), used)
        assertEquals("in the provider's order, without the empty ones", listOf("VIP| UK", "Sport", "News"), XtreamParser.filled(cats, used, once.asSequence().map { it.group }))
        val shelves = shelved(once, { it.group }, { it.also })
        assertEquals(listOf("1"), shelves["VIP| UK"]!!.map { it.ref.id })
        assertTrue(once[0].isIn("VIP| UK") && once[0].isIn("Sport") && !once[0].isIn("News"))
        val film = XtreamParser.parseMovie(JsonValue.parse("""{"stream_id":"8","name":"Film","category_ids":[6,9]}"""), "p", cats)!!
        assertEquals("News" to listOf("VIP| UK"), film.group to film.also)
        val show = XtreamParser.parseSeries(JsonValue.parse("""{"series_id":"8","name":"Show","category_id":"6","category_ids":[6,9]}"""), "p", cats)!!
        assertEquals("News" to listOf("VIP| UK"), show.group to show.also)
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
        assertEquals(listOf(-90, 0, 720), Codec.playlistsFromJson(Codec.playlistsToJson(listOf(p[0].copy(guideShift = -90), p[0], p[0].copy(guideShift = 5_000)))).map { it.guideShift })
        assertEquals(p, Codec.playlistsFromJson(Codec.playlistsToJson(p)))
    }

    @Test fun historyFavouritesSettingsRoundTrip() {
        val ref = MediaRef("p", ContentKind.EPISODE, "7", "mkv", "", "UA", "R")
        val h = listOf(WatchEntry(ref, "T", "S1 E2", "img", 1000L, 5000L, 77L, "p|SERIES|4"))
        assertEquals(h, Codec.historyFromJson(Codec.historyToJson(h)))
        val f = listOf(Favourite(ref, "T", "i", "g", 3L))
        assertEquals(f, Codec.favouritesFromJson(Codec.favouritesToJson(f)))
        val s = AppSettings("p", LiveFormat.HLS, false, AppLayout.CLASSIC)
        assertEquals(s, Codec.settingsFromJson(Codec.settingsToJson(s)))
        for (x in listOf(s.copy(matchPace = true, plainSound = true, picture = PictureSize.STRETCHED), s.copy(evenSound = true, autoplayNext = false, openLast = true, newsRead = "2.4?"), s.copy(weather = false, town = "Paphos|34.7|32.4", use24h = true))) assertEquals(x, Codec.settingsFromJson(Codec.settingsToJson(x)))
        assertEquals(AppSettings(), Codec.settingsFromJson("{}"))
    }

    @Test fun lipsAndWords() {
        var s = AppSettings().withLips(null, 150).withLips("p|LIVE|7", -50)
        assertEquals(150 to -50, s.lips to s.lipsOf["p|LIVE|7"])
        assertEquals(s, Codec.settingsFromJson(Codec.settingsToJson(s)))
        assertEquals("back to nothing isn't kept", emptyMap<String, Int>(), s.withLips("p|LIVE|7", 0).lipsOf)
        assertEquals(MOST_LIPS to -MOST_LIPS, s.withLips(null, 99_999).lips to s.withLips(null, -99_999).lips)
        for (i in 0 until 400) s = s.withLips("c$i", 50 + i)
        assertEquals(300, s.lipsOf.size); assertEquals("the newest stay", 449, s.lipsOf["c399"]); assertEquals(null, s.lipsOf["c10"])
        assertEquals("p|LIVE|7", soundKey(MediaRef("p", ContentKind.CATCHUP, "7|2026-01-01:20-00|60"), ""))
        assertEquals("p|SERIES|3", soundKey(MediaRef("p", ContentKind.EPISODE, "9"), "p|SERIES|3")); assertEquals("p|MOVIE|9", soundKey(MediaRef("p", ContentKind.MOVIE, "9"), ""))
        assertEquals(listOf("150 ms later", "50 ms sooner", "as it comes"), listOf(lipsText(150), lipsText(-50), lipsText(0)))
    }

    @Test fun languages() {
        var s = AppSettings(soundIn = "el", words = WordSize.LARGE, wordsBoxed = true).withSubtitles("p|SERIES|3", SubtitleChoice("en", "SDH | loud")).withSubtitles("p|MOVIE|9", SubtitleChoice())
        assertEquals(s, Codec.settingsFromJson(Codec.settingsToJson(s)))
        assertEquals(SubtitleChoice("en", "SDH | loud"), SubtitleChoice.load(s.subtitlesOf.getValue("p|SERIES|3")))
        assertEquals("on, though nobody says in which language", SubtitleChoice("", ""), SubtitleChoice.load(s.subtitlesOf.getValue("p|MOVIE|9")))
        assertEquals("off again", setOf("p|SERIES|3"), s.withSubtitles("p|MOVIE|9", null).subtitlesOf.keys)
        for (i in 0 until 400) s = s.withSubtitles("c$i", SubtitleChoice("en"))
        assertEquals(300, s.subtitlesOf.size); assertTrue("c399" in s.subtitlesOf && "c10" !in s.subtitlesOf)
        assertEquals(listOf("Greek", "English", "Portuguese", "qqx"), listOf("el", "en", "pt-BR", "qqx").map(::languageName))
        assertEquals(WordSize.NORMAL, Codec.settingsFromJson("""{"words":"HUGE"}""").words)
    }

    @Test fun libraryHelpers() {
        val a = WatchEntry(MediaRef("p", ContentKind.LIVE, "1"), "A")
        val b = WatchEntry(MediaRef("p", ContentKind.LIVE, "2"), "B")
        val list = Library.upsertHistory(Library.upsertHistory(Library.upsertHistory(emptyList(), a), b), a.copy(title = "A2"))
        assertEquals(listOf("A2", "B"), list.map { it.title })
        val many = (1..100).fold(emptyList<WatchEntry>()) { acc, i -> Library.upsertHistory(acc, WatchEntry(MediaRef("p", ContentKind.LIVE, "$i"), "$i")) }
        assertEquals("the last forty channels", 40, many.size)
        val fav = Favourite(MediaRef("p", ContentKind.MOVIE, "1"), "F")
        assertEquals(1, Library.toggleFavourite(emptyList(), fav).size)
        assertEquals(0, Library.toggleFavourite(listOf(fav), fav).size)
        // Channels are put in another order; the film and the other playlist's channel between them stay where they are.
        fun f(p: String, k: ContentKind, id: String) = Favourite(MediaRef(p, k, id), id)
        val mixed = listOf(f("p", ContentKind.LIVE, "a"), f("p", ContentKind.MOVIE, "m"), f("p", ContentKind.LIVE, "b"), f("q", ContentKind.LIVE, "a"), f("p", ContentKind.LIVE, "c"))
        assertEquals(listOf("c", "m", "a", "a", "b"), Library.inOrder(mixed, listOf("p|LIVE|c", "p|LIVE|a", "p|LIVE|b")).map { it.title })
        assertEquals("one that's gone, and one twice", listOf("b", "m", "a", "a", "c"), Library.inOrder(mixed, listOf("p|LIVE|b", "p|LIVE|x", "p|LIVE|a", "p|LIVE|b")).map { it.title })
        assertEquals(mixed, Library.inOrder(mixed, emptyList()))
        assertEquals(setOf("p", "q"), Codec.settingsFromJson(Codec.settingsToJson(AppSettings(ownOrder = setOf("p", "q")))).ownOrder)
        assertTrue(Library.matches("Película Acción HD", "pelicula accion"))
        assertFalse(Library.matches("BBC One", "bbc two"))
        assertEquals(0L, Library.resumePosition(WatchEntry(MediaRef("p", ContentKind.MOVIE, "1"), "m", positionMs = 10_000, durationMs = 100_000)))
        assertEquals(60_000L, Library.resumePosition(WatchEntry(MediaRef("p", ContentKind.MOVIE, "1"), "m", positionMs = 60_000, durationMs = 100_000)))
        assertEquals(0L, Library.resumePosition(WatchEntry(MediaRef("p", ContentKind.MOVIE, "1"), "m", positionMs = 99_000, durationMs = 100_000)))
    }
}

class CatchupTest {
    private val utc = java.util.TimeZone.getTimeZone("UTC")
    private fun at(s: String) = java.text.SimpleDateFormat("yyyy-MM-dd HH:mm", java.util.Locale.US).apply { timeZone = utc }.parse(s)!!.time

    @Test fun base64Titles() {
        assertEquals("BBC News at Six", Base64Text.decodeIfEncoded("QkJDIE5ld3MgYXQgU2l4"))
        assertEquals("Café – Ç", Base64Text.decodeIfEncoded(java.util.Base64.getEncoder().encodeToString("Café – Ç".toByteArray())))
        assertEquals("Plain title", Base64Text.decodeIfEncoded("Plain title"))
        assertEquals("Dune", Base64Text.decodeIfEncoded("Dune"))
        assertEquals("", Base64Text.decodeIfEncoded(""))
    }

    @Test fun xtreamStartFormats() {
        assertEquals("2024-01-01:20-05", Catchup.xtreamStartFromServer("2024-01-01 20:05:00"))
        assertEquals("", Catchup.xtreamStartFromServer("nonsense"))
        assertEquals("2024-07-01:21-00", Catchup.xtreamStartFor(at("2024-07-01 20:00"), "Europe/London"))
        assertEquals("2024-01-01:20-00", Catchup.xtreamStartFor(at("2024-01-01 20:00"), "Europe/London"))
        assertEquals("2024-01-01:20-00", Catchup.xtreamStartFor(at("2024-01-01 20:00"), "UTC"))
    }

    @Test fun parsesLiveArchiveAndEpgTable() {
        val ch = XtreamParser.parseLive(JsonValue.parse("""{"name":"BBC","stream_id":5,"tv_archive":1,"tv_archive_duration":"7"}"""), "p", emptyMap(), "ts")!!
        assertEquals(7, ch.catchupDays); assertEquals("xc", ch.catchupType); assertTrue(ch.hasCatchup)
        val none = XtreamParser.parseLive(JsonValue.parse("""{"name":"X","stream_id":6,"tv_archive":0}"""), "p", emptyMap(), "ts")!!
        assertFalse(none.hasCatchup)
        val json = """{"epg_listings":[
          {"title":"QkJDIE5ld3M=","description":"RGFpbHkgbmV3cw==","start":"2024-01-01 18:00:00","start_timestamp":"1704132000","stop_timestamp":"1704135600","has_archive":1},
          {"title":"Plain","description":"","start":"2024-01-01 17:00:00","start_timestamp":"1704128400","stop_timestamp":"1704132000","has_archive":0},
          {"title":"Broken","start_timestamp":"0","stop_timestamp":"0"}]}"""
        val list = XtreamParser.parseEpgTable(JsonValue.parse(json), "bbc")
        assertEquals(listOf("Plain", "BBC News"), list.map { it.title })
        assertEquals("Daily news", list[1].description)
        assertTrue(list[1].hasArchive); assertFalse(list[0].hasArchive)
        assertEquals("2024-01-01:18-00", list[1].serverStart)
        val auth = XtreamParser.parseAuth(JsonValue.parse("""{"user_info":{"auth":1,"status":"Active"},"server_info":{"timezone":"Europe/London"}}"""))
        assertEquals("Europe/London", auth.serverTimezone)
    }

    @Test fun timeshiftUrl() {
        val a = XtreamAccount("http://h:8080", "u", "p")
        assertEquals("http://h:8080/timeshift/u/p/60/2024-01-01:20-00/5.ts", a.timeshiftUrl("5", "2024-01-01:20-00", 60))
        assertEquals(60, Catchup.durationMinutes(Programme("c", 0, 3_600_000, "t")))
        assertEquals(46, Catchup.durationMinutes(Programme("c", 0, 45 * 60_000 + 1, "t")))
    }

    @Test fun watchableRules() {
        val now = at("2024-01-10 12:00")
        val past = Programme("c", at("2024-01-09 20:00"), at("2024-01-09 21:00"), "p", hasArchive = false)
        val onNow = Programme("c", at("2024-01-10 11:30"), at("2024-01-10 12:30"), "n")
        val future = Programme("c", at("2024-01-10 13:00"), at("2024-01-10 14:00"), "f")
        val tooOld = Programme("c", at("2024-01-01 20:00"), at("2024-01-01 21:00"), "o")
        assertTrue(Catchup.isWatchable(past, 7, now, trustArchiveFlag = false))
        assertFalse(Catchup.isWatchable(past, 7, now, trustArchiveFlag = true))
        assertTrue(Catchup.isWatchable(past.copy(hasArchive = true), 7, now, trustArchiveFlag = true))
        assertTrue(Catchup.isWatchable(onNow, 7, now, trustArchiveFlag = true))
        assertFalse(Catchup.isWatchable(future, 7, now, false))
        assertFalse(Catchup.isWatchable(tooOld, 7, now, false))
        assertFalse(Catchup.isWatchable(past, 0, now, false))
    }

    @Test fun skippingInRecordings() {
        assertEquals(3_600_000L, Catchup.lengthMs("5|2024-01-01:23-30|60|2024-01-02:01-30", false))
        assertEquals(1_800_000L, Catchup.lengthMs("ch|5|1000000|2800000", true))
        assertEquals(0L, Catchup.lengthMs("5", false))
        assertEquals("2024-01-02:00-15", Catchup.moveStart("2024-01-01:23-30", 45))
        assertEquals("5|2024-01-02:00-15|15|2024-01-02:02-15", Catchup.later("5|2024-01-01:23-30|60|2024-01-02:01-30", 45))
        assertEquals("5|2024-01-01:23-30|60", Catchup.later("5|2024-01-01:23-30|60", 0))
    }

    @Test fun hiddenCategories() {
        fun ch(id: String, g: String, vararg also: String) = Channel(MediaRef("p", ContentKind.LIVE, id), id, g, also = also.toList())
        val l = LiveLibrary(listOf(ch("1", "UK"), ch("2", "DE"), ch("3", "DE", "VIP"), ch("4", "FR", "DE")), listOf("UK", "DE", "FR", "VIP"))
        assertTrue(l.without(emptySet()) === l)
        l.without(setOf("DE")).let { x -> assertEquals(listOf("1", "3", "4"), x.channels.map { it.name }); assertEquals(listOf("UK", "FR", "VIP"), x.groups) }
        l.without(setOf("DE", "FR", "UK", "VIP")).let { x -> assertTrue(x.channels.isEmpty() && x.groups.isEmpty()) }
        assertEquals(4, l.without(setOf("nothing like it")).channels.size)
    }

    @Test fun whenAnAccountRunsOut() {
        val old = java.util.TimeZone.getDefault(); val tongue = java.util.Locale.getDefault()
        try {
            java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("Asia/Nicosia")); java.util.Locale.setDefault(java.util.Locale.UK)
            val now = 1_798_408_800_000L // 28 December 2026, 00:00
            val h = 3_600_000L
            assertNull(XtreamParser.ending(0, now)); assertNull(XtreamParser.ending(now + 8 * 24 * h, now))
            assertEquals("Your subscription ends in 7 days, on 4 January.", XtreamParser.ending(now + 7 * 24 * h, now))
            assertEquals("Your subscription ends in 2 days, on 30 December.", XtreamParser.ending(now + 49 * h, now))
            assertEquals("Your subscription ends tomorrow.", XtreamParser.ending(now + 25 * h, now)); assertEquals("Your subscription ends tomorrow.", XtreamParser.ending(now + 25 * h, now + 23 * h))
            assertEquals("Your subscription ends today.", XtreamParser.ending(now + 23 * h, now))
            assertEquals("Your subscription ended on 27 December. Your provider can renew it.", XtreamParser.ending(now - h, now))
        } finally { java.util.TimeZone.setDefault(old); java.util.Locale.setDefault(tongue) }
        assertTrue(XtreamParser.isEverything(1, 1)); assertFalse(XtreamParser.isEverything(1, 2)); assertTrue(XtreamParser.isEverything(80, 100)); assertFalse(XtreamParser.isEverything(30, 100)); assertFalse(XtreamParser.isEverything(5, 0))
    }

    @Test fun namesAreOneLine() {
        for ((a, b) in listOf("" to "", "  " to "", "A" to "A", " A B " to "A B", "Line\nBreak" to "Line Break", "A\t\tB" to "A B", "A  B   C\r\n" to "A B C", "ΕΡΤ 1" to "ΕΡΤ 1", "\n" to "")) assertEquals(b, oneLine(a))
        assertEquals("Channel 7", XtreamParser.parseLive(JsonValue.parse("""{"stream_id":7,"name":" \n "}"""), "p", emptyMap(), "ts")!!.name)
    }

    @Test fun aWebPageIsNoPlaylist() {
        val page = "<!DOCTYPE html>\n<html><head><title>Login</title>\n<link href=\"https://example.com/a.css\">\n</head><body>\nYour account has expired.\nSee https://example.com/renew\n</body></html>"
        assertEquals(0, M3uParser.parse(page).entries.size); assertEquals(0, M3uParser.parse("Not found").entries.size); assertEquals(0, M3uParser.parse("{\"error\":\"http://x\"}").entries.size)
        // A list of nothing but addresses is one, and after a title anything counts.
        assertEquals(listOf("a.ts", "b.ts"), M3uParser.parse("http://h/a.ts\nudp://@239.0.0.1:1234/b.ts\n\n").entries.map { it.name })
        assertEquals("live/1.ts", M3uParser.parse("#EXTM3U\n#EXTINF:-1,One\nlive/1.ts\nrubbish").entries.single().url)
    }

    @Test fun m3uCatchupUrls() {
        val start = at("2024-01-01 20:00"); val stop = at("2024-01-01 21:00"); val now = at("2024-01-02 09:00")
        val s = start / 1000; val e = stop / 1000; val n = now / 1000
        assertEquals("http://h/ch.m3u8?utc=$s&lutc=$n", Catchup.m3uUrl("http://h/ch.m3u8", "shift", "", start, stop, now))
        assertEquals("http://h/ch.m3u8?t=1&utc=$s&lutc=$n", Catchup.m3uUrl("http://h/ch.m3u8?t=1", "", "", start, stop, now))
        assertEquals("http://h/ch.m3u8?start=$s&end=$e&d=60", Catchup.m3uUrl("http://h/ch.m3u8", "append", "?start={utc}&end=\${end}&d={duration:60}", start, stop, now))
        assertEquals("http://arch/2024/01/01/20-00-00.ts?o=${(n - s)}", Catchup.m3uUrl("http://h/ch", "default", "http://arch/{Y}/{m}/{d}/{H}-{M}-{S}.ts?o={offset}", start, stop, now))
        assertEquals("http://h:80/timeshift/u/p/60/2024-01-01:20-00/77.ts", Catchup.m3uUrl("http://h:80/live/u/p/77.ts", "xc", "", start, stop, now))
        assertEquals("http://fl/ch/index-$s-3600.m3u8", Catchup.m3uUrl("http://fl/ch/index.m3u8", "flussonic", "", start, stop, now))
        assertEquals("http://fl/ch/timeshift_abs-$s.ts", Catchup.m3uUrl("http://fl/ch/mpegts", "flussonic", "", start, stop, now))
    }

    @Test fun m3uCatchupAttributes() {
        val text = """#EXTM3U catchup="shift" catchup-days="3"
            #EXTINF:-1 tvg-id="a",Header Default
            http://h/a.m3u8
            #EXTINF:-1 catchup="default" catchup-days="7" catchup-source="?u={utc}",Own
            http://h/b.m3u8
            #EXTINF:-1 timeshift="2",Timeshift Attr
            http://h/c.m3u8
        """.trimIndent()
        val ch = M3uParser.toLibrary("p", M3uParser.parse(text)).live.channels
        assertEquals(listOf(3, 7, 2), ch.map { it.catchupDays })
        assertEquals(listOf("shift", "default", "shift"), ch.map { it.catchupType })
        assertEquals("?u={utc}", ch[1].catchupSource)
        val plain = M3uParser.toLibrary("p", M3uParser.parse("#EXTM3U\n#EXTINF:-1,X\nhttp://h/x\n")).live.channels[0]
        assertFalse(plain.hasCatchup)
    }
}

class PairingTest {
    @Test fun base64UrlMatchesJdk() {
        val r = java.util.Random(1)
        for (n in 0..70) {
            val b = ByteArray(n).also { r.nextBytes(it) }
            assertEquals(java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(b), Base64Url.encode(b))
            assertTrue(Base64Text.decode(Base64Url.encode(b))?.contentEquals(b) ?: (n == 0))
        }
    }

    @Test fun identityLinkAndRoundTrip() {
        val id = Pairing.generate()
        assertTrue(Regex("^RIG-[2-9A-HJ-NP-Z]{4}-[2-9A-HJ-NP-Z]{4}$").matches(id.deviceCode))
        assertEquals(65, id.publicKeyRaw.size)
        val link = Pairing.link("https://u.github.io/R/add/", id)
        assertTrue(link.startsWith("https://u.github.io/R/add/#t=${id.topic}&k="))
        val msg = Pairing.encryptFor(id.publicKeyRaw, """{"type":"xtream","name":"TV","server":"http://h:80","username":"u","password":"p"}""")
        val pl = Pairing.parsePlaylist(Pairing.decrypt(id, msg))
        assertEquals("http://h:80", pl.server)
        try { Pairing.decrypt(Pairing.generate(), msg); fail("other TV must not decrypt") } catch (_: Exception) { }
        val (restored, since) = Pairing.identityFromJson(Pairing.identityToJson(id, "xyz"))!!
        assertEquals(id.topic, restored.topic); assertEquals("xyz", since)
        assertEquals(pl, Pairing.parsePlaylist(Pairing.decrypt(restored, msg)))
    }

    @Test fun rejectsBadPlaylists() {
        for (bad in listOf("""{"type":"ftp"}""", """{"type":"xtream","server":"h"}""", """{"type":"m3u","url":"not a url"}""")) {
            try { Pairing.parsePlaylist(bad); fail(bad) } catch (_: UserFacingException) { }
        }
        assertEquals("m3u", Pairing.parsePlaylist("""{"type":"M3U","url":"https://a/b.m3u"}""").type)
        val along = Pairing.parsePlaylist("""{"type":"m3u","url":"https://a/b.m3u","fav":{"live":"12,7, 12,","movie":"","series":"x9"}}""")
        assertEquals("favourites from the app on a phone", mapOf(ContentKind.LIVE to listOf("12", "7"), ContentKind.SERIES to listOf("x9")), along.favourites)
        assertFalse(along.ownOrder); assertTrue("in their own order", Pairing.parsePlaylist("""{"type":"m3u","url":"https://a/b.m3u","order":true,"fav":{"live":"3,1"}}""").ownOrder)
        assertEquals("and none from the page", emptyMap<ContentKind, List<String>>(), Pairing.parsePlaylist("""{"type":"m3u","url":"https://a/b.m3u"}""").favourites)
    }
}
