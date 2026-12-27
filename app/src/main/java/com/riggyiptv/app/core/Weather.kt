package com.riggyiptv.app.core

import java.io.Reader
import java.util.Locale
import kotlin.math.exp
import kotlin.math.roundToInt

/** A town for the weather, placed to about ten kilometres: that is all the forecast needs. */
data class Town(val country: String, val name: String, val lat: Double, val lon: Double) {
    /** As it is kept in the settings. */
    fun saved(): String = "$country|$name|$lat|$lon"
    val countryName: String get() = Locale("", country).displayCountry

    companion object {
        fun load(s: String): Town? {
            val p = s.split('|')
            if (p.size != 4) return null
            return Town(p[0], p[1], p[2].toDoubleOrNull() ?: return null, p[3].toDoubleOrNull() ?: return null)
        }
    }
}

/** The towns to choose from (GeoNames), and the town a time zone is named after. */
object Towns {
    /** One line for a country: "CY|Nicosia,35.2,33.4;Limassol,34.7,33". The largest town comes first. */
    fun read(from: Reader): Map<String, List<Town>> {
        val out = LinkedHashMap<String, List<Town>>()
        from.forEachLine { line ->
            val cc = line.substringBefore('|')
            val list = line.substringAfter('|', "").split(';').mapNotNull { t ->
                val p = t.split(',')
                if (p.size != 3) null else Town(cc, p[0], p[1].toDoubleOrNull() ?: return@mapNotNull null, p[2].toDoubleOrNull() ?: return@mapNotNull null)
            }
            if (cc.length == 2 && list.isNotEmpty()) out[cc] = list
        }
        return out
    }

    /** "Asia/Nicosia" is Nicosia. Older names of a zone lead to the one used now. */
    fun forZone(id: String, from: Reader): Town? {
        val zones = HashMap<String, List<String>>()
        from.forEachLine { line -> val p = line.split(','); if (p.size >= 2) zones[p[0]] = p }
        var name = id
        repeat(3) {
            val p = zones[name] ?: return null
            if (p.size == 2) { name = p[1]; return@repeat }
            return Town(p[1], name.substringAfterLast('/').replace('_', ' '), p[2].toDoubleOrNull() ?: return null, p[3].toDoubleOrNull() ?: return null)
        }
        return null
    }

    private val marks = Regex("\\p{Mn}+")
    fun fold(s: String): String = java.text.Normalizer.normalize(s.lowercase(), java.text.Normalizer.Form.NFD).replace(marks, "")

    fun find(all: Map<String, List<Town>>, text: String, limit: Int = 60): List<Town> {
        val q = fold(text.trim())
        if (q.isEmpty()) return emptyList()
        val first = ArrayList<Town>()
        val later = ArrayList<Town>()
        // By size within each country, and the countries' largest towns before the small ones.
        val lists = all.values.toList()
        val deepest = lists.maxOfOrNull { it.size } ?: 0
        for (i in 0 until deepest) for (l in lists) {
            val t = l.getOrNull(i) ?: continue
            val n = fold(t.name)
            if (n.startsWith(q)) first += t else if (" $q" in n || "-$q" in n) later += t
            if (first.size >= limit) return first
        }
        return (first + later).take(limit)
    }
}

/** What the sky is like: each has its own picture. */
enum class Sky { CLEAR_DAY, CLEAR_NIGHT, PART_DAY, PART_NIGHT, CLOUD, RAIN, THUNDER, SNOW, FOG }

/** The forecast for the coming hours, from the Norwegian Meteorological Institute. */
data class Weather(val hours: List<Hour>) {
    data class Hour(val at: Long, val celsius: Double, val wind: Double, val humidity: Int, val symbol: String) {
        val sky: Sky get() {
            val s = symbol.substringBefore('_')
            val night = symbol.endsWith("_night") || symbol.endsWith("_polartwilight")
            return when {
                "thunder" in s -> Sky.THUNDER
                "snow" in s || "sleet" in s -> Sky.SNOW
                "rain" in s -> Sky.RAIN
                s == "fog" -> Sky.FOG
                s == "cloudy" -> Sky.CLOUD
                s == "partlycloudy" -> if (night) Sky.PART_NIGHT else Sky.PART_DAY
                else -> if (night) Sky.CLEAR_NIGHT else Sky.CLEAR_DAY
            }
        }

        val words: String get() {
            val s = symbol.substringBefore('_')
            val night = symbol.endsWith("_night") || symbol.endsWith("_polartwilight")
            if ("thunder" in s) return "Thunderstorms"
            // The service's own spelling: "lightssleetshowersandthunder".
            val how = when { s.startsWith("light") -> "Light "; s.startsWith("heavy") -> "Heavy "; else -> "" }
            val what = when { "sleet" in s -> "sleet"; "snow" in s -> "snow"; "rain" in s -> "rain"; else -> "" }
            return when {
                what.isNotEmpty() -> (how + if ("showers" in s) (if (what == "rain") "showers" else "$what showers") else what).replaceFirstChar { it.uppercase() }
                s == "fog" -> "Fog"
                s == "cloudy" -> "Cloudy"
                s == "partlycloudy" -> "Partly cloudy"
                s == "fair" -> if (night) "Mostly clear" else "Mostly sunny"
                else -> if (night) "Clear" else "Sunny"
            }
        }

        /** How warm it feels with the wind and the damp (Steadman's apparent temperature). */
        val feels: Double get() {
            val damp = humidity / 100.0 * 6.105 * exp(17.27 * celsius / (237.7 + celsius))
            return celsius + 0.33 * damp - 0.70 * wind - 4.0
        }
    }

    fun at(now: Long): Hour? = hours.lastOrNull { it.at <= now }?.takeIf { now - it.at < 2 * 3600_000L } ?: hours.firstOrNull()?.takeIf { it.at - now in 0..3600_000L }

    fun toJson(): JsonValue = jsonOf("v" to 1, "hours" to hours.map { jsonOf("t" to it.at / 1000, "c" to it.celsius, "w" to it.wind, "h" to it.humidity, "s" to it.symbol) })

    companion object {
        /** The short form our own server sends, which is also how the last forecast is kept on the device. */
        fun parse(o: JsonValue): Weather? {
            if (o["v"].int() != 1) return null
            val hours = o["hours"].list().mapNotNull { h ->
                val t = h["t"].long()
                val s = h["s"].str()
                if (t <= 0 || s.isEmpty()) null else Hour(t * 1000, h["c"].double(), h["w"].double(), h["h"].int(), s)
            }
            return if (hours.isEmpty()) null else Weather(hours.sortedBy { it.at })
        }

        /** The institute's own answer ("Locationforecast 2.0, compact"), of which only the next hours are wanted. */
        fun parseForecast(o: JsonValue): Weather? {
            val time = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }
            val hours = o["properties"]["timeseries"].list().asSequence().mapNotNull { e ->
                val d = e["data"]
                val now = d["instant"]["details"]
                val s = d["next_1_hours"]["summary"]["symbol_code"].str().ifEmpty { d["next_6_hours"]["summary"]["symbol_code"].str() }
                val at = runCatching { time.parse(e["time"].str())?.time }.getOrNull()
                if (at == null || s.isEmpty() || now["air_temperature"].isNull) null
                else Hour(at, now["air_temperature"].double(), now["wind_speed"].double(), now["relative_humidity"].double(50.0).roundToInt(), s)
            }.take(14).toList()
            return if (hours.isEmpty()) null else Weather(hours)
        }

        private val fahrenheit = setOf("US", "PR", "VI", "GU", "BS", "BZ", "KY", "PW", "FM", "MH", "LR")
        fun degrees(celsius: Double, country: String): String {
            val v = (if (country in fahrenheit) celsius * 9 / 5 + 32 else celsius).roundToInt()
            return if (v < 0) "\u2212${-v}°" else "$v°"
        }
        fun wind(metres: Double, country: String): String =
            if (country in fahrenheit || country == "GB") "${(metres * 2.23694).roundToInt()} mph" else "${(metres * 3.6).roundToInt()} km/h"
    }
}
