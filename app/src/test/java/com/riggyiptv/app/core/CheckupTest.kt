package com.riggyiptv.app.core

import com.riggyiptv.app.core.Checkup.Line
import com.riggyiptv.app.core.Checkup.Mark
import com.riggyiptv.app.core.Checkup.Trouble
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.TimeZone

/** The same examples as the iPhone app's tests, so both say the same. */
class CheckupTest {
    private val day = 86_400_000L
    private val now = 1_798_740_000_000L
    private val fine = Checkup(home = 94e6, provider = 48e6, answer = 0.2, ends = now + 60 * day, allowed = 2, others = 1, minutes = 42, now = now)
    private val zone = TimeZone.getDefault()
    @Before fun here() = TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
    @After fun back() = TimeZone.setDefault(zone)

    @Test fun allIsWell() {
        assertEquals("Everything is fine", fine.verdict.title)
        assertTrue(fine.verdict.mark == Mark.GOOD && fine.rows.all { it.mark == Mark.GOOD })
        assertEquals(listOf("Wi-Fi, 94 Mbit/s", "Answers in 0.2 seconds", "Until 1 March 2027, 1 of 2 connections in use elsewhere", "48 Mbit/s, enough for 4K", "Played without a stop for 42 minutes"), fine.rows.map { it.detail })
        assertEquals("it isn't always", "It's fine right now", fine.copy(stops = 9).verdict.title)
    }

    @Test fun whoIsToBlame() {
        var c = fine.copy(provider = 6e6)
        assertEquals("Your provider is slow at the moment", c.verdict.title)
        assertTrue(c.verdict.text, "94 Mbit/s" in c.verdict.text && "6.0 Mbit/s" in c.verdict.text && "in SD" in c.verdict.text)
        c = c.copy(home = 7.5e6); assertEquals("Your internet is slow at the moment", c.verdict.title); assertTrue("cable" in c.verdict.text)
        assertTrue("2.4 GHz is the first thing to change", "5 GHz" in c.copy(band = "2.4", strength = 1).verdict.text)
        assertTrue("a weak one", "weak" in c.copy(band = "5", strength = 2).verdict.text)
        assertFalse("nothing about Wi-Fi with a cable", "Wi-Fi" in c.copy(line = Line.CABLE).verdict.text)
        c = c.copy(home = 24e6, provider = 20e6); assertEquals("Fine for Full HD, slow for 4K", c.verdict.title); assertTrue("your internet brings" in c.verdict.text)
        assertTrue("sends only 20" in c.copy(home = 200e6).verdict.text)
        assertTrue(c.copy(home = null).verdict.text.startsWith("It sends 20 Mbit/s."))
    }

    @Test fun theSubscription() {
        val c = fine.copy(others = 2); assertEquals("Somebody else is watching", c.verdict.title); assertTrue(c.isShut)
        assertTrue("one connection, and it's in use on another" in c.copy(allowed = 1, others = 1).verdict.text)
        val over = fine.copy(ends = now - day); assertEquals("Your subscription has ended", over.verdict.title); assertTrue("30 December 2026" in over.verdict.text && over.isShut)
        assertFalse(fine.isShut)
    }

    @Test fun nobodyAnswers() {
        var c = Checkup(home = 50e6, trouble = Trouble.Silent, now = now)
        assertEquals("Your provider doesn't answer", c.verdict.title); assertFalse("VPN" in c.verdict.text)
        c = c.copy(vpn = true); assertTrue("VPN" in c.verdict.text && c.rows.any { it.title == "VPN" })
        c = c.copy(home = null); assertEquals("Your internet doesn't answer", c.verdict.title)
        c = c.copy(line = Line.NONE); assertEquals("This TV is offline", c.verdict.title); assertEquals("VPN", c.rows.last().title)
        assertEquals("Your provider doesn't know this login", Checkup(home = 50e6, trouble = Trouble.Login).verdict.title)
        assertEquals("Your provider's server has a problem", Checkup(home = 50e6, trouble = Trouble.Answered(502)).verdict.title)
        assertEquals("Your provider answers", Checkup(home = 50e6, answer = 0.4).verdict.title)
        assertEquals("Your internet is slow at the moment", Checkup(home = 2e6, answer = 0.4).verdict.title)
        assertEquals("Your internet is fine", Checkup(home = 40e6, alone = true).verdict.title)
        assertEquals("Nothing could be measured", Checkup(alone = true).verdict.title)
    }

    @Test fun theWifi() {
        assertEquals(listOf("2.4", "2.4", "5", "5", "6", ""), listOf(2412, 2484, 5180, 5825, 6115, 0).map(Checkup::band))
        assertEquals(listOf(4, 3, 2, 1, 0, -1, -1), listOf(-40, -60, -70, -80, -90, 0, -127).map(Checkup::bars))
        assertEquals("Wi-Fi at 2.4 GHz, very weak, 40 Mbit/s", Checkup(home = 40e6, band = "2.4", strength = 1).rows[0].detail)
        assertEquals("fast enough, but it hangs by a thread", Mark.FAIR, Checkup(home = 40e6, strength = 0).rows[0].mark)
    }

    @Test fun howFast() {
        assertEquals("an even speed", 40, (Checkup.pace((1..70).map { it / 10.0 to it * 500_000L })!! / 1e6).toInt())
        assertTrue("one that gets going", Checkup.pace((1..70).map { it / 10.0 to if (it < 12) it * 50_000L else 550_000L + (it - 11) * 500_000L })!! > 38e6)
        assertNull("too short to tell", Checkup.pace(listOf(0.1 to 5_000_000L))); assertNull(Checkup.pace(emptyList()))
    }
}
