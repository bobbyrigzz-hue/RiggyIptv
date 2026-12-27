package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File
import java.io.RandomAccessFile
import java.util.GregorianCalendar
import java.util.TimeZone

class GuideTest {
    private fun file() = File.createTempFile("guide", ".bin").apply { deleteOnExit() }
    private val now = 1_766_840_400_000L

    @Test fun comesBackAsItWas() {
        val f = file()
        val w = GuideWriter(f)
        w.channel("bbc1.uk", listOf("BBC One", "BBC 1"))
        w.channel("empty.uk", listOf("Nothing on"))
        // Not in order, and the channels mixed.
        w.add("bbc1.uk", now + 3_600_000, now + 7_200_000, "Late News", "What happened today.")
        w.add("ert.gr", now, now + 1_800_000, "Ειδήσεις", "")
        w.add("bbc1.uk", now, now + 3_600_000, "Film", "A ferry, a storm & a secret: “Θάλασσα”.")
        w.add("bbc1.uk", now - 3_600_000, now, "Late News", "Early.")
        w.finish(now, 42, "Some were left out.")
        val g = GuideFile.open(f)!!
        assertEquals(42, g.key); assertEquals(now, g.madeAt); assertEquals(now + 7_200_000, g.until)
        val d = g.toData()
        assertEquals(4, d.programmeCount); assertEquals("Some were left out.", d.warning)
        val bbc = d.programmes["bbc1.uk"]!!
        assertEquals(listOf("Late News", "Film", "Late News"), bbc.map { it.title })
        assertEquals(listOf(now - 3_600_000, now, now + 3_600_000), bbc.map { it.start })
        assertEquals("A ferry, a storm & a secret: “Θάλασσα”.", d.about(bbc[1])); assertEquals("Early.", d.about(bbc[0]))
        assertEquals("Ειδήσεις", d.programmes["ert.gr"]!!.single().title); assertEquals("", d.about(d.programmes["ert.gr"]!!.single()))
        assertEquals(bbc[1], d.programmes["bbc1.uk"]!![1])
        assertTrue("ert.gr" in d.programmes); assertNull(d.programmes["itv.uk"]); assertNull(d.programmes["empty.uk"])
        assertEquals(mapOf("bbc1.uk" to listOf("BBC One", "BBC 1")), d.channelNames.toMap())
        assertEquals("Film" to "Late News", EpgMatcher.nowNext(bbc, now + 1).let { it.first?.title to it.second?.title })
        assertEquals(listOf("Film"), EpgMatcher.inWindow(bbc, now + 1, now + 2).map { it.title })
        assertEquals(3, EpgMatcher.inWindow(bbc, now - 1, now + 3_600_001).size)
    }

    @Test fun whatIsOnIsFound() {
        val f = file(); val h = 3_600_000L
        val w = GuideWriter(f)
        val titles = listOf("Match of the Day", "MATCH: Arsenal v Chelsea", "Ποδόσφαιρο: ΑΠΟΕΛ", "Amélie", "News", "", "The Match Point")
        for (c in 0 until 300) for (k in -30 until 90) w.add("c$c", now + k * h, now + (k + 1) * h, titles[(c + k + 30) % 7], "")
        w.finish(now, 1, "")
        val d = GuideFile.open(f)!!.toData()
        val plain = EpgData(d.programmes.entries.associate { it.key to it.value.toList() }, emptyMap())
        val ids = (0 until 300).map { "c$it" } + "none"
        for (q in listOf("match", "Match  DAY", "arsenal", "αποελ", "ΠΟΔΟΣΦΑΙΡΟ απ", "amelie", "Amélie", "zzz", "v", "match point", "é")) for ((a, z) in listOf(0L to 48 * h, h / 2 to 3 * h, -5 * h to 1L, 200 * h to 300 * h)) {
            val x = d.find(ids, q, now + a, now + z); val y = plain.find(ids, q, now + a, now + z)
            assertEquals("$q $a $z", y.map { Triple(it.channelId, it.start, it.title) }, x.map { Triple(it.channelId, it.start, it.title) })
        }
        assertEquals(300 * 48 * 3 / 7, d.find(ids, "match", now, now + 48 * h).size, 60)
        assertTrue(d.find(ids, "", now, now + 48 * h).isEmpty()); assertTrue(d.find(ids, "match", now, now + 48 * h) { false }.isEmpty())
        // As large as they come: 200,000 programmes, half of them with a title of their own.
        val big = GuideWriter(f); val r = java.util.Random(3)
        for (c in 0 until 4_000) for (k in 0 until 50) big.add("c$c", now + k * h, now + (k + 1) * h, if (r.nextBoolean()) "Film number ${c * 50 + k} Of The Night" else titles[r.nextInt(5)], "")
        big.finish(now, 1, "")
        val g = GuideFile.open(f)!!.toData(); val all = (0 until 4_000).map { "c$it" }
        val t = System.nanoTime(); val n = g.find(all, "arsenal", now, now + 48 * h).size
        println("200000 programmes looked through in ${(System.nanoTime() - t) / 1_000_000} ms, $n found")
        assertTrue(n > 15_000)
    }
    private fun assertEquals(a: Int, b: Int, within: Int) = assertTrue("$a, $b", kotlin.math.abs(a - b) <= within)

    @Test fun theSameTwiceAndOneIntoTheNext() {
        val f = file()
        val w = GuideWriter(f)
        w.add("b", now, now + 7_200_000, "Too long", "")
        w.add("a", now, now + 3_600_000, "First", "One"); w.add("a", now + 3_600_000, now + 7_200_000, "Second", "Two")
        w.add("a", now, now + 3_600_000, "First", "One"); w.add("a", now + 3_600_000, now + 7_200_000, "Second", "Two")
        w.add("b", now + 3_600_000, now + 5_400_000, "Next", ""); w.add("b", now + 5_400_000, now + 5_400_000 + 60_000, "Last", "")
        w.finish(now, 1, "")
        val d = GuideFile.open(f)!!.toData()
        assertEquals(5, d.programmeCount)
        assertEquals(listOf("First" to now + 3_600_000, "Second" to now + 7_200_000), d.programmes["a"]!!.map { it.title to it.stop })
        assertEquals(listOf("Too long" to now + 3_600_000, "Next" to now + 5_400_000, "Last" to now + 5_460_000), d.programmes["b"]!!.map { it.title to it.stop })
        assertEquals(listOf("One", "Two"), d.programmes["a"]!!.map { d.about(it) })
    }

    @Test fun textsAsTheyAreMeant() {
        val x = """<tv><programme start="20251227130000 +0000" stop="20251227140000 +0000" channel="A"><title>Tom &amp;amp; Jerry&amp;#39;s
              big   day &amp;unknown; AT&amp;T</title><desc>Line one
two &lt;b&gt;</desc></programme></tv>"""
        val d = XmltvParser(now).parse(ByteArrayInputStream(x.toByteArray()), { _, _ -> true })
        val p = d.programmes["a"]!!.single()
        assertEquals("Tom & Jerry's big day &unknown; AT&T", p.title); assertEquals("Line one\ntwo <b>", p.description)
    }

    /** The same examples as in the iPhone app's tests. */
    @Test fun namesInAnyLetters() {
        for ((a, b) in listOf("UK: BBC One HD" to "bbcone", "|UK| BBC One" to "bbcone", "[UK] BBC 1 FHD" to "bbc1", "UK - ITV 2 +1" to "itv2plus1", "uk| sky sports  f1 ᵁᴴᴰ" to "skysportsf1", "A&E" to "aande",
            "4K" to "", "  " to "", "GR: ΕΡΤ1 HD" to "ερτ1", "ΑΝΤ1" to "αντ1", "Тнт" to "тнт", "Canal Física" to "canalfisica", "TRT 1 ᴴᴰ" to "trt1", "US-A" to "usa", "DAZN 1" to "dazn1", "العربية" to "العربية", "|| x" to "x",
            "abc:def" to "def", "abcd:def" to "abcddef")) assertEquals(a, b, EpgMatcher.normalize(a))
    }

    @Test fun aLargeGuideGoesThroughTheFile() {
        val f = file()
        val x = StringBuilder("<?xml version=\"1.0\"?><tv>")
        val channels = (1..300).map { Channel(MediaRef("p", ContentKind.LIVE, "$it"), "UK: Channel $it HD", "UK", epgId = if (it % 2 == 0) "ch$it" else "") }
        for (i in 1..320) x.append("<channel id=\"CH$i\"><display-name>Channel $i</display-name></channel>")
        fun t(ms: Long) = java.text.SimpleDateFormat("yyyyMMddHHmmss Z").apply { timeZone = TimeZone.getTimeZone("GMT+2") }.format(java.util.Date(ms))
        for (i in 1..320) for (k in -2..20) x.append("<programme start=\"${t(now + k * 1_800_000L)}\" stop=\"${t(now + (k + 1) * 1_800_000L)}\" channel=\"ch$i\"><title>Show ${k % 5}</title><desc>Number $k on $i.</desc></programme>")
        x.append("</tv>")
        val w = GuideWriter(f)
        val left = XmltvParser(now).parse(ByteArrayInputStream(x.toString().toByteArray()), EpgMatcher.wantedPredicate(channels), w)
        assertEquals("", left.warning); assertEquals(0, left.programmeCount)
        w.finish(now, 1, left.warning)
        val d = GuideFile.open(f)!!.toData()
        assertEquals(300 * 23, d.programmeCount)
        val map = EpgMatcher.match(channels, d)
        assertEquals(300, map.size); assertEquals("ch7", map["p|LIVE|7"])
        val (cur, next) = EpgMatcher.nowNext(d.programmes["ch7"], now + 1000)
        assertEquals("Show 0", cur?.title); assertEquals("Number 0 on 7.", d.about(cur!!)); assertEquals(now + 1_800_000, next?.start)
        assertEquals(d.until, now + 21 * 1_800_000L)
    }

    @Test fun damagedFilesAreRefused() {
        val f = file()
        assertNull(GuideFile.open(f))
        f.writeBytes(ByteArray(500) { 7 }); assertNull(GuideFile.open(f))
        GuideWriter(f).apply { add("a", now, now + 1000, "T", ""); finish(now, 0, "") }
        assertNotNull(GuideFile.open(f))
        RandomAccessFile(f, "rw").use { it.setLength(it.length() - 3) }
        assertNull(GuideFile.open(f))
        assertNull(GuideFile.open(File("/nowhere/at/all")))
        // Written but not finished: the header is still empty.
        val half = file(); GuideWriter(half).apply { repeat(20_000) { add("c$it", now, now + 1, "Title $it", "") } }
        assertNull(GuideFile.open(half))
    }

    @Test fun timesAreTheCalendars() {
        val c = GregorianCalendar(TimeZone.getTimeZone("UTC"))
        for (y in 1999..2041) for (m in 1..12) for (d in intArrayOf(1, 28, 29, 30, 31)) {
            c.clear(); c.set(y, m - 1, d, 23, 7, 59)
            assertEquals(c.timeInMillis, XmltvTime.parse("%04d%02d%02d230759 +0000".format(y, m, d)))
        }
        assertEquals(XmltvTime.parse("20250101120000 +0000"), XmltvTime.parse(" 20250101173000+0530 "))
        assertEquals(XmltvTime.parse("20250101120000 +0000"), XmltvTime.parse("20250101043000 -0730"))
        assertEquals(0L, XmltvTime.parse("")); assertEquals(0L, XmltvTime.parse("2025"))
    }

    private val prefixRegex = Regex("""^\s*(\|[a-z0-9 ]{1,6}\||\[[a-z0-9 ]{1,6}\]|[a-z]{2,3}\s*[:|]|[a-z]{2,3}\s+-\s+)\s*""")
    private val qualityRegex = Regex("""\b(fhd|uhd|hd|sd|4k|hevc|h265|1080p|720p|backup|raw)\b""")
    /** The same with patterns, which says plainly what's meant and takes long. */
    private fun slowly(name: String): String {
        var s = prefixRegex.replace(Finder.fold(name).trim(), "").replace("&", "and").replace("+", "plus")
        s = qualityRegex.replace(s, " ")
        return Regex("""[^\p{L}\p{N}]+""").replace(s, "")
    }

    @Test fun namesAreComparedAsWithPatterns() {
        val front = listOf("", "UK: ", "|UK| ", "[UK] ", "uk | ", "UK - ", "UK-", "USA| ", "|VIP 4K| ", "|TOOLONG1| ", "ABCD: ", "A: ", " NL : ", "[]", "||", "| ", "UK -X ")
        val middle = listOf("BBC One", "Sky Sports+", "A&E", "Hd Theatre", "hdtv", "SDHD", "Ερτ 1", "", "RAW", "Channel 5+1", "Fox & Friends", "4K", "H265 test", "TV-2", "x:y", "National  Geographic")
        val back = listOf("", " HD", " FHD", " (4K)", " | 1080p", " hevc raw", " ᴴᴰ", "+", " UHD+", ".uk")
        for (a in front) for (b in middle) for (c in back) assertEquals("$a$b$c", slowly("$a$b$c"), EpgMatcher.normalize("$a$b$c"))
    }
}
