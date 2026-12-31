package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.Locale

/** The same examples as the iPhone app's tests, so both show a playlist alike. */
class LandsTest {
    @Before fun inEnglish() = Locale.setDefault(Locale.UK)

    @Test fun whereACategoryIsFrom() {
        for ((c, want) in listOf("UK| SPORT" to "GB", "UK: ENTERTAINMENT ᴴᴰ" to "GB", "🇬🇧 MOVIES" to "GB", "ENG| NEWS" to "GB", "AR| MBC" to "~AR", "ARG| CANALES" to "AR", "🇦🇷 DEPORTES" to "AR", "EX-YU| SPORT" to "~EX-YU",
            "VIP| UK: SPORT" to "GB", "VIP UK SPORT" to "GB", "UK| SPORT ⱽᴵᴾ" to "GB", "VIP| BOXING" to "", "24/7| KIDS" to "", "PPV| EVENTS" to "", "KIDS" to "", "EN - ACTION" to "~EN", "MULTI| 4K" to "", "INT| NEWS" to "",
            "MT| TV" to "MT", "NORDIC| SPORT" to "~NORDIC", "" to "")) assertEquals("where $c is from", want, Lands.of(c))
        assertEquals(listOf("GB", "ARG", "AR", "EX-YU", ""), listOf("GB", "AR", "~AR", "~EX-YU", "").map(Lands::place))
        assertEquals("Argentina has a flag", "AR", Names.flag(Lands.place("AR")))
        assertNull("and Arabic hasn't", Names.flag(Lands.place("~AR")))
        assertEquals(listOf("United Kingdom", "Argentina", "Arabic", "Everything else", "Ex-Yugoslavia"), listOf("GB", "AR", "~AR", "", "~EX-YU").map(Lands::name))
    }

    @Test fun onlySomeCountries() {
        val uk = Lands.Choice(listOf("GB", "")); val malta = Lands.Choice(listOf("MT", "GB", "IT")); val swiss = Lands.Choice(listOf("CH")); val arab = Lands.Choice(listOf("~AR")); val serb = Lands.Choice(listOf("RS"))
        fun yes(c: Lands.Choice, live: Boolean, vararg g: String) = g.forEach { assertTrue("$it is there", c.has(Lands.of(it), live)) }
        fun no(c: Lands.Choice, live: Boolean, vararg g: String) = g.forEach { assertFalse("$it isn't there", c.has(Lands.of(it), live)) }
        yes(uk, true, "UK| SPORT", "VIP| UK: SPORT", "EN| NEWS", "24/7| KIDS"); no(uk, true, "US| SPORT", "DE| SPORT", "AR| MBC")
        yes(uk, false, "EN - ACTION", "US - ACTION", "NETFLIX"); no(uk, false, "DE - ACTION", "FR| FILMS")
        no(malta, true, "PPV| EVENTS"); yes(malta, true, "IT| SKY"); yes(malta, false, "IT - FILM", "EN - FILMS"); no(malta, false, "NETFLIX")
        yes(swiss, false, "DE - KINO", "FR - FILMS"); no(swiss, true, "DE| SPORT"); no(swiss, false, "EN - ACTION")
        yes(arab, true, "EG| DRAMA", "AR| MBC"); no(arab, true, "ARG| CANALES"); yes(serb, true, "EX-YU| SPORT"); yes(serb, false, "EX-YU| FILMOVI", "HR| FILMOVI"); no(serb, true, "HR| SPORT")
        assertEquals(setOf("US| SPORT", "DE| SPORT"), Lands.elsewhere(listOf("UK| SPORT", "US| SPORT", "KIDS", "DE| SPORT"), uk, true))
    }

    @Test fun howMuchIsFromEach() {
        val all = Lands.all(listOf("UK| SPORT" to 10, "UK| NEWS" to 5, "MT| TV" to 3, "24/7| KIDS" to 7, "DE| SPORT" to 0), listOf("EN - ACTION" to 100, "DE - KINO" to 50, "NETFLIX" to 9), listOf("KU| DRAMA" to 4, "EN - DRAMA" to 30))
        assertEquals(listOf(Lands.Land("GB", 15), Lands.Land("MT", 3), Lands.Land("", 7, 9), Lands.Land("~EN", films = 100, series = 30, along = true), Lands.Land("DE", films = 50), Lands.Land("~KU", series = 4)), all)
        assertEquals(Lands.Land("", 22, 109, 30), Lands.sum(all, Lands.Choice(listOf("GB", ""))))
        assertEquals(Lands.Land("", films = 50), Lands.sum(all, Lands.Choice(listOf("DE"))))
        assertEquals(listOf("MT", "GB"), Lands.likely(all, "MT", listOf("en-GB", "de"), listOf("GB", "", "FR")))
        assertEquals("a country that's only there as part of an area", listOf("~AR"), Lands.likely(listOf(Lands.Land("~AR", 1)), "EG", emptyList(), emptyList()))
    }

    @Test fun saidInWords() = assertEquals(
        listOf("None", "Everything else", "United Kingdom", "United Kingdom", "United Kingdom and Malta", "United Kingdom, Malta and Italy", "United Kingdom, Malta and 3 more"),
        listOf(listOf(), listOf(""), listOf("GB"), listOf("GB", ""), listOf("GB", "MT", ""), listOf("GB", "MT", "IT"), listOf("GB", "MT", "IT", "DE", "FR")).map(Lands::words)
    )
}
