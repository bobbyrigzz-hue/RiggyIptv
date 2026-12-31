package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

/** The same examples as the iPhone app's tests. */
class TonightTest {
    private val zone = TimeZone.getTimeZone("Europe/Malta")
    private fun at(h: Int, m: Int = 0) = Calendar.getInstance(zone).apply { clear(); set(2026, Calendar.DECEMBER, 31, h, m) }.timeInMillis
    private fun p(t: String, h: Int, m: Int, long: Int) = Programme("c", at(h, m), at(h, m) + long * 60_000L, t)
    private val lists = listOf(
        listOf(p("Lunch", 12, 0, 120), p("News", 19, 0, 20), p("Quiz", 19, 20, 40), p("The Big Film", 20, 0, 150), p("Late Show", 22, 30, 60), p("Night Film", 23, 30, 120)),
        listOf(p("Matchday", 18, 45, 135), p("Highlights", 21, 0, 60), p("the big film", 22, 0, 150)),
        listOf(p("Cooking", 19, 30, 30))
    )
    private fun said(now: Long, most: Int = 12) = Tonight.pick(lists, now, most, zone).map { "${it.channel} ${it.programme.title}" }

    @Test fun theEvening() {
        assertEquals("two of each, the longest, by time, and nothing twice", listOf("2 Cooking", "0 The Big Film", "1 Highlights", "0 Late Show"), said(at(9)))
        assertEquals("everybody's best before anybody's second", listOf("2 Cooking", "0 The Big Film", "1 Highlights"), said(at(9), 3))
        assertEquals("what's still to come", listOf("1 Highlights", "1 the big film", "0 Late Show"), said(at(20, 30)))
        assertEquals("the evening is over", emptyList<String>(), said(at(23, 20)))
        assertEquals("at two in the morning nobody asks", emptyList<String>(), said(at(2)))
    }
}
