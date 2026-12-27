package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/** The same examples as the iPhone app's tests, so both show a playlist alike. */
class NamesTest {
    @Test fun channelsAreTakenApart() {
        val c = Names.channel("4K: MAX SPORT 5 ᵁᴴᴰ ³⁸⁴⁰ᴾ")
        assertEquals("MAX SPORT 5", c.title)
        assertEquals("raised letters are the picture's quality", listOf("4K"), c.tags)
        assertEquals(NameParts("CITY ONE", "UK", listOf("FHD", "HEVC")), Names.channel("UK| CITY ONE FHD HEVC"))
        assertEquals("a remark in brackets isn't part of the name", NameParts("MAX ULTIMATE", tags = listOf("4K"), note = "Live Event"), Names.channel("4K: MAX ULTIMATE ᵁᴴᴰ ³⁸⁴⁰ᴾ+ (LIVE-EVENT)"))
        assertEquals("other brackets stay", "CITY (EAST)", Names.channel("US| CITY (EAST) HD").title)
        assertEquals(listOf("HD", "RAW"), Names.channel("UK| CITY ONE HD/RAW").tags)
        assertEquals("an ordinary name is left alone", "City: News", Names.channel("City: News").title)
        assertEquals("never empty", "HD", Names.channel("HD").title)
        assertEquals("NL", Names.channel("[NL] CITY ONE").place)
        assertEquals("UK", Names.channel("VIP| UK: CITY ONE").place)
        assertEquals("", Names.channel("").title)
    }

    @Test fun titlesBetweenChannels() {
        val h = Names.channel("##### 4K ᵁᴴᴰ ³⁸⁴⁰ᴾ #####")
        assertTrue(h.isHeading && h.title == "4K Ultra HD")
        assertTrue(Names.isHeading("🔴🔴 LIVE EVENTS 🔴🔴"))
        assertEquals("LIVE EVENTS", Names.channel("🔴🔴 LIVE EVENTS 🔴🔴").title)
        assertFalse(Names.isHeading("CITY ##"))
        assertFalse(Names.isHeading("- CITY -"))
        assertFalse(Names.isHeading(""))
        assertEquals("Channels", Names.channel("##########").title)
    }

    @Test fun categoriesDoNotShout() {
        assertEquals("Sport & News", Names.category("NL| SPORT & NEWS ᴴᴰ").title)
        assertEquals("a category keeps its remark", "Sport (Live Events)", Names.category("UK| SPORT (LIVE EVENTS)").title)
        assertEquals("Latest Releases & New Films", Names.category("EN - LATEST RELEASES & NEW FILMS").title)
        assertEquals("BBC iPlayer", Names.category("UK| BBC iPlayer").title)
    }

    @Test fun films() {
        assertEquals(NameParts("Orbit Run", "EN", year = "2026"), Names.film("EN - Orbit Run (2026)"))
        assertEquals("a film named after a year", "2012", Names.film("2012 (2009)").title)
        assertEquals("(2009)", Names.film("(2009)").title)
    }

    @Test fun flagsAndCountries() {
        Locale.setDefault(Locale.UK)
        assertEquals("GB", Names.flag("UK"))
        assertNull(Names.flag("LATAM"))
        assertEquals("United Kingdom", Names.country("UK"))
        assertEquals("Latin America", Names.country("LATAM"))
        assertEquals("VIP", Names.country("VIP"))
        assertEquals("the sheet of flags is drawn in this order", Names.countries.sorted(), Names.countries)
        assertEquals("the sheet of flags has this many", 113, Names.countries.size)
    }

    @Test fun categoriesAreGatheredByCountry() {
        val many = listOf("UK", "US", "NL").flatMap { p -> listOf("SPORT", "NEWS", "KIDS", "MOVIES").map { "$p| $it" } } + "Local"
        val t = CategoryTree(many)
        assertFalse(t.flat)
        assertEquals(listOf("UK", "US", "NL", ""), t.branches.map { it.place })
        assertEquals("NL| NEWS", t.branches[2].groups[1])
        assertEquals("US", t.branchOf("US| KIDS")?.place)
        assertTrue("a few stay one list", CategoryTree(many.take(6)).flat)
        assertTrue("without countries too", CategoryTree((1..20).map { "Category $it" }).flat)
    }
}
