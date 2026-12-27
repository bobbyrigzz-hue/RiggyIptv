package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.InputStream
import java.io.StringReader
import kotlin.random.Random

class ListReaderTest {
    private val keys = XtreamParser.LISTED

    /** What arrives comes in pieces of any size. */
    private class Bits(private val b: ByteArray, private val most: Int, private val r: Random = Random(1)) : InputStream() {
        private var at = 0
        override fun read(): Int = if (at < b.size) b[at++].toInt() and 0xFF else -1
        override fun read(o: ByteArray, off: Int, len: Int): Int {
            if (at >= b.size) return -1
            val n = minOf(len, b.size - at, 1 + r.nextInt(most))
            System.arraycopy(b, at, o, off, n); at += n
            return n
        }
    }

    private fun told(v: JsonValue) = keys.map { k -> val x = v[k]; "$k=${x.str()}/${x.long(-7)}/${x.double(-7.0)}/${x.list().map { it.str() }}/${x.entries().map { it.key + it.value.str() }}/${x.bool()}" }

    private fun byByte(b: ByteArray, most: Int = 1 shl 20): List<List<String>> { val out = ArrayList<List<String>>(); ListReader(Bits(b, most), keys).read { out += told(it) }; return out }

    private fun same(what: String, json: String) {
        val expected = ArrayList<List<String>>()
        JsonParser(StringReader(json)).streamArray { if (it is JsonValue.Obj) expected += told(it) }
        for (most in listOf(1 shl 20, 1, 7, 100)) {
            val got = byByte(json.toByteArray(), most)
            assertEquals("$what: how many", expected.size, got.size)
            for (i in got.indices) for (k in keys.indices) assertEquals("$what, item $i, $most at a time", expected[i][k], got[i][k])
        }
    }

    @Test fun saysTheSameAsReadingEverything() {
        same("nothing", "[]"); same("spaces", " [ ] \n"); same("an empty item", "[{}]")
        same("fields inside others", """[{"num":1,"name":"A","stream_id":12,"category_id":"5","category_ids":[5,"9",null],"x":{"name":"no","y":[1,{"z":"}]\\\""}]},"added":null},{"stream_id":"13","name":"B"}]""")
        same("backslashes", """[{"name":"\u00c7a va \ud83c\udf1f \"q\" \\ \/ \b\f\n\r\t é 日本 🌟","stream_icon":"http:\/\/a.b\/c.png","year":""}]""")
        same("numbers", """[{"rating":7.4,"num":-3,"tv_archive":true,"year":false,"tv_archive_duration":3.0,"stream_id":100000000000000001,"release_date":1.7e9}]""")
        same("room everywhere", "[ { \"name\" : \"A\" ,\r\n\t\"num\" : 5 } , { \"category_ids\" : { \"0\" : 5 , \"1\" : [ 6 ] } } ]")
        same("nearly the same names", """[{"name":"one","name2":"x","nam":"y","NAME":"z"}]""")
        same("things that aren't objects", """[1,"two",[3,{"name":"no"}],null,true,{"name":"yes"}]""")
    }

    @Test fun anythingAtAll() {
        val r = Random(42)
        val bits = listOf("a", "UK| ", "ⱽᴵᴾ", "\"", "\\", "/", "\n", "é", "🌟", "[", "]", "{", "}", ",", ":", " ", "0", "日", "12", "mp4")
        fun thing(d: Int): Any? = when (r.nextInt(if (d > 2) 6 else 8)) {
            0 -> r.nextInt(100_000)
            1 -> r.nextInt(1000) / 8.0
            2 -> r.nextBoolean()
            3 -> null
            4, 5 -> (0 until r.nextInt(9)).joinToString("") { bits[r.nextInt(bits.size)] }
            6 -> List(r.nextInt(4)) { thing(d + 1) }
            else -> (0 until r.nextInt(4)).associate { "k$it" to thing(d + 1) }
        }
        val rows = List(400) { (0 until 8).associate { (if (r.nextInt(4) == 0) "other${r.nextInt(9)}" else keys[r.nextInt(keys.size)]) to thing(0) } }
        val json = toJsonValue(rows).toJson()
        same("anything", json)
        // The way PHP writes it
        same("anything, as PHP writes it", json.map { if (it.code < 128) it.toString() else "\\u%04x".format(it.code) }.joinToString(""))
    }

    @Test fun listsWithNumberedItems() {
        val seen = ArrayList<String>()
        ListReader(Bits("""{"0":{"name":"A"},"2":{"name":"B"},"x":5,"7":{"name":"C"}}""".toByteArray(), 3), keys).read { seen += it["name"].str() }
        assertEquals(listOf("A", "B", "C"), seen)
        var n = 0
        ListReader(ByteArrayInputStream("""{"user_info":{"auth":0},"message":"no"}""".toByteArray()), keys).read { if (it["stream_id"].str().isNotEmpty()) n++ }
        ListReader(ByteArrayInputStream("<html>Sorry</html>".toByteArray()), keys).read { n++ }
        ListReader(ByteArrayInputStream("null".toByteArray()), keys).read { n++ }
        assertEquals("no items where there are none", 0, n)
    }

    @Test fun oddBytesAndWhatFollows() {
        val mark = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte())
        assertEquals("A", byByte(mark + """[{"name":"A"}]<br />Notice""".toByteArray())[0][keys.indexOf("name")].substringAfter('=').substringBefore('/'))
        val latin = """[{"name":"Caf""".toByteArray() + 0xE9.toByte() + """","num":4}]""".toByteArray()
        assertEquals("letters that aren't UTF-8 spoil nothing else", "num=4", byByte(latin, 5)[0][keys.indexOf("num")].substringBefore('/'))
    }

    @Test fun aListThatWasCutOffIsNone() {
        for (bad in listOf("", "  ", "[", "[{", """[{"name":"A"}""", """[{"name":"A"},""", """[{"name":"A""", """[{"name" "A"}]""", """[{"name":}]""", """[{"name":[1,2}]""", """[{"name":"A\""", """[{"x":{"y":"z"""", """{"1":{"name":"A"}""")) {
            for (most in listOf(1, 1000)) try { ListReader(Bits(bad.toByteArray(), most), keys).read { }; fail("should fail: $bad") } catch (_: JsonException) { }
        }
    }

    @Test fun aVeryLargeList() {
        val one = """{"num":12345,"name":"UK| CITY ONE \u1d41\u1d34\u1d30","stream_type":"live","stream_id":%d,"stream_icon":"http:\/\/logos.example\/uk\/city-one.png","epg_channel_id":"cityone.uk","added":"1700000000","custom_sid":"","tv_archive":1,"direct_source":"","tv_archive_duration":7,"category_id":"12","category_ids":[12],"thumbnail":"","is_adult":"0"}"""
        val n = 60_000
        val b = (0 until n).joinToString(",", "[", "]") { one.format(it) }.toByteArray()
        val cats = mapOf("12" to "UK| SPORT")
        fun made(read: ((JsonValue) -> Unit) -> Unit): List<Channel> { val out = ArrayList<Channel>(n); read { v -> XtreamParser.parseLive(v, "p", cats, "ts")?.let { out += it } }; return out }
        repeat(2) { made { f -> ListReader(ByteArrayInputStream(b), keys).read(f) }; made { f -> JsonParser(b.inputStream().reader()).streamArray(f) } }
        val a = System.nanoTime(); val new = made { f -> ListReader(ByteArrayInputStream(b), keys).read(f) }
        val c = System.nanoTime(); val old = made { f -> JsonParser(b.inputStream().reader()).streamArray(f) }
        val d = System.nanoTime()
        println("$n channels, ${b.size shr 20} MB: ${(c - a) / 1_000_000} ms by the byte, ${(d - c) / 1_000_000} ms the old way")
        assertEquals(old, new)
        assertTrue(new.size == n)
    }
}
