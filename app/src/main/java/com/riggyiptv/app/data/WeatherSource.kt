package com.riggyiptv.app.data

import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.HttpStatusException
import com.riggyiptv.app.core.JsonValue
import com.riggyiptv.app.core.Town
import com.riggyiptv.app.core.UserFacingException
import com.riggyiptv.app.core.Weather
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

/**
 * The weather, from the Norwegian Meteorological Institute. It comes by way of our own small server
 * (relay/netlify/functions/weather.mjs), which shares each answer between everyone near the same town, as the
 * institute asks of apps; where that server doesn't have it, the institute is asked directly, saying who we are.
 * Either is told the town's rough position and nothing else.
 */
object WeatherSource {
    /** Debug builds point this at the pretend provider. */
    var address = "https://riggyiptv-relay.netlify.app/weather"
    private const val INSTITUTE = "https://api.met.no/weatherapi/locationforecast/2.0/compact"
    private val WHO = "RiggyIPTV/${BuildConfig.VERSION_NAME} https://github.com/bobbyrigzz-hue/RiggyIptv"

    suspend fun fetch(t: Town): Weather = withContext(Dispatchers.IO) {
        val at = String.format(Locale.US, "lat=%.1f&lon=%.1f", t.lat, t.lon)
        val ours = try {
            Weather.parse(JsonValue.parse(Http.text("$address?$at")))
        } catch (e: HttpStatusException) {
            // Only "there is no such page" sends us on. A server that is busy or refuses is left in peace.
            if (e.code != 404) throw e
            null
        }
        ours ?: Weather.parseForecast(JsonValue.parse(Http.text("$INSTITUTE?$at", WHO))) ?: throw UserFacingException("The weather couldn't be read.")
    }
}
