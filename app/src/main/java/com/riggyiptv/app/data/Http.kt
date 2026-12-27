package com.riggyiptv.app.data

import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.HttpStatusException
import com.riggyiptv.app.core.UserFacingException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPInputStream

object Http {
    val USER_AGENT = "RiggyIPTV/${BuildConfig.VERSION_NAME} (Android)"

    /**
     * Opens [address] and passes the body to [block]. Redirects are followed manually (up to 5),
     * including http <-> https, which HttpURLConnection refuses to do on its own.
     * Must be called from a background thread.
     */
    fun <T> stream(address: String, readTimeoutMs: Int = 30_000, agent: String = USER_AGENT, block: (InputStream) -> T): T {
        var url = URL(address.trim())
        var redirects = 0
        while (true) {
            val c = url.openConnection() as HttpURLConnection
            c.connectTimeout = 15_000
            c.readTimeout = readTimeoutMs
            c.instanceFollowRedirects = false
            c.setRequestProperty("User-Agent", agent)
            c.setRequestProperty("Accept", "*/*")
            c.setRequestProperty("Accept-Encoding", "gzip")
            try {
                val code = c.responseCode
                if (code in 300..399) {
                    val location = c.getHeaderField("Location") ?: throw HttpStatusException(code)
                    redirects++
                    if (redirects > 5) throw UserFacingException("The server redirected too many times.")
                    url = URL(url, location)
                    continue
                }
                if (code !in 200..299) throw HttpStatusException(code)
                val raw = c.inputStream
                val body = if ("gzip".equals(c.contentEncoding, ignoreCase = true)) GZIPInputStream(raw, 64 * 1024) else raw
                return body.use { block(it) }
            } finally {
                c.disconnect()
            }
        }
    }

    fun text(address: String, agent: String = USER_AGENT): String = stream(address, agent = agent) { it.bufferedReader(Charsets.UTF_8).readText() }
}
