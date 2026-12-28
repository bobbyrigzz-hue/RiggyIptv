package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RemindersTest {
    private val hour = 3_600_000L
    private fun ref(id: Int) = MediaRef("p", ContentKind.LIVE, "$id")
    private fun r(id: Int, from: Long, long: Long = hour, title: String = "Show $id") = Reminder(ref(id), "Channel $id", "", title, from, from + long)

    @Test fun comesAndGoes() {
        val a = r(1, 10 * hour); val b = r(2, 9 * hour)
        val both = Reminders.toggled(Reminders.toggled(emptyList(), a), b)
        assertEquals(listOf(b, a), both)
        // The same programme, although the guide has got another title for it by now.
        assertEquals(listOf(b), Reminders.toggled(both, a.copy(title = "Other")))
        assertEquals(3, Reminders.toggled(both, r(1, 11 * hour)).size)
        assertTrue(a.isFor(Channel(ref(1).copy(ext = "ts"), "Channel 1", "News"), Programme("x", 10 * hour, 11 * hour, "Any")))
    }

    @Test fun toldInTime() {
        val all = listOf(r(1, 10 * hour), r(2, 10 * hour + 60_000), r(3, 12 * hour, 5 * 60_000))
        assertNull(Reminders.due(all, 10 * hour - 60_001))
        assertEquals(60_000L, Reminders.rest(all, 10 * hour - 120_000))
        assertEquals("Show 1", Reminders.due(all, 10 * hour - 60_000)?.title)
        assertEquals(0L, Reminders.rest(all, 10 * hour))
        // Opened late: the first is over for telling, the second just isn't.
        assertEquals("Show 2", Reminders.due(all, 10 * hour + 15 * 60_000)?.title)
        assertNull(Reminders.due(all, 10 * hour + 16 * 60_000))
        assertEquals(listOf("Show 3"), Reminders.ahead(all, 11 * hour).map { it.title })
        // A short one isn't told of once it has finished.
        assertNull(Reminders.due(all, 12 * hour + 5 * 60_000))
        assertNull(Reminders.rest(all, 13 * hour))
    }

    @Test fun keptOnTheDevice() {
        val all = listOf(r(1, 10 * hour), r(2, 11 * hour, title = "\"Quotes\" & ümlauts ⱽᴵᴾ"))
        assertEquals(all, Codec.remindersFromJson(Codec.remindersToJson(all)))
        assertEquals(emptyList<Reminder>(), Codec.remindersFromJson("[]"))
        assertEquals(emptyList<Reminder>(), Codec.remindersFromJson("""[{"title":"No channel"}]"""))
    }
}
