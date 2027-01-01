package com.riggyiptv.app.ui

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar

/** The day over the TV guide's channels: a time alone doesn't say it after midnight. */
class GuideDayTest {
    private fun at(day: Int, hour: Int, minute: Int) = Calendar.getInstance().apply { clear(); set(2026, Calendar.DECEMBER, day, hour, minute) }.timeInMillis
    private fun name(now: Long, left: Long) = nextMidnight(now).let { dayName(dayNumber(left, it), it) }

    @Test fun theDayOfTheFirstHour() {
        val evening = at(30, 21, 30)
        assertEquals("Today", name(evening, evening))
        assertEquals("Today", name(evening, at(30, 23, 59)))
        assertEquals("Tomorrow", name(evening, at(31, 0, 0)))
        assertEquals("Tomorrow", name(evening, at(31, 23, 59)))
        assertEquals("the day after tomorrow is a Friday", "Friday", name(evening, at(32, 3, 0)))
        val night = at(31, 0, 0)
        assertEquals("Today", name(night, night))
        assertEquals("Yesterday", name(night, at(30, 23, 45)))
    }
}
