package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VersionsTest {
    @Test fun oneOfAKind() {
        val k = Versions.same("UK| SKY SPORTS 1 ᵁᴴᴰ", "UK| SPORTS")
        for (n in listOf("UK: Sky Sports 1 HD", "UK| SKY SPORTS 1 FHD", "Sky Sports 1")) assertEquals(n, k, Versions.same(n, "UK| SPORTS"))
        for ((n, g) in listOf("UK| SKY SPORTS 2 HD" to "UK| SPORTS", "DE| SKY SPORTS 1 HD" to "DE| SPORT", "UK| SKY SPORTS 1 +1" to "UK| SPORTS")) assertNotEquals(n, k, Versions.same(n, g))
    }

    private var n = 0
    private fun ch(name: String, group: String = "UK| SPORT") = Channel(MediaRef("p", ContentKind.LIVE, "${++n}"), name, group)

    private val uhd = ch("UK| SPORT ONE MAIN EVENT ᵁᴴᴰ ³⁸⁴⁰ᴾ")
    private val sd = ch("UK: Sport One Main Event SD")
    private val other = ch("UK| SPORT ONE NEWS FHD")
    private val raw = ch("UK| SPORT ONE MAIN EVENT FHD ᴿᴬᵂ")
    private val full = ch("SPORT ONE MAIN EVENT FHD")
    private val hd = ch("GB - SPORT ONE MAIN EVENT HD")
    private val backup = ch("UK| SPORT ONE MAIN EVENT HD (BACKUP)")
    private val german = ch("DE| SPORT ONE MAIN EVENT FHD", "DE| SPORT")
    private val hevc = ch("UK| 𝗦𝗣𝗢𝗥𝗧 𝗢𝗡𝗘 𝗠𝗔𝗜𝗡 𝗘𝗩𝗘𝗡𝗧 HEVC")
    private val title = ch("##### SPORT ONE MAIN EVENT #####")
    private val plus = ch("UK| SPORT ONE MAIN EVENT +1 HD")
    private val twin = ch("UK| SPORT ONE MAIN EVENT HD", "VIP| UK SPORT")
    private val all = listOf(uhd, sd, other, raw, full, hd, backup, german, hevc, title, plus, twin)

    @Test fun theVersionsOfAChannelTheBestFirst() {
        val v = Versions.of(hd, all)
        assertEquals(listOf("4K", "Full HD RAW", "Full HD", "HD, Sport", "HD, backup", "HD, VIP UK Sport", "HEVC", "SD"), v.map { it.called })
        assertTrue(v.none { it.channel in listOf(other, german, title, plus) })
        for (c in listOf(uhd, sd, full, hevc)) assertEquals(v.map { it.channel }, Versions.of(c, all).map { it.channel })
        for (c in listOf(other, title, german, plus)) assertTrue(Versions.of(c, all).isEmpty())
    }

    @Test fun whatIsLighter() {
        val v = Versions.of(hd, all)
        assertEquals("Full HD", Versions.lighter(uhd, v)?.called)
        assertEquals("Full HD RAW", Versions.lighter(uhd, v.filter { it.channel in listOf(uhd, raw) })?.called)
        assertNull(Versions.lighter(sd, v))
        assertEquals("HEVC", Versions.instead(sd, v)?.called)
        assertEquals("HEVC", Versions.instead(hd, v)?.called)
        assertNull(Versions.instead(other, emptyList()))
        val bare = ch("UK| LONE STAR"); val small = ch("UK| LONE STAR HD"); val pair = Versions.of(bare, listOf(bare, small))
        assertEquals(listOf("Normal", "HD"), pair.map { it.called })
        assertEquals(small, Versions.lighter(bare, pair, 2160)?.channel)
        assertNull(Versions.lighter(bare, pair, 576))
        val hdr = ch("UK| LONE STAR FHD HEVC"); val star = listOf(small, hdr, ch("UK| LONE STAR SD"), ch("UK| LONE STAR 4K"))
        assertEquals("Full HD HEVC", Versions.lighter(star[3], Versions.of(star[3], star))?.called)
    }

    @Test fun whereNobodySaysWhoseItIs() {
        val a = ch("KANAL 5 HD", "Sport"); val b = ch("SE| KANAL 5 FHD", "SE| X"); val d = ch("DK| KANAL 5 HD", "DK| X")
        assertEquals(2, Versions.of(a, listOf(a, b)).size)
        assertEquals(0, Versions.of(a, listOf(a, b, d)).size)
        assertEquals(0, Versions.of(b, listOf(a, b, d)).size)
        val g = ch("GR| ΑΝΤΕΝΝΑ HD", "GR| Κανάλια"); val g2 = ch("GR| ΑΝΤΕΝΝΑ ᶠᴴᴰ", "GR| Κανάλια")
        assertEquals(listOf("Full HD", "HD"), Versions.of(g, listOf(g, g2, a)).map { it.called })
        val glued = ch("DE| SPORT1 HD", "DE| X"); val apart = ch("DE| SPORT 1 FHD", "DE| X")
        assertEquals(2, Versions.of(glued, listOf(glued, apart)).size)
        assertEquals(2, Versions.of(apart, listOf(glued, apart)).size)
    }

    private fun film(name: String, group: String = "EN | ACTION") = Movie(MediaRef("p", ContentKind.MOVIE, "${++n}"), name, group)

    @Test fun theKindsOfPictureOfAFilm() {
        val plain = film("Dune (2021)"); val uhd = film("4K - Dune (2021)", "VIP 4K MOVIES"); val again = film("Dune (2021)", "EN | LATEST"); val full = film("EN - Dune (2021) FHD", "VOD | EN - SCI-FI")
        val german = film("DE - Dune (2021) FHD", "VOD | DE - ACTION"); val old = film("Dune (1984) 4K"); val part = film("Dune: Part Two (2024) 4K"); val off = film("Dune 4K (2020)", "VOD | UK - NEW"); val none = film("Dune 4K")
        val all = listOf(plain, uhd, again, full, german, old, part, off, none)
        val v = Versions.of(plain, all)
        assertEquals(listOf("4K", "Full HD", "Normal"), v.map { it.called })
        assertEquals(listOf(uhd, full, plain), v.map { it.movie })
        assertEquals(listOf(uhd, full, again), Versions.of(again, all).map { it.movie })
        assertEquals(off, Versions.of(off, all).first().movie)
        for (m in listOf(german, old, part, none)) assertTrue(Versions.of(m, all).isEmpty())
        for ((g, t) in listOf("VOD | DE - ACTION" to "DE", "EN | ACTION" to "EN", "UK| NEW" to "EN", "FILMS NL 4K" to "NL", "4K MOVIES" to "", "VIP 4K MOVIES" to "", "Movies in English" to "", "AR | FILMS" to "AR")) assertEquals(g, t, Names.tongue(g))
    }

    @Test fun amongSixtyThousand() {
        val many = List(60_000) { i -> Channel(MediaRef("p", ContentKind.LIVE, "m$i"), "UK| SPORT CHANNEL ${i / 3} " + listOf("ᵁᴴᴰ", "FHD", "HD")[i % 3], "UK| SPORT") }
        val t = System.nanoTime()
        assertEquals(listOf("4K", "Full HD", "HD"), Versions.of(many[30_001], many).map { it.called })
        val ms = (System.nanoTime() - t) / 1_000_000
        println("versions among 60,000: $ms ms")
        assertTrue("$ms ms", ms < 3_000)
    }
}
