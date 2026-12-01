package com.riggyiptv.app.player

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.Errors
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.data.Http
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

data class PlayItem(
    val ref: MediaRef,
    val title: String,
    val subtitle: String = "",
    val image: String = "",
    val parentId: String = ""
) {
    val isLive: Boolean get() = ref.kind == ContentKind.LIVE
}

data class PlayerUi(
    val buffering: Boolean = false,
    val playing: Boolean = false,
    val error: String? = null,
    val notice: String? = null,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L
)

/**
 * Owns the single ExoPlayer instance. Handles retries for network failures, an automatic
 * HLS <-> progressive (MPEG-TS/MP4) fallback, debounced channel switching and progress saving.
 * All methods must be called on the main thread.
 */
class Playback(private val context: Context, private val scope: CoroutineScope, private val host: Host) {

    interface Host {
        /** Stream addresses to try, best first. Throws with a user-facing message if there are none. */
        fun resolveUrls(item: PlayItem): List<String>
        fun resumePositionFor(item: PlayItem): Long
        fun onStarted(item: PlayItem)
        fun onProgress(item: PlayItem, positionMs: Long, durationMs: Long, final: Boolean)
    }

    var queue by mutableStateOf<List<PlayItem>>(emptyList())
        private set
    var index by mutableStateOf(0)
        private set
    var ui by mutableStateOf(PlayerUi())
        private set

    val current: PlayItem? get() = queue.getOrNull(index)
    val isOpen: Boolean get() = queue.isNotEmpty()

    private var exo: ExoPlayer? = null
    private var usingHls = false
    private var triedOtherFormat = false
    private var retries = 0
    private var candidates: List<String> = emptyList()
    private var candidateIndex = 0
    private var pendingJob: Job? = null
    private var tickJob: Job? = null
    private var resumeOnStart = false

    fun player(): ExoPlayer = exo ?: build().also { exo = it }

    private fun build(): ExoPlayer {
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(20_000, 60_000, 2_000, 4_000)
            .build()
        val audio = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
            .build()
        return ExoPlayer.Builder(context)
            .setLoadControl(loadControl)
            .setAudioAttributes(audio, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
            .also { it.addListener(listener) }
    }

    private val listener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            ui = ui.copy(buffering = playbackState == Player.STATE_BUFFERING)
            if (playbackState == Player.STATE_READY) {
                retries = 0
                triedOtherFormat = false
                ui = ui.copy(error = null, notice = null)
            }
            if (playbackState == Player.STATE_ENDED) onEnded()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            ui = ui.copy(playing = isPlaying)
        }

        override fun onPlayerError(error: PlaybackException) = handleError(error)
    }

    // ---------- opening and switching ----------

    fun open(items: List<PlayItem>, startIndex: Int, startAtMs: Long) {
        if (items.isEmpty()) return
        saveProgress(final = true)
        pendingJob?.cancel()
        // Providers often allow one connection at a time: when leaving a live stream, close it and give
        // the server a moment to release it before opening the next stream (avoids HTTP 503/509).
        val wasLive = current?.isLive == true && exo?.isPlaying == true
        if (wasLive) exo?.stop()
        queue = items
        index = startIndex.coerceIn(0, items.lastIndex)
        retries = 0
        triedOtherFormat = false
        candidates = emptyList()
        ui = PlayerUi(buffering = true)
        current?.let { host.onStarted(it) }
        if (wasLive && current?.isLive == false) {
            pendingJob = scope.launch { delay(1_500); prepare(startAtMs, null) }
        } else {
            prepare(startAtMs, null)
        }
        startTicker()
    }

    /** Next/previous item. Live channels wrap around; episodes stop at the ends. Rapid presses are debounced. */
    fun step(delta: Int) {
        val item = current ?: return
        if (queue.size < 2) return
        val target = if (item.isLive) (index + delta).mod(queue.size) else index + delta
        if (target !in queue.indices || target == index) return
        saveProgress(final = true)
        index = target
        retries = 0
        triedOtherFormat = false
        candidates = emptyList()
        ui = PlayerUi(buffering = true)
        exo?.stop()
        pendingJob?.cancel()
        pendingJob = scope.launch {
            delay(if (item.isLive) 450L else 100L)
            val next = current ?: return@launch
            host.onStarted(next)
            prepare(if (next.isLive) 0L else host.resumePositionFor(next), null)
        }
    }

    val canStepNext: Boolean get() = current?.let { it.isLive && queue.size > 1 || index < queue.lastIndex } ?: false
    val canStepPrevious: Boolean get() = current?.let { it.isLive && queue.size > 1 || index > 0 } ?: false

    private fun looksLikeHls(url: String): Boolean {
        val path = url.substringBefore('?').lowercase()
        return path.endsWith(".m3u8") || path.endsWith(".m3u") || "/hls/" in path || "m3u8" in url.lowercase()
    }

    private fun prepare(startAtMs: Long, forceHls: Boolean?) {
        val item = current ?: return
        if (candidates.isEmpty()) {
            candidates = try {
                host.resolveUrls(item)
            } catch (e: Exception) {
                ui = PlayerUi(error = Errors.friendly(e))
                return
            }
            candidateIndex = 0
            if (candidates.isEmpty()) { ui = PlayerUi(error = "No stream address is available for this item."); return }
        }
        val url = candidates[candidateIndex.coerceIn(0, candidates.lastIndex)]
        val hls = forceHls ?: looksLikeHls(url)
        usingHls = hls
        val p = player()
        ui = ui.copy(error = null, buffering = true)
        try {
            val source = mediaSource(item, url, hls)
            if (item.isLive || startAtMs <= 0L) p.setMediaSource(source) else p.setMediaSource(source, startAtMs)
            p.prepare()
            p.playWhenReady = true
        } catch (e: Exception) {
            ui = PlayerUi(error = "This stream couldn't be opened. ${Errors.friendly(e)}")
        }
    }

    private fun mediaSource(item: PlayItem, url: String, hls: Boolean): MediaSource {
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent(item.ref.userAgent.ifBlank { Http.USER_AGENT })
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
        if (item.ref.referrer.isNotBlank()) http.setDefaultRequestProperties(mapOf("Referer" to item.ref.referrer))
        val dataSource = DefaultDataSource.Factory(context, http)
        val mediaItem = MediaItem.Builder()
            .setUri(url)
            .setMimeType(if (hls) MimeTypes.APPLICATION_M3U8 else null)
            .build()
        return if (hls) {
            HlsMediaSource.Factory(dataSource).createMediaSource(mediaItem)
        } else {
            val extractors = DefaultExtractorsFactory()
                .setTsExtractorFlags(DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES)
            ProgressiveMediaSource.Factory(dataSource, extractors).createMediaSource(mediaItem)
        }
    }

    // ---------- errors ----------

    private fun handleError(error: PlaybackException) {
        val p = exo ?: return
        if (current == null) return
        val position = p.currentPosition.coerceAtLeast(0L)
        if (error.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW) {
            p.seekToDefaultPosition()
            p.prepare()
            return
        }
        if (!triedOtherFormat && error.errorCode in FORMAT_ERRORS) {
            triedOtherFormat = true
            ui = ui.copy(notice = "Trying another stream format…")
            prepare(position, !usingHls)
            return
        }
        val http = (error.cause as? HttpDataSource.InvalidResponseCodeException)?.responseCode
        val transient = error.errorCode in NETWORK_ERRORS || (http != null && http >= 500)
        val isCatchup = current?.ref?.kind == ContentKind.CATCHUP
        val maxRetries = if (isCatchup) 1 else MAX_RETRIES
        // Another address variant to try (catch-up): move on rather than repeating a failing one.
        if (candidateIndex < candidates.lastIndex && (isCatchup || !transient || retries >= maxRetries)) {
            candidateIndex++
            retries = 0
            triedOtherFormat = false
            ui = ui.copy(buffering = true, error = null, notice = "Trying another way to play this (${candidateIndex + 1} of ${candidates.size})…")
            pendingJob?.cancel()
            pendingJob = scope.launch { delay(if (http == 503 || http == 509) 1_500L else 400L); prepare(position, null) }
            return
        }
        if (transient && retries < maxRetries) {
            retries++
            ui = ui.copy(buffering = true, error = null, notice = "Connection problem. Retrying ($retries of $maxRetries)…")
            pendingJob?.cancel()
            pendingJob = scope.launch {
                delay(1_500L * retries)
                prepare(position, usingHls)
            }
            return
        }
        val detail = describe(error, http)
        ui = ui.copy(
            buffering = false, playing = false, notice = null,
            error = if (isCatchup) "Your provider didn't play this catch-up programme. $detail (Tried ${candidates.size} address formats.)" else detail
        )
    }

    private fun describe(error: PlaybackException, http: Int?): String = when {
        http == 401 || http == 403 -> "Your provider refused this stream (HTTP $http). The account may have expired or reached its connection limit."
        http == 404 || http == 410 -> "This stream isn't available from your provider right now (HTTP $http)."
        http != null && http >= 500 -> "Your provider's server had a problem (HTTP $http). Try again later."
        http != null -> "The stream server answered with HTTP $http."
        error.errorCode in NETWORK_ERRORS -> "The stream couldn't be reached. Check your internet connection, then try again."
        error.errorCode in DECODER_ERRORS -> "This device can't decode this stream's video or audio format."
        error.errorCode in FORMAT_ERRORS -> "The stream format wasn't recognised. Try another Live stream format in Settings."
        else -> "Playback failed (${error.errorCodeName})."
    }

    private fun onEnded() {
        val item = current ?: return
        if (item.isLive) {
            // A live stream shouldn't end; reconnect a few times before giving up.
            if (retries < MAX_RETRIES) {
                retries++
                pendingJob?.cancel()
                pendingJob = scope.launch { delay(1_000); prepare(0L, usingHls) }
            } else {
                ui = ui.copy(error = "The live stream stopped.", buffering = false)
            }
            return
        }
        saveProgress(final = true)
        if (item.ref.kind == ContentKind.EPISODE && index < queue.lastIndex) {
            ui = ui.copy(notice = "Playing the next episode")
            step(1)
        }
    }

    // ---------- controls ----------

    fun retry() {
        val p = exo
        retries = 0
        triedOtherFormat = false
        candidates = emptyList()
        ui = ui.copy(error = null, notice = null, buffering = true)
        prepare(if (current?.isLive == true) 0L else (p?.currentPosition ?: 0L), null)
    }

    fun togglePlay() {
        val p = exo ?: return
        when {
            ui.error != null -> retry()
            p.playbackState == Player.STATE_ENDED -> { p.seekTo(0); p.play() }
            p.isPlaying || p.playWhenReady -> p.pause()
            else -> {
                if (current?.isLive == true) p.seekToDefaultPosition()
                p.play()
            }
        }
    }

    fun seekBy(deltaMs: Long) {
        val p = exo ?: return
        if (current?.isLive != false) return
        val dur = p.duration
        if (dur == C.TIME_UNSET || dur <= 0) return
        p.seekTo((p.currentPosition + deltaMs).coerceIn(0L, dur))
        ui = ui.copy(positionMs = p.currentPosition)
    }

    fun close() {
        saveProgress(final = true)
        pendingJob?.cancel()
        tickJob?.cancel()
        exo?.stop()
        exo?.clearMediaItems()
        queue = emptyList()
        index = 0
        ui = PlayerUi()
    }

    fun onStop() {
        resumeOnStart = exo?.playWhenReady == true && isOpen
        exo?.pause()
        saveProgress(final = true)
    }

    fun onStart() {
        if (!isOpen || !resumeOnStart) return
        if (current?.isLive == true) exo?.seekToDefaultPosition()
        exo?.play()
    }

    fun release() {
        tickJob?.cancel()
        pendingJob?.cancel()
        exo?.removeListener(listener)
        exo?.release()
        exo = null
    }

    private fun startTicker() {
        tickJob?.cancel()
        tickJob = scope.launch {
            var ticks = 0
            while (isActive && isOpen) {
                exo?.let { p ->
                    val d = p.duration
                    ui = ui.copy(
                        positionMs = p.currentPosition.coerceAtLeast(0L),
                        durationMs = if (d == C.TIME_UNSET || d < 0) 0L else d
                    )
                }
                ticks++
                if (ticks % 15 == 0) saveProgress(final = false)
                delay(1_000)
            }
        }
    }

    private fun saveProgress(final: Boolean) {
        val item = current ?: return
        val p = exo ?: return
        if (item.isLive) return
        val d = p.duration
        if (d == C.TIME_UNSET || d <= 0) return
        host.onProgress(item, p.currentPosition.coerceAtLeast(0L), d, final)
    }

    companion object {
        private const val MAX_RETRIES = 3

        private val NETWORK_ERRORS = setOf(
            PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
            PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
            PlaybackException.ERROR_CODE_IO_UNSPECIFIED,
            PlaybackException.ERROR_CODE_TIMEOUT
        )
        private val FORMAT_ERRORS = setOf(
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
            PlaybackException.ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_MANIFEST_MALFORMED
        )
        private val DECODER_ERRORS = setOf(
            PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
            PlaybackException.ERROR_CODE_DECODER_QUERY_FAILED,
            PlaybackException.ERROR_CODE_DECODING_FAILED,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES,
            PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
        )
    }
}
