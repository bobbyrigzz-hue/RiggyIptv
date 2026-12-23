package com.riggyiptv.app.player

import android.net.Uri
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.okhttp.OkHttpDataSource
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import javax.net.SocketFactory
import kotlin.concurrent.thread
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Protocol

/**
 * The player's connections. Accounts usually allow one at a time, so a stream that's no longer wanted has to
 * be gone at once: hanging up drops the connection immediately instead of politely reading what's left,
 * which can keep the account "in use" for a long time.
 */
object StreamHttp {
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
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .build()
    }

    private val open: MutableSet<Call> = Collections.newSetFromMap(ConcurrentHashMap())

    /** Drops every connection that is open now. Connections made afterwards aren't affected. */
    fun hangUp() {
        val calls = open.toList()
        if (calls.isNotEmpty()) thread(name = "hang-up") { calls.forEach { it.cancel() } }
        // Lists of short files (HLS) reuse connections between parts; those go too.
        if (calls.isEmpty()) thread(name = "hang-up") { client.connectionPool.evictAll() }
    }

    /** [single] is for one long stream (.ts, .mp4, .mkv); HLS keeps its connection between parts. */
    fun factory(userAgent: String, headers: Map<String, String>, single: Boolean): DataSource.Factory =
        DataSource.Factory { Source(userAgent, headers, single) }

    private class Source(userAgent: String, headers: Map<String, String>, private val single: Boolean) : HttpDataSource {
        @Volatile private var call: Call? = null
        private val inner: HttpDataSource = OkHttpDataSource.Factory(Call.Factory { request ->
            client.newCall(request).also { call = it; open += it }
        }).setUserAgent(userAgent).setDefaultRequestProperties(headers).createDataSource()

        override fun open(dataSpec: DataSpec): Long = try { inner.open(dataSpec) } catch (e: Exception) { drop(); throw e }
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int = inner.read(buffer, offset, length)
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
