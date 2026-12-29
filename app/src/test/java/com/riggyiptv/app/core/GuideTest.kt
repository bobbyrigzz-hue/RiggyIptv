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

    @Test fun aGuideThatIsAnHourOff() {
        val f = file(); val h = 3_600_000L
        val w = GuideWriter(f)
        for (k in -3 until 6) w.add("a", now + k * h, now + (k + 1) * h, "Hour $k", "")
        w.finish(now, 1, "")
        for (minutes in listOf(0, 60, -90, 720)) {
            val by = minutes * 60_000L
            val g = GuideFile.open(f, by)!!; val d = g.toData(); val l = d.programmes["a"]!!
            assertEquals(now + 6 * h + by, g.until); assertEquals(g.until, d.until)
            assertEquals((-3 until 6).map { now + it * h + by }, l.map { it.start }); assertEquals((-2..6).map { now + it * h + by }, l.map { it.stop })
            assertEquals("Hour 2", EpgMatcher.nowNext(l, now + 2 * h + by + 1).first?.title)
            assertEquals(listOf(now + 2 * h + by), d.find(listOf("a"), "hour 2", now + by, now + 9 * h + by).map { it.start })
            assertEquals(emptyList<Programme>(), d.find(listOf("a"), "hour 2", now + 3 * h + by, now + 9 * h + by)); assertEquals(1, d.find(listOf("a"), "hour 2", now + 3 * h + by - 1000, now + 9 * h + by).size)
        }
        val p = Programme("a", now, now + h, "News", hasArchive = true, serverStart = "2026-12-31:23-30")
        assertEquals(p, p.moved(0)); assertEquals(p.copy(start = now + 5_400_000, stop = now + h + 5_400_000, serverStart = "2027-01-01:01-00"), p.moved(90))
        assertEquals("", p.copy(serverStart = "").moved(-60).serverStart); assertEquals("2026-12-31:22-30", p.moved(-60).serverStart)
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

    private fun read(x: ByteArray, room: Int = 256 * 1024, most: Int = 400_000, wanted: (String, List<String>) -> Boolean = { _, _ -> true }): EpgData {
        val f = file(); val w = GuideWriter(f)
        val left = XmltvReader(now, w, most = most, room = room, wanted = wanted).read(ByteArrayInputStream(x))
        w.finish(now, 1, left)
        return GuideFile.open(f)!!.toData()
    }
    private fun old(x: ByteArray, wanted: (String, List<String>) -> Boolean = { _, _ -> true }): EpgData {
        val f = file(); val w = GuideWriter(f)
        val left = XmltvParser(now).parse(ByteArrayInputStream(x), wanted, w)
        w.finish(now, 1, left.warning)
        return GuideFile.open(f)!!.toData()
    }
    private fun EpgData.told() = programmes.entries.associate { (id, l) -> id to l.map { listOf(it.start, it.stop, it.title, about(it)) } }

    /** What's read by the byte is what the system's own reader makes of it, however the pieces arrive. */
    @Test fun byTheByteIsTheSame() {
        val r = java.util.Random(11)
        fun <T> pick(vararg l: T) = l[r.nextInt(l.size)]
        fun space() = pick(" ", "  ", "\n", "\t ", "\r\n  ")
        fun maybe() = pick("", "", " ", "\n")
        fun words() = (0..r.nextInt(6)).joinToString(pick(" ", "  ", "\n ")) {
            pick("News", "Ειδήσεις", "Tom &amp; Jerry", "&lt;b&gt;", "&#39;s", "&#x27;", "Amélie", "日本", "<![CDATA[A & <b>B</b>]]>", "<b>x</b>", "&quot;Q&quot;", "&amp;amp;", "<!-- no <title> -->", "9", "&amp;unknown;", "a;b", "&#8217;", "/", "=\"")
        }
        fun time(ms: Long): String { val z = pick("+0200", "-0530", "+0000", ""); return java.text.SimpleDateFormat("yyyyMMddHHmmss").apply { timeZone = TimeZone.getTimeZone(if (z.isEmpty()) "UTC" else "GMT" + z.take(3) + ":" + z.drop(3)) }.format(java.util.Date(ms)) + if (z.isEmpty()) "" else pick(" ", "") + z }
        var programmes = 0
        repeat(1_500) { round ->
            val ids = (1..1 + r.nextInt(6)).map { pick("BBC$it.uk", "ert$it", "a&amp;b$it", "Ä$it", "c $it") }
            val x = StringBuilder(pick("", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<?xml version='1.0'?>")).append(pick("", "<!DOCTYPE tv SYSTEM \"xmltv.dtd\">", "\n<!DOCTYPE tv [ <!ELEMENT tv ANY> ]>")).append("<tv${pick("", " generator-info-name=\"x > y\"")}>")
            for (id in ids) if (r.nextInt(5) > 0) {
                x.append(maybe()).append("<channel${space()}id=${pick("\"$id\"", "'$id'")}${maybe()}>")
                repeat(r.nextInt(3)) { x.append(maybe()).append("<display-name${pick("", " lang=\"en\"")}>${words()}</display-name>") }
                x.append(pick("", "<icon src=\"http://h/a.png\"/>", "<url>http://h</url>")).append("</channel${maybe()}>")
            }
            repeat(r.nextInt(12)) {
                val from = now + (r.nextInt(200) - 60) * 900_000L; val id = pick(*ids.toTypedArray())
                val a = arrayListOf("start=\"${time(from)}\"", "channel=${pick("\"$id\"", "'$id'")}"); if (r.nextInt(6) > 0) a += "stop='${time(from + (r.nextInt(12) - 1) * 900_000L)}'"; if (r.nextInt(4) == 0) a += "showview=\"1>2\""
                a.shuffle(r)
                x.append(maybe()).append("<programme${space()}${a.joinToString(space())}")
                if (r.nextInt(12) == 0) x.append("/>") else {
                    x.append(">")
                    val parts = arrayListOf<String>()
                    if (r.nextInt(12) > 0) parts += "<title lang=\"en\">${words()}</title>"
                    if (r.nextInt(6) == 0) parts += "<title>${words()}</title>"
                    if (r.nextInt(3) > 0) parts += pick("<desc>${words()}</desc>", "<desc/>", "<desc lang='x'>${words()}</desc>")
                    if (r.nextInt(3) == 0) parts += "<category>${words()}</category><titles>no</titles><description>no</description>"
                    if (r.nextInt(5) == 0) parts += "<!-- <title>no</title> -->"
                    if (r.nextInt(3) == 0) parts.shuffle(r)
                    x.append(parts.joinToString(maybe())).append("</programme>")
                }
            }
            x.append(maybe()).append("</tv>").append(maybe())
            val doc = x.toString().toByteArray()
            val wanted: (String, List<String>) -> Boolean = if (round % 3 == 0) { id, _ -> id.hashCode() % 3 != 0 } else if (round % 3 == 1) { _, n -> n.size != 1 } else { _, _ -> true }
            val a = old(doc, wanted); val b = read(doc, pick(64, 65, 100, 333, 4096, 1 shl 18), wanted = wanted)
            assertEquals(x.toString(), a.told(), b.told()); assertEquals(x.toString(), a.channelNames.toMap(), b.channelNames.toMap()); assertEquals("", b.warning)
            programmes += b.programmeCount
        }
        assertTrue("$programmes", programmes > 3_000)
    }

    @Test fun oddGuidesByTheByte() {
        fun t(k: Int) = java.text.SimpleDateFormat("yyyyMMddHHmmss").apply { timeZone = TimeZone.getTimeZone("UTC") }.format(java.util.Date(now + k * 3_600_000L)) + " +0000"
        fun p(k: Int, title: String, id: String = "a") = "<programme start=\"${t(k)}\" stop=\"${t(k + 1)}\" channel=\"$id\"><title>$title</title></programme>"
        // Cut off in the middle: what was there is kept, and it's said.
        val cut = ("<tv>" + (0 until 20).joinToString("") { p(it, "Show $it") }).let { it.substring(0, it.length - 30) }.toByteArray()
        read(cut).let { assertEquals(19, it.programmeCount); assertTrue(it.warning, it.warning.startsWith("The guide file is damaged part-way through; 19")) }
        // A page of a website, an empty reply.
        for (x in listOf("<!DOCTYPE html><html><body>Not found</body></html>", "", "nothing")) assertTrue(runCatching { read(x.toByteArray()) }.exceptionOrNull() is UserFacingException)
        // Written the way it was done before UTF-8.
        for ((name, set) in listOf("ISO-8859-1" to "windows-1252", "windows-1253" to "windows-1253", "ISO-8859-2" to "ISO-8859-2", "windows-1251" to "windows-1251")) {
            val word = when (set) { "windows-1253" -> "Ειδήσεις"; "windows-1251" -> "Новости"; "ISO-8859-2" -> "Zprávy čž"; else -> "Amélie" }
            val d = read(("<?xml version=\"1.0\" encoding=\"$name\"?><tv>" + p(0, "$word &amp; &#233;") + "</tv>").toByteArray(java.nio.charset.Charset.forName(set)))
            assertEquals(name, if (set == "windows-1252" || set == "ISO-8859-2") "$word & é" else word, d.programmes["a"]!!.single().title.let { if (set == "windows-1252" || set == "ISO-8859-2") it else it.substringBefore(" &") })
        }
        // Packed, twice over in one file, and in UTF-16.
        val doc = "<?xml version=\"1.0\"?><tv>${p(0, "Ειδήσεις")}</tv>"
        fun gz(b: ByteArray) = java.io.ByteArrayOutputStream().also { o -> java.util.zip.GZIPOutputStream(o).use { it.write(b) } }.toByteArray()
        for (b in listOf(doc.toByteArray(), gz(doc.toByteArray()), gz(doc.toByteArray().copyOf(60)) + gz(doc.toByteArray().let { it.copyOfRange(60, it.size) }), doc.replace("?>", " encoding=\"UTF-16\"?>").toByteArray(Charsets.UTF_16))) {
            val f = file(); val w = GuideWriter(f)
            w.finish(now, 1, readGuide(ByteArrayInputStream(b), now, 3 * 3_600_000L, w, { true }) { _, _ -> true })
            assertEquals("Ειδήσεις", GuideFile.open(f)!!.toData().programmes["a"]!!.single().title)
        }
        // More than may be kept, and one element larger than the room.
        read(("<tv>" + (0 until 30).joinToString("") { p(it, "Show $it") } + "</tv>").toByteArray(), most = 10).let { assertEquals(10, it.programmeCount); assertTrue(it.warning.startsWith("The guide is very large")) }
        val long = "word ".repeat(5_000)
        read(("<tv><programme start=\"${t(0)}\" channel=\"a\"><title>T</title><desc>$long</desc></programme>" + p(1, "After") + "</tv>").toByteArray(), room = 64).let { d ->
            assertEquals(listOf("T", "After"), d.programmes["a"]!!.map { it.title }); assertTrue(d.about(d.programmes["a"]!![0]).length in 3_900..4_000)
        }
        // Tags in capitals, and nothing around the times.
        assertEquals("Loud", read("<TV><PROGRAMME START=\"${t(0).take(14)}\" CHANNEL=\"A\"><TITLE>Loud</TITLE></PROGRAMME></TV>".toByteArray()).programmes["a"]!!.single().title)
        // Two guides in one file, with the same channel in both.
        val two = "<tv><channel id=\"a\"><display-name>One</display-name></channel>${p(0, "First")}</tv><tv><channel id=\"a\"><display-name>One</display-name></channel>${p(1, "Second")}</tv>"
        assertEquals(listOf("First", "Second"), read(two.toByteArray()).programmes["a"]!!.map { it.title })
    }

    @Test fun howLongAGuideTakes() {
        fun t(ms: Long) = java.text.SimpleDateFormat("yyyyMMddHHmmss Z").apply { timeZone = TimeZone.getTimeZone("GMT+2") }.format(java.util.Date(ms))
        val times = (-48..240).map { t(now + it * 1_800_000L) }
        val x = StringBuilder("<?xml version=\"1.0\" encoding=\"UTF-8\"?><tv>")
        for (i in 1..1_500) x.append("<channel id=\"ch$i.uk\"><display-name>Channel $i HD</display-name></channel>")
        for (i in 1..1_500) for (k in 0 until 100) x.append("<programme start=\"${times[k]}\" stop=\"${times[k + 1]}\" channel=\"ch$i.uk\"><title lang=\"en\">Show number ${k % 40} &amp; more</title><desc lang=\"en\">What it's about, part ${(i + k) % 900}, with a few words more than that so it's as long as they are.</desc><category lang=\"en\">News</category></programme>\n")
        val doc = x.append("</tv>").toString().toByteArray()
        val wanted: (String, List<String>) -> Boolean = { id, _ -> id.hashCode() and 1 == 0 }
        repeat(2) { old(doc, wanted); read(doc, wanted = wanted) }
        val a = System.nanoTime(); val o = old(doc, wanted); val b = System.nanoTime(); val n = read(doc, wanted = wanted); val c = System.nanoTime()
        println("a guide of ${doc.size shr 20} MB: ${(c - b) / 1_000_000} ms by the byte, ${(b - a) / 1_000_000} ms with the system's reader; ${n.programmeCount} programmes")
        assertEquals(o.told(), n.told())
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
