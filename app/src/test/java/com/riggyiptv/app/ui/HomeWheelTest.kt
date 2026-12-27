package com.riggyiptv.app.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** The lists of the home keep their place through everything that can happen to them. */
class HomeWheelTest {
    private fun rows(vararg keys: String) = keys.map { HomeRow(it, it, inside = it.startsWith("g:in")) }
    private val closed = rows("fav", HOME_ALL, "c:UK", "c:US", "c:NL", "c:DE", "c:FR", "c:ES", "c:IT")
    private val open = rows("fav", HOME_ALL, "c:UK", "g:in sport", "g:in news", "c:US", "c:NL", "c:DE", "c:FR", "c:ES", "c:IT")

    @Test fun startsAtEverythingAndGoesRound() {
        val w = Wheel()
        w.show(closed)
        assertEquals(HOME_ALL, w.current?.key)
        assertTrue(w.round)
        w.step(-1); w.step(-1)
        assertEquals("the first is followed by the last", "c:IT", w.current?.key)
        w.step(3)
        assertEquals("c:UK", w.current?.key)
    }

    @Test fun openingAndClosingACountry() {
        val w = Wheel()
        w.show(closed); w.step(1)
        w.open = "UK"; w.show(open)
        assertEquals("the country stays in the middle", "c:UK", w.current?.key)
        w.step(2)
        assertEquals("g:in news", w.current?.key)
        assertTrue(w.fold())
        w.show(closed)
        assertEquals("c:UK", w.current?.key)
        assertNull(w.open)
        assertFalse("nothing left to close", w.fold())
    }

    @Test fun aNewListKeepsTheChosenLine() {
        val w = Wheel()
        w.show(closed); w.step(3)
        assertEquals("c:NL", w.current?.key)
        w.show(rows("on", "fav", HOME_ALL, "c:NL", "c:UK"))
        assertEquals("c:NL", w.current?.key)
        w.show(rows("fav", HOME_ALL, "c:UK"))
        assertEquals("one that's gone gives way to everything", HOME_ALL, w.current?.key)
    }

    @Test fun takingAFavouriteOffTheList() {
        val w = Wheel()
        w.show(rows("f:1", "f:2", "f:3", "allf"))
        assertEquals("f:1", w.current?.key)
        w.step(2)
        w.show(rows("f:1", "f:2", "allf"))
        assertEquals("its neighbour takes its place", "allf", w.current?.key)
        w.show(rows("none"))
        assertEquals("none", w.current?.key)
        w.show(emptyList())
        assertNull(w.current)
    }

    @Test fun anotherPlaylistStartsOver() {
        val home = HomeState()
        val w = home.wheel(Section.LIVE)
        w.show(closed); w.step(1); w.open = "UK"; w.show(open); w.step(1)
        home.move(2)
        home.reset()
        assertSame("the page holds on to its wheels", w, home.wheel(Section.LIVE))
        assertEquals(0, home.spot)
        assertNull(w.open)
        assertEquals(HOME_ALL, w.current?.key)
        w.show(closed)
        assertEquals(HOME_ALL, w.current?.key)
    }
}
