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
     * [length] is told first how many bytes will come, if the server says so.
     * Must be called from a background thread.
     */
    fun <T> stream(address: String, readTimeoutMs: Int = 30_000, agent: String = USER_AGENT, length: ((Long) -> Unit)? = null, block: (InputStream) -> T): T {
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
                val packed = "gzip".equals(c.contentEncoding, ignoreCase = true)
                if (!packed) c.getHeaderField("Content-Length")?.trim()?.toLongOrNull()?.let { length?.invoke(it) }
                val body = if (packed) GZIPInputStream(raw, 64 * 1024) else raw
                return body.use { block(it) }
            } finally {
                c.disconnect()
            }
        }
    }

    /** A reply of up to [most] letters; a longer one isn't what was asked for. */
    fun text(address: String, agent: String = USER_AGENT, most: Int = Int.MAX_VALUE): String = stream(address, agent = agent) {
        if (most == Int.MAX_VALUE) return@stream it.bufferedReader(Charsets.UTF_8).readText()
        val r = it.bufferedReader(Charsets.UTF_8)
        val out = StringBuilder()
        val b = CharArray(16 * 1024)
        while (true) { val n = r.read(b); if (n < 0) break; out.append(b, 0, n); if (out.length > most) throw java.io.IOException("too long") }
        out.toString()
    }
}
