package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.StringReader
import java.util.Locale

class WeatherTest {
    private fun hour(s: String, c: Double = 14.2, w: Double = 4.6, h: Int = 64) = Weather.Hour(0, c, w, h, s)

    @Test fun readsTheForecast() {
        val w = Weather.parse(JsonValue.parse("""{"v":1,"hours":[{"t":1798358400,"c":15,"w":3,"h":60,"p":1016,"s":"rain"},{"t":1798354800,"c":14.2,"w":5,"h":64,"p":1016,"s":"clearsky_night"},{"t":0}]}"""))!!
        assertEquals(2, w.hours.size)
        assertEquals("clearsky_night", w.at(1798354800_000 + 59 * 60_000)?.symbol)
        assertEquals("rain", w.at(1798358400_000)?.symbol)
        assertNull("yesterday's weather is not shown", w.at(1798358400_000 + 3 * 3600_000L))
        assertNull(Weather.parse(JsonValue.parse("""{"v":2,"hours":[]}""")))
        assertNull(Weather.parse(JsonValue.parse("""{"error":"no answer"}""")))
    }

    @Test fun readsTheInstitutesOwnAnswer() {
        val met = """{"type":"Feature","geometry":{"type":"Point","coordinates":[33.4,35.2,150]},"properties":{"meta":{"units":{"air_temperature":"celsius"}},"timeseries":[
            {"time":"2026-12-27T07:00:00Z","data":{"instant":{"details":{"air_pressure_at_sea_level":1016.4,"air_temperature":14.2,"cloud_area_fraction":3.1,"relative_humidity":63.7,"wind_from_direction":215.0,"wind_speed":4.6}},"next_12_hours":{"summary":{"symbol_code":"fair_day"},"details":{}},"next_1_hours":{"summary":{"symbol_code":"clearsky_day"},"details":{"precipitation_amount":0.0}}}},
            {"time":"2026-12-27T08:00:00Z","data":{"instant":{"details":{"air_temperature":15.0,"relative_humidity":60.0,"wind_speed":5.0}},"next_6_hours":{"summary":{"symbol_code":"rain"}}}},
            {"time":"2027-01-05T00:00:00Z","data":{"instant":{"details":{"air_temperature":9.0}}}}]}}"""
        val w = Weather.parseForecast(JsonValue.parse(met))!!
        assertEquals(listOf("clearsky_day", "rain"), w.hours.map { it.symbol })
        assertEquals(Weather.Hour(1798354800_000, 14.2, 4.6, 64, "clearsky_day"), w.hours[0])
        assertNull(Weather.parseForecast(JsonValue.parse("{}")))
        assertEquals("kept as our server sends it", w, Weather.parse(JsonValue.parse(w.toJson().toJson())))
    }

    @Test fun everyKindHasWordsAndASky() {
        assertEquals("Clear" to Sky.CLEAR_NIGHT, hour("clearsky_night").let { it.words to it.sky })
        assertEquals("Mostly sunny" to Sky.CLEAR_DAY, hour("fair_day").let { it.words to it.sky })
        assertEquals("Partly cloudy" to Sky.PART_NIGHT, hour("partlycloudy_night").let { it.words to it.sky })
        assertEquals("Heavy rain" to Sky.RAIN, hour("heavyrain").let { it.words to it.sky })
        assertEquals("Light showers" to Sky.RAIN, hour("lightrainshowers_day").let { it.words to it.sky })
        assertEquals("Snow showers" to Sky.SNOW, hour("snowshowers_night").let { it.words to it.sky })
        assertEquals("Light sleet" to Sky.SNOW, hour("lightsleet").let { it.words to it.sky })
        assertEquals("Thunderstorms" to Sky.THUNDER, hour("lightssleetshowersandthunder_day").let { it.words to it.sky })
        assertEquals("Fog" to Sky.FOG, hour("fog").let { it.words to it.sky })
        assertEquals("Cloudy" to Sky.CLOUD, hour("cloudy").let { it.words to it.sky })
    }

    @Test fun unitsFollowTheTown() {
        assertEquals("14°", Weather.degrees(14.2, "CY"))
        assertEquals("58°", Weather.degrees(14.2, "US"))
        assertEquals("\u22123°", Weather.degrees(-3.2, "NO"))
        assertEquals("0°", Weather.degrees(-0.4, "NO"))
        assertEquals("17 km/h", Weather.wind(4.6, "CY"))
        assertEquals("10 mph", Weather.wind(4.6, "GB"))
        assertEquals(10.4, hour("cloudy").feels, 0.4)
    }

    private val assets = File("src/main/assets/places").takeIf { it.exists() } ?: File("app/src/main/assets/places")

    @Test fun townsAndTimeZones() {
        val all = Towns.read(File(assets, "towns.txt").reader())
        assertTrue(all.size > 200 && all.values.sumOf { it.size } > 8_000)
        assertEquals("Nicosia", all.getValue("CY").first().name)
        fun zone(id: String) = Towns.forZone(id, File(assets, "zones.txt").reader())
        assertEquals("CY" to "Nicosia", zone("Asia/Nicosia")?.let { it.country to it.name })
        assertEquals("an older name", "Nicosia", zone("Europe/Nicosia")?.name)
        assertEquals("US" to "New York", zone("America/New_York")?.let { it.country to it.name })
        assertEquals("Kolkata", zone("Asia/Calcutta")?.name)
        assertNull(zone("GMT+02:00"))
        assertEquals("London", Towns.find(all, "lon").first { it.country == "GB" }.name)
        assertEquals("without its accents", "Paralímni", Towns.find(all, "paralimni").first().name)
        val t = Town("CY", "Limassol", 34.7, 33.0)
        assertEquals(t, Town.load(t.saved()))
        assertNull(Town.load("nonsense"))
        assertTrue(Towns.find(all, "  ").isEmpty())
        assertTrue(Towns.read(StringReader("junk\nXX|a,b,c\n")).isEmpty())
    }

    @Test fun settingsKeepTheTownAndTheNewHomeIsSeenOnce() {
        Locale.setDefault(Locale.UK)
        val old = Codec.settingsFromJson("""{"active":"p1","layout":"MODERN","use24h":false}""")
        assertEquals(AppLayout.CLASSIC, old.layout)
        assertEquals("p1", old.activePlaylistId)
        val chosen = Codec.settingsFromJson(Codec.settingsToJson(old.copy(layout = AppLayout.MODERN, weather = false, town = "CY|Limassol|34.7|33.0")))
        assertEquals("a choice made since then stays", AppLayout.MODERN, chosen.layout)
        assertEquals(false to "CY|Limassol|34.7|33.0", chosen.weather to chosen.town)
    }
}
