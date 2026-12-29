package com.riggyiptv.app.data

import android.content.Context
import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.HttpURLConnection
import java.net.URL

/**
 * Whether there's a newer version than this one, for those who got the app as a file (with Downloader, for instance). An app
 * store brings new versions by itself, so there nothing is asked. The question goes to the page the file comes from, and says
 * nothing about the device.
 */
object Newest {
    data class Version(val name: String, val build: Int)

    private const val PLACE = "https://github.com/bobbyrigzz-hue/RiggyIptv/releases"
    private const val PAGE = "$PLACE/latest"
    private val NAMED = Regex("/v([0-9]+(?:\\.[0-9]+){1,3})-build([0-9]{1,8})/?$")

    /** The page leads on to one named after the newest version: "…/releases/tag/v2.2.7-build250". */
    fun parse(address: String): Version? = NAMED.find(address)?.let { m -> m.groupValues[2].toIntOrNull()?.let { Version(m.groupValues[1], it) } }

    /** Where the file of that version is. */
    fun file(v: Version): String = "$PLACE/download/v${v.name}-build${v.build}/RiggyIPTV.apk"

    fun fromAStore(context: Context): Boolean {
        val by = runCatching {
            if (Build.VERSION.SDK_INT >= 30) context.packageManager.getInstallSourceInfo(context.packageName).installingPackageName
            else @Suppress("DEPRECATION") context.packageManager.getInstallerPackageName(context.packageName)
        }.getOrNull().orEmpty()
        return by == "com.amazon.venezia" || by == "com.android.vending"
    }

    suspend fun ask(): Version? = withContext(Dispatchers.IO) {
        runCatching {
            val c = URL(PAGE).openConnection() as HttpURLConnection
            try {
                c.instanceFollowRedirects = false; c.requestMethod = "HEAD"; c.connectTimeout = 10_000; c.readTimeout = 10_000
                c.getHeaderField("Location")?.let(::parse)
            } finally { c.disconnect() }
        }.getOrNull()
    }
}
