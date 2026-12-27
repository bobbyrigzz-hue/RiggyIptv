package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FinderTest {
    @Test fun `finds names whatever the case, the accents and the signs`() {
        assertTrue(Finder("spiderman").matches("Spider-Man: No Way Home"))
        assertTrue(Finder("spider man").matches("Spider-Man: No Way Home"))
        assertTrue(Finder("spider-man").matches("SPIDER-MAN 2"))
        assertTrue(Finder("oceans").matches("Ocean's Eleven"))
        assertTrue(Finder("walle").matches("WALL·E"))
        assertTrue(Finder("kis masali").matches("Kış Masalı"))
        assertTrue(Finder("istanbul").matches("İSTANBUL"))
        assertTrue(Finder("lodz").matches("Łódź"))
        assertTrue(Finder("  HOME   way ").matches("Spider-Man: No Way Home"))
        assertTrue(Finder("tv5monde").matches("FR - TV5.Monde"))
        assertFalse(Finder("enlong").matches("EN - Long Film"))
        assertFalse(Finder("batman").matches("Spider-Man"))
        assertFalse(Finder("spider woman").matches("Spider-Man"))
    }

    @Test fun `the closest come first`() {
        val all = listOf("Mega Matrixes", "EN - The Animatrix", "Enter the Matrix", "EN - Matrix Reloaded", "The Matrix (1999)", "Matrix")
        assertEquals(listOf("EN - Matrix Reloaded", "Matrix", "Mega Matrixes", "Enter the Matrix", "The Matrix (1999)", "EN - The Animatrix"), Finder.find(all, "matrix") { it })
        assertEquals(listOf("EN - Matrix Reloaded"), Finder.find(all, "matrix", 1) { it })
        assertEquals(listOf("The Matrix (1999)", "Enter the Matrix", "Mega Matrixes", "EN - The Animatrix", "EN - Matrix Reloaded", "Matrix").first(), Finder.find(all, "the matrix 1999") { it }.first())
        assertEquals(emptyList<String>(), Finder.find(all, "  ") { it })
    }

    @Test fun `a hundred thousand names take no time`() {
        val all = List(100_000) { "EN - The Long Film Name Number $it (20${it % 90 + 10})" }
        repeat(3) { Finder.find(all, "number 7") { it } }
        val began = System.nanoTime()
        assertEquals(1, Finder.find(all, "number 77777 ") { it }.size)
        println("a hundred thousand names: ${(System.nanoTime() - began) / 1_000_000} ms")
        assertTrue("${(System.nanoTime() - began) / 1_000_000} ms", System.nanoTime() - began < 1_500_000_000L)
    }

    @Test fun `addresses as they come from a remote control`() {
        fun n(s: String) = XtreamUrls.normalizeServer(s)
        assertEquals("http://tv.example.com:8080", n("Http://tv.example.com:8080/"))
        assertEquals("https://tv.example.com", n("HTTPS://tv.example.com/get.php?username=a&password=b"))
        assertEquals("http://tv.example.com:8080", n("http:// tv.example.com :8080 "))
        assertEquals("http://tv.example.com", n("http:/tv.example.com"))
        assertEquals("http://tv.example.com", n("http//tv.example.com"))
        assertEquals("https://tv.example.com", n("https:///tv.example.com"))
        assertEquals("tv.example.com:8080", n("tv.example.com:8080"))
        assertEquals("httpbin.example.com", n("httpbin.example.com"))
        assertEquals("http.example.com", n("http.example.com"))
        assertEquals(listOf("https://tv.example.com:8080", "http://tv.example.com:8080"), XtreamUrls.candidates("tv.example.com:8080"))
        assertEquals(listOf("http://tv.example.com", "https://tv.example.com"), XtreamUrls.candidates("Http://tv.example.com/"))
        // The password isn't sent openly to a server that was typed as a safe one.
        assertEquals(listOf("https://tv.example.com"), XtreamUrls.candidates("https://tv.example.com"))
    }

    @Test fun `days without programmes go by the hour`() {
        val day = 1_700_000_000_000L / Catchup.DAY_MS * Catchup.DAY_MS
        val hour = 3_600_000L
        // Today at half past ten: ten whole hours, the last first.
        val today = Catchup.hours("c", day, 7, day + 10 * hour + hour / 2)
        assertEquals(10, today.size)
        assertEquals(day + 9 * hour, today.first().start)
        assertEquals(day, today.last().start)
        assertEquals(24, Catchup.hours("c", day - 3 * Catchup.DAY_MS, 7, day + 10 * hour).size)
        // The first day is only kept from the same time of day.
        assertEquals(14, Catchup.hours("c", day - 7 * Catchup.DAY_MS, 7, day + 10 * hour).size)
        assertEquals(0, Catchup.hours("c", day - 9 * Catchup.DAY_MS, 7, day + 10 * hour).size)
        assertTrue(today.all { Catchup.isWatchable(it, 7, day + 11 * hour, false) })
    }

    @Test fun `as many days as the provider keeps`() {
        fun days(n: String) = XtreamParser.parseLive(JsonValue.parse("""{"stream_id":1,"name":"A","tv_archive":1,"tv_archive_duration":"$n"}"""), "p", emptyMap(), "ts")!!.catchupDays
        assertEquals(7, days("7"))
        assertEquals(31, days("31"))
        assertEquals(60, days("60"))
        assertEquals(90, days("5000"))
        assertEquals(3, days("0"))
    }
}
