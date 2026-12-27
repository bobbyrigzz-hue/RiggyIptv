package com.riggyiptv.app.data

import com.riggyiptv.app.core.JsonValue
import com.riggyiptv.app.core.Town
import com.riggyiptv.app.core.UserFacingException
import com.riggyiptv.app.core.Weather
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

/**
 * The weather, by way of our own small server (relay/netlify/functions/weather.mjs), which asks the Norwegian
 * Meteorological Institute and shares each answer between everyone near the same town. All it is told is the
 * town's rough position.
 */
object WeatherSource {
    /** Debug builds point this at the pretend provider. */
    var address = "https://riggyiptv-relay.netlify.app/weather"

    suspend fun fetch(t: Town): Weather = withContext(Dispatchers.IO) {
        val at = String.format(Locale.US, "lat=%.1f&lon=%.1f", t.lat, t.lon)
        Weather.parse(JsonValue.parse(Http.text("$address?$at"))) ?: throw UserFacingException("The weather couldn't be read.")
    }
}
