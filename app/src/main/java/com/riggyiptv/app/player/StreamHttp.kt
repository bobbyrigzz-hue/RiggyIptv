package com.riggyiptv.app.player

import android.net.Uri
import android.os.SystemClock
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.okhttp.OkHttpDataSource
import java.io.InterruptedIOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import javax.net.SocketFactory
import kotlin.concurrent.thread
import okhttp3.Call
import okhttp3.ConnectionSpec
import okhttp3.OkHttpClient
import okhttp3.Protocol

/**
 * The player's connections. Accounts usually allow one at a time, so a stream that's no longer wanted has to
 * be gone at once: hanging up drops the connection immediately instead of politely reading what's left,
 * which can keep the account "in use" for a long time.
 */
object StreamHttp {
    /** Answers that mean "you're still connected somewhere", which pass by themselves. */
    val BUSY = setOf(401, 403, 429, 458, 502, 503, 509)
    private val WAITS = longArrayOf(400, 500, 600, 800, 1_000, 1_500, 2_000, 3_000)

    private object Sockets : SocketFactory() {
        // SO_LINGER 0: closing sends a reset, so the provider's server lets go straight away.
        override fun createSocket(): Socket = Socket().apply { runCatching { setSoLinger(true, 0) }; runCatching { tcpNoDelay = true } }
        override fun createSocket(host: String, port: Int): Socket = createSocket().apply { connect(InetSocketAddress(host, port)) }
        override fun createSocket(host: String, port: Int, local: InetAddress, localPort: Int): Socket = createSocket(host, port)
        override fun createSocket(host: InetAddress, port: Int): Socket = createSocket().apply { connect(InetSocketAddress(host, port)) }
        override fun createSocket(host: InetAddress, port: Int, local: InetAddress, localPort: Int): Socket = createSocket(host, port)
    }

    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .socketFactory(Sockets)
            .protocols(listOf(Protocol.HTTP_1_1))
            // Lists come through the device's own connections, which take older servers too. A channel must then play as well.
            .connectionSpecs(listOf(ConnectionSpec.MODERN_TLS, ConnectionSpec.COMPATIBLE_TLS, ConnectionSpec.CLEARTEXT))
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .apply { com.riggyiptv.app.data.OldTrust.added?.let { sslSocketFactory(it.sockets, it.manager) } }
            .build()
    }

    /** How many bytes have come in since the app began, for seeing how fast they do. */
    val arrived = java.util.concurrent.atomic.AtomicLong()

    private val open: MutableSet<Call> = Collections.newSetFromMap(ConcurrentHashMap())

    /** Drops every connection that is open now. Connections made afterwards aren't affected. */
    fun hangUp() {
        // Not toList(): that asks for the size first and then for the only one there is, which may have gone by then.
        val calls = ArrayList(open)
        if (calls.isNotEmpty()) thread(name = "hang-up") { calls.forEach { it.cancel() } }
        // Lists of short files (HLS) reuse connections between parts; those go too.
        if (calls.isEmpty()) thread(name = "hang-up") { client.connectionPool.evictAll() }
    }

    /** [single] is for one long stream (.ts, .mp4, .mkv); HLS keeps its connection between parts. */
    fun factory(userAgent: String, headers: Map<String, String>, single: Boolean, onBusy: () -> Unit): DataSource.Factory =
        DataSource.Factory { Source(userAgent, headers, single, onBusy) }

    /**
     * Waits for the provider here rather than letting ExoPlayer retry. Many providers go on counting the last
     * connection for a few seconds and answer 401, 403, 429 or 5xx meanwhile. Films need several connections in
     * a row (the index is often at the end of the file), and when one of those is refused ExoPlayer forgets
     * where it was going and reads the wrong part of the file, so the film never starts.
     */
    private class Source(userAgent: String, headers: Map<String, String>, private val single: Boolean, private val onBusy: () -> Unit) : HttpDataSource {
        @Volatile private var call: Call? = null
        private val inner: HttpDataSource = OkHttpDataSource.Factory(Call.Factory { request ->
            client.newCall(request).also { call = it; open += it }
        }).setUserAgent(userAgent).setDefaultRequestProperties(headers).createDataSource()

        override fun open(dataSpec: DataSpec): Long {
            val began = SystemClock.elapsedRealtime()
            var tries = 0
            while (true) {
                try {
                    return inner.open(dataSpec)
                } catch (e: HttpDataSource.HttpDataSourceException) {
                    close()
                    val waited = SystemClock.elapsedRealtime() - began
                    val busy = e is HttpDataSource.InvalidResponseCodeException && e.responseCode in BUSY
                    val refused = e is HttpDataSource.InvalidResponseCodeException
                    if (Thread.currentThread().isInterrupted || waited > (if (busy) 25_000L else 12_000L) || refused && !busy) throw e
                    if (busy) onBusy()
                    try {
                        Thread.sleep(WAITS[tries.coerceAtMost(WAITS.lastIndex)])
                    } catch (_: InterruptedException) {
                        throw InterruptedIOException()
                    }
                    tries++
                }
            }
        }
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int = inner.read(buffer, offset, length).also { if (it > 0) arrived.addAndGet(it.toLong()) }
        override fun close() {
            drop()
            inner.close()
        }
        private fun drop() {
            val c = call ?: return
            call = null
            if (single) c.cancel()
            open -= c
        }
        override fun getUri(): Uri? = inner.uri
        override fun getResponseHeaders(): Map<String, List<String>> = inner.responseHeaders
        override fun getResponseCode(): Int = inner.responseCode
        override fun addTransferListener(transferListener: TransferListener) = inner.addTransferListener(transferListener)
        override fun setRequestProperty(name: String, value: String) = inner.setRequestProperty(name, value)
        override fun clearRequestProperty(name: String) = inner.clearRequestProperty(name)
        override fun clearAllRequestProperties() = inner.clearAllRequestProperties()
    }
}
