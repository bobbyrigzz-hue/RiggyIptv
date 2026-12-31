package com.riggyiptv.app.player

import android.content.Context
import android.media.MediaFormat
import android.os.HandlerThread
import android.os.Process
import android.os.SystemClock
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.referentialEqualityPolicy
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.LoadEventInfo
import androidx.media3.exoplayer.source.MediaLoadData
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import androidx.media3.exoplayer.video.VideoFrameMetadataListener
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import com.riggyiptv.app.core.Catchup
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.Errors
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.PaceMeter
import com.riggyiptv.app.core.SubtitleChoice
import com.riggyiptv.app.core.languageName
import com.riggyiptv.app.core.soundKey
import com.riggyiptv.app.data.Http
import com.riggyiptv.app.data.Trouble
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
    val parentId: String = "",
    /** Catch-up: when the programme started (ms), so skipping can't go past "now". */
    val airedFrom: Long = 0L
) {
    val isLive: Boolean get() = ref.kind == ContentKind.LIVE
}

data class PlayerUi(
    val buffering: Boolean = false,
    val playing: Boolean = false,
    val error: String? = null,
    val notice: String? = null,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    /** The provider says the account is still in use; the player keeps trying. */
    val providerBusy: Boolean = false,
    /** Why there is no picture although it plays. */
    val blind: String? = null
)

/** A sound or subtitle track; [language] is "en", or nothing when it isn't said, and [name] what it's called besides. */
data class TrackChoice(val label: String, val language: String, val name: String, val selected: Boolean, val apply: () -> Unit)

/** Which language the sound is wanted in, and which subtitles for what, as they were chosen before. */
interface Languages {
    val sound: String
    fun subtitles(key: String): SubtitleChoice?
    fun chooseSound(language: String)
    fun chooseSubtitles(key: String, to: SubtitleChoice?)
}

/**
 * Owns the single ExoPlayer instance. Handles retries for network failures, an automatic
 * HLS <-> progressive (MPEG-TS/MP4) fallback, debounced channel switching and progress saving.
 * All methods must be called on the main thread.
 */
class Playback(private val context: Context, private val scope: CoroutineScope, private val host: Host) {

    interface Host {
        /** Stream addresses to try, best first. Throws with a user-facing message if there are none. */
        fun resolveUrls(item: PlayItem): List<String>
        /** Addresses for a recording from [minute] into it. */
        fun catchupUrls(item: PlayItem, minute: Int): List<String>
        fun resumePositionFor(item: PlayItem): Long
        fun onStarted(item: PlayItem)
        fun onProgress(item: PlayItem, positionMs: Long, durationMs: Long, final: Boolean)
        /** When a button was last pressed ([SystemClock.elapsedRealtime]). */
        fun lastTouch(): Long
        /** The sleep timer has run out. */
        fun onSleep()
        /** A film, a recording or the last episode is over. */
        fun onFinished()
    }

    /** Compared by being the same list or not: it can hold every channel there is. */
    var queue by mutableStateOf<List<PlayItem>>(emptyList(), referentialEqualityPolicy())
        private set
    var index by mutableStateOf(0)
        private set
    var ui by mutableStateOf(PlayerUi())
        private set

    val current: PlayItem? by derivedStateOf { queue.getOrNull(index) }
    val isOpen: Boolean get() = queue.isNotEmpty()
    val isCatchup: Boolean get() = current?.ref?.kind == ContentKind.CATCHUP
    val canSeek: Boolean get() = current?.isLive == false && ui.durationMs > 0
    /** Skipping inside catch-up goes by whole minutes, because that's how providers keep recordings. */
    val skipBackMs: Long get() = if (isCatchup) 60_000L else 10_000L
    val skipForwardMs: Long get() = if (isCatchup) 60_000L else 30_000L

    /** Catch-up: how far into the programme the current stream starts. */
    private var baseMs = 0L
    /** Where a run of skips is heading; done once the presses stop. */
    private var scrubTo: Long? = null
    private var scrubJob: Job? = null
    private var lastStepAt = 0L
    private var liveStops = 0
    private var liveStopsSince = 0L
    private var pausedAt = 0L

    /** The player in use. */
    private var exo: ExoPlayer? by mutableStateOf(null)
    /** Films have a player of their own, because only they keep what was just played. Each is made once and stays. */
    private var channelPlayer: ExoPlayer? = null
    private var filmPlayer: ExoPlayer? = null
    /** Both work on this thread, so one has let go of the TV's decoder before the other asks for it. */
    private val thread by lazy { HandlerThread("riggy-player", Process.THREAD_PRIORITY_AUDIO).apply { start() } }
    private var usingHls = false
    private var triedOtherFormat = false
    private var retries = 0
    private var candidates: List<String> = emptyList()
    private var candidateIndex = 0
    private var pendingJob: Job? = null
    private var tickJob: Job? = null
    private var resumeOnStart = false

    /** How many pictures a second what's playing has, for the TV to be set to (see [MatchedMotion]). 0 until it's known. */
    var pace by mutableStateOf(0f)
        private set
    /** Whether anybody wants to know that. */
    var measures = false
        set(v) {
            if (field == v) return
            field = v
            pace = 0f
            for (p in listOfNotNull(channelPlayer, filmPlayer)) measure(p)
        }
    /** Sound is always worked out here (see [Decoders]). */
    var plainSound = false
        set(v) { if (field != v) { field = v; makeAnew() } }
    /** Loud and quiet channels are played equally loud (see [EvenSound]). */
    var evenSound = false
        set(v) { if (field != v) { field = v; makeAnew() } }

    /** The players are made for one way of doing sound. */
    private fun makeAnew() {
        val old = listOfNotNull(channelPlayer, filmPlayer)
        if (old.isEmpty()) return
        halt()
        exo = null; channelPlayer = null; filmPlayer = null
        old.forEach { it.release() }
        if (isOpen) retry()
    }

    // ---------- the next episode ----------

    /** Whether the next episode begins by itself. */
    var autoplay = true
    /** Seconds until it does; nothing while that isn't near. */
    var upNext by mutableStateOf<Int?>(null); private set
    private var stays = false
    val nextEpisode: PlayItem? get() = if (current?.ref?.kind == ContentKind.EPISODE) queue.getOrNull(index + 1) else null

    /** An episode that was opened by itself gets the others of its series around it. */
    fun surround(all: List<PlayItem>) {
        val now = current ?: return
        val at = all.indexOfFirst { it.ref.key == now.ref.key }
        if (queue.size != 1 || at < 0 || all.size < 2) return
        queue = all
        index = at
    }

    /** Somebody wants to see the end of this one. */
    fun stay() { stays = true; upNext = null }

    private fun watchNext() {
        val left = ui.durationMs - ui.positionMs
        val s = if (!autoplay || stays || ui.error != null || scrubTo != null || ui.durationMs < 120_000L || left !in 0..NEXT_MS || nextEpisode == null) null else ((left + 999) / 1000).toInt()
        if (s != upNext) upNext = s
    }

    // ---------- lips and words ----------

    /** By how many milliseconds the sound comes later than the picture: for everything, and for some channels and films besides. */
    var laterBy: (String) -> Int = { 0 }
    private fun lips() { Decoders.soundLaterMs = current?.let { laterBy(soundKey(it.ref, it.parentId)) } ?: 0 }
    /** It has been changed. */
    fun lipsMoved() = lips()

    // ---------- speed ----------

    /** Films and recordings can be watched faster or slower. */
    var speed by mutableStateOf(1f); private set

    fun nextSpeed() {
        if (current?.isLive != false) return
        val to = SPEEDS[(SPEEDS.indexOf(speed) + 1) % SPEEDS.size]
        speed = to
        exo?.setPlaybackSpeed(to)
        flash(if (to == 1f) "Normal speed" else "Speed ${times(to)}")
        // Dolby that goes to the TV as it is can't be: the player then says that it's back at the normal speed.
        scope.launch {
            delay(900)
            if (speed == to && to != 1f && exo?.let { it.isPlaying && it.playbackParameters.speed != to } == true) {
                speed = 1f
                flash("This sound can't be played faster or slower. It can when Sound in Settings is on Always decode.", 6_000L)
            }
        }
    }
    private var tvChangedAt = -60_000L
    /** The TV is told to show another number of pictures a second. */
    fun tvChanges() { tvChangedAt = SystemClock.elapsedRealtime() }

    private fun measure(p: ExoPlayer) = p.setVideoFrameMetadataListener(if (measures) Paces(p) else VideoFrameMetadataListener { _, _, _, _ -> })

    /** Runs on the player's own thread, for every picture. */
    private inner class Paces(private val p: ExoPlayer) : VideoFrameMetadataListener {
        private val meter = PaceMeter()
        private var format: Format? = null
        private var said = 0f
        override fun onVideoFrameAboutToBeRendered(presentationTimeUs: Long, releaseTimeNs: Long, format: Format, mediaFormat: MediaFormat?) {
            if (format !== this.format) { this.format = format; said = 0f; meter.begin() }
            val fps = meter.add(presentationTimeUs)
            if (fps > 0f && fps != said) { said = fps; scope.launch { if (measures && p === exo && isOpen) pace = fps } }
        }
    }

    fun player(): ExoPlayer = exo ?: choosePlayer()

    /** How the provider sends it. */
    val sentAs: String get() = if (usingHls) "HLS, in short parts" else candidates.getOrNull(candidateIndex)?.substringBefore('?')?.substringAfterLast('/')?.substringAfterLast('.', "")?.uppercase()
        .let { when (it) { "MP4", "MKV", "AVI", "M4V", "MOV", "WEBM" -> it; "TS", "", null -> "MPEG-TS"; else -> if (it.length > 4) "MPEG-TS" else it } }

    /** What the picture is taken from; nothing until something has been played. */
    val onScreen: ExoPlayer? get() = exo

    private fun choosePlayer(): ExoPlayer {
        val film = current?.ref?.kind == ContentKind.MOVIE || current?.ref?.kind == ContentKind.EPISODE
        val p = if (film) filmPlayer ?: build(true).also { filmPlayer = it } else channelPlayer ?: build(false).also { channelPlayer = it }
        if (exo !== p) exo = p
        return p
    }

    /** Making a player takes a slow TV a moment: done while nothing is happening, so the first channel needn't wait for it. */
    fun getReady() { if (exo == null) choosePlayer() }

    /** Stops and drops the connection at once, so the account is free for the next stream. */
    private fun halt() {
        exo?.stop()
        StreamHttp.hangUp()
    }

    private fun build(film: Boolean): ExoPlayer {
        val audio = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
            .build()
        val reading = Reading.with(film)
        return ExoPlayer.Builder(context, Decoders(context, plainSound, evenSound))
            .setLoadControl(reading)
            .setPlaybackLooper(thread.looper)
            .setAudioAttributes(audio, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
            .also {
                readings[it] = reading
                it.addListener(Listener(it))
                it.addAnalyticsListener(Loads(it))
                if (measures) measure(it)
                if (com.riggyiptv.app.BuildConfig.DEBUG) it.addAnalyticsListener(androidx.media3.exoplayer.util.EventLogger())
                // Subtitles stay off until someone turns them on.
                it.trackSelectionParameters = it.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
            }
    }

    private inner class Listener(private val p: ExoPlayer) : Player.Listener {
        /** The other player may still have something to say after it was stopped. */
        private val mine get() = p === exo

        override fun onPlaybackStateChanged(playbackState: Int) {
            if (!mine) return
            ui = ui.copy(buffering = playbackState == Player.STATE_BUFFERING)
            if (playbackState == Player.STATE_READY) {
                retries = 0
                triedOtherFormat = false
                ui = ui.copy(error = null, notice = null, providerBusy = false)
            }
            if (playbackState == Player.STATE_ENDED) onEnded()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (mine) ui = ui.copy(playing = isPlaying)
        }

        /** Changing the TV over takes its sound away for a moment too, which counts as headphones that were pulled out. */
        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (mine && !playWhenReady && reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY && SystemClock.elapsedRealtime() - tvChangedAt < 10_000L) p.play()
        }

        /** The player says nothing when there is a picture or sound in what comes that the TV can't do: it's just dark, or silent. */
        override fun onTracksChanged(tracks: Tracks) {
            if (!mine || tracks.isEmpty) return
            fun lacking(type: Int) = if (tracks.containsType(type) && !tracks.isTypeSupported(type, true)) tracks.groups.first { it.type == type }.getTrackFormat(0) else null
            val what = when (current?.ref?.kind) { ContentKind.LIVE -> "channel"; ContentKind.CATCHUP -> "programme"; ContentKind.EPISODE -> "episode"; else -> "film" }
            val picture = lacking(C.TRACK_TYPE_VIDEO)
            ui = ui.copy(blind = picture?.let { "This TV can't show this $what's picture${called(it)}. " + if (what == "channel") "Many channels are there more than once: try it in HD or FHD." else "Your provider may have it in another quality." })
            if (picture == null) lacking(C.TRACK_TYPE_AUDIO)?.let { flash("This TV can't play this $what's sound${called(it)}.", 8_000L) }
            // Of several subtitles in one language, the ones that were chosen.
            val wanted = current?.let { languages?.subtitles(soundKey(it.ref, it.parentId)) } ?: return
            val all = subtitleTracks
            if (all.any { it.selected && it.name != wanted.name }) all.firstOrNull { it.language == wanted.language && it.name == wanted.name }?.apply?.invoke()
        }

        override fun onVideoSizeChanged(videoSize: VideoSize) {
            if (mine && isOpen && videoSize.width > 0) Trouble.doing = "playing ${kind()}, ${videoSize.width} by ${videoSize.height}"
        }

        override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
            if (p.currentMediaItemIndex > 0) p.removeMediaItems(0, p.currentMediaItemIndex)
        }

        override fun onPlayerError(error: PlaybackException) { if (mine) handleError(error) }
    }

    /**
     * A live stream that ends was cut off. The next connection is lined up while the last few seconds still
     * play, so most cuts are never seen.
     */
    private inner class Loads(private val p: ExoPlayer) : AnalyticsListener {
        override fun onLoadCompleted(eventTime: AnalyticsListener.EventTime, load: LoadEventInfo, data: MediaLoadData) {
            if (p !== exo) return
            if (current?.isLive != true || usingHls || data.dataType != C.DATA_TYPE_MEDIA_PROGRESSIVE_LIVE && data.dataType != C.DATA_TYPE_MEDIA) return
            if (p.currentMediaItemIndex < p.mediaItemCount - 1 || p.playbackState == Player.STATE_IDLE) return
            if (!countStop()) return
            relayJob?.cancel()
            relayJob = scope.launch {
                delay(if (liveStops < 4) 100L else 1_500L)
                val item = current ?: return@launch
                val url = candidates.getOrNull(candidateIndex) ?: return@launch
                if (item.isLive && p.playbackState != Player.STATE_IDLE && p.currentMediaItemIndex == p.mediaItemCount - 1) {
                    p.addMediaSource(mediaSource(item, url, false))
                    if (p.playbackState == Player.STATE_ENDED) p.seekToNextMediaItem()
                }
            }
        }
    }
    private var relayJob: Job? = null

    /** False once a channel has been cut off more than ten times in a minute. */
    private fun countStop(): Boolean {
        val now = System.currentTimeMillis()
        if (now - liveStopsSince > 60_000L) { liveStops = 0; liveStopsSince = now }
        return ++liveStops <= 10
    }

    // ---------- opening and switching ----------

    fun open(items: List<PlayItem>, startIndex: Int, startAtMs: Long) {
        if (items.isEmpty()) return
        saveProgress(final = true)
        pendingJob?.cancel()
        cancelScrub()
        // Providers often allow one connection at a time: close the old one first. If the provider still
        // counts it for a moment, the next stream waits and tries again by itself (see StreamHttp).
        halt()
        baseMs = 0L
        liveStops = 0
        thaws = 0
        lively = 0
        calm()
        waited = 0; halves = 0; waitsFrom = 0L
        pausedAt = 0L
        queue = items
        index = startIndex.coerceIn(0, items.lastIndex)
        stays = false; upNext = null
        speed = 1f
        choosePlayer()
        Trouble.doing = "opening ${kind()}"
        retries = 0
        triedOtherFormat = false
        candidates = emptyList()
        ui = PlayerUi(buffering = true)
        waitingSince = 0L
        pace = 0f
        current?.let { host.onStarted(it) }
        if (isCatchup) openCatchup(startAtMs, 0L) else prepare(startAtMs, null)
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
        stays = false; upNext = null
        retries = 0
        triedOtherFormat = false
        candidates = emptyList()
        ui = PlayerUi(buffering = true)
        waitingSince = 0L
        pace = 0f
        cancelScrub()
        baseMs = 0L
        liveStops = 0
        thaws = 0
        lively = 0
        calm()
        pausedAt = 0L
        halt()
        pendingJob?.cancel()
        // The first press changes at once; a run of presses only opens the channel it ends on.
        val now = System.currentTimeMillis()
        val quick = now - lastStepAt < 1_200L
        lastStepAt = now
        pendingJob = scope.launch {
            delay(if (quick) 450L else 60L)
            val next = current ?: return@launch
            host.onStarted(next)
            prepare(if (next.isLive) 0L else host.resumePositionFor(next), null)
        }
    }

    /** The same channel with another kind of picture takes this one's place in the list. */
    fun instead(item: PlayItem) {
        val now = current ?: return
        if (!now.isLive || item.ref.key == now.ref.key) return
        // Mostly they stand side by side in the list already.
        val near = ((index - 30).coerceAtLeast(0)..(index + 30).coerceAtMost(queue.lastIndex)).firstOrNull { queue[it].ref.key == item.ref.key }
        val list = queue
        if (near != null) open(list, near, 0L) else open(Instead(if (list is Instead && list.at == index) list.all else list, index, item), index, 0L)
    }

    /** A list with one of its places taken by something else. It can hold every channel there is, so it isn't copied. */
    private class Instead(val all: List<PlayItem>, val at: Int, private val item: PlayItem) : AbstractList<PlayItem>(), RandomAccess {
        override val size: Int get() = all.size
        override fun get(index: Int): PlayItem = if (index == at) item else all[index]
        override fun equals(other: Any?): Boolean = other === this
        override fun hashCode(): Int = System.identityHashCode(this)
    }

    /** It keeps stopping, because what comes is too much for the line. Until somebody says that it's all right. */
    var struggles by mutableStateOf(false); private set
    private var putsUp = false
    private var stopped = 0L
    private val stops = ArrayDeque<Long>()
    fun putUp() { putsUp = true; struggles = false }
    /** For a picture of it: as if it had stopped three times. */
    fun pretendStops() { val now = SystemClock.elapsedRealtime(); repeat(3) { stops.addLast(now) }; struggles = true }
    private fun calm() { struggles = false; putsUp = false; stopped = 0L; stops.clear() }

    /** Three stops within two minutes, each of a second or more, or one that takes twelve seconds. (Not when the provider has no connection free.) */
    private fun watchStops(p: ExoPlayer) {
        val now = SystemClock.elapsedRealtime()
        val waits = p.playbackState == Player.STATE_BUFFERING && p.playWhenReady && ui.error == null && !ui.providerBusy && lively > 6
        if (!waits) {
            if (stopped > 0L && now - stopped >= 1_000L && p.playbackState == Player.STATE_READY) stops.addLast(now)
            stopped = 0L
        } else if (stopped == 0L) stopped = now
        if (waits && waitsFrom == 0L) waitsFrom = now
        else if (!waits) { if (waitsFrom > 0L && now - waitsFrom >= 1_000L && p.isPlaying) waited++; if (p.isPlaying || waitsFrom > 0L && now - waitsFrom > 60_000L) waitsFrom = 0L }
        if (p.isPlaying) { halves++; onUntil = now }
        while (stops.isNotEmpty() && now - stops.first() > 120_000L) stops.removeFirst()
        val hard = !putsUp && (stops.size >= 3 || stopped > 0L && (now - stopped > 12_000L || stops.size == 2 && now - stopped > 1_000L))
        if (hard != struggles) struggles = hard
    }

    /** How the last channel went: how often it had to wait, for how many minutes it was on, and how many seconds ago that was. */
    class Went(val stops: Int, val minutes: Int, val ago: Long)
    fun lately() = Went(waited, halves / 120, if (onUntil == 0L) Long.MAX_VALUE else (SystemClock.elapsedRealtime() - onUntil) / 1_000)
    private var waited = 0
    private var halves = 0
    private var onUntil = 0L
    private var waitsFrom = 0L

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
        EvenSound.playing = soundKey(item.ref, item.parentId)
        lips()
        val p = player()
        speak(p, item)
        if (p.playbackParameters.speed != speed) p.setPlaybackSpeed(speed)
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
        val headers = if (item.ref.referrer.isNotBlank()) mapOf("Referer" to item.ref.referrer) else emptyMap()
        val http = StreamHttp.factory(item.ref.userAgent.ifBlank { Http.USER_AGENT }, headers, single = !hls, onBusy = ::showBusy)
        val dataSource = DefaultDataSource.Factory(context, http)
        val mediaItem = MediaItem.Builder()
            .setUri(url)
            .setMimeType(if (hls) MimeTypes.APPLICATION_M3U8 else null)
            .build()
        return if (hls) {
            HlsMediaSource.Factory(dataSource).setLoadErrorHandlingPolicy(policy).createMediaSource(mediaItem)
        } else {
            // Films from discs have DTS under a number that means something else in some channels.
            val disc = if (item.isLive || item.ref.kind == ContentKind.CATCHUP) 0 else DefaultTsPayloadReaderFactory.FLAG_ENABLE_HDMV_DTS_AUDIO_STREAMS
            val plain = DefaultExtractorsFactory()
                .setTsExtractorFlags(DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES or disc)
            // Channels and recordings are put together from pieces, each with a clock of its own.
            val extractors = if (item.isLive || item.ref.kind == ContentKind.CATCHUP) SteadyExtractors(plain) else plain
            ProgressiveMediaSource.Factory(dataSource, extractors).setLoadErrorHandlingPolicy(policy).createMediaSource(mediaItem)
        }
    }

    /**
     * What to do when a connection drops part-way: carry on from the same place, for as long as each new
     * connection gets somewhere. Refusals are already waited out in [StreamHttp].
     */
    private inner class DropPolicy : DefaultLoadErrorHandlingPolicy() {
        override fun getMinimumLoadableRetryCount(dataType: Int): Int = 6
        override fun getFallbackSelectionFor(
            options: LoadErrorHandlingPolicy.FallbackOptions, info: LoadErrorHandlingPolicy.LoadErrorInfo
        ): LoadErrorHandlingPolicy.FallbackSelection? = null
        override fun getRetryDelayMsFor(info: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
            val e = info.exception
            if (e is HttpDataSource.HttpDataSourceException && e.type == HttpDataSource.HttpDataSourceException.TYPE_OPEN) return C.TIME_UNSET
            if (super.getRetryDelayMsFor(info) == C.TIME_UNSET) return C.TIME_UNSET
            return if (info.errorCount <= 1) 200L else 1_000L
        }
    }
    private val policy = DropPolicy()

    /** When the player last did something useful while loading a channel; see [unstick]. */
    private var waitingSince = 0L
    /** How much had come in when more last came, and when that was. */
    private var had = 0L
    private var cameAt = 0L
    private val readings = java.util.WeakHashMap<ExoPlayer, Reading>()

    /**
     * Opens a stream afresh when it's connected but never gets going, rather than spinning for ever. With more
     * loaded than it can be waiting for, the video decoder is stuck; and when nothing has come in for ten seconds, the line is.
     */
    private fun unstick(p: ExoPlayer) {
        val now = System.currentTimeMillis()
        val waiting = p.playbackState == Player.STATE_BUFFERING && p.playWhenReady && scrubTo == null
        val have = p.totalBufferedDuration
        if (!waiting || waitingSince == 0L) { waitingSince = now; had = have; cameAt = now; return }
        if (have > had + 100L || have < had) { had = have; cameAt = now }
        val loaded = have > (readings[p]?.plenty ?: 2_000L)
        if (now - waitingSince < 3_500L || !loaded && (now - maxOf(cameAt, waitingSince) < 10_000L || current?.isLive != true)) return
        waitingSince = now
        if (!countStop()) return
        val at = p.currentPosition.coerceAtLeast(0L)
        halt()
        if (isCatchup) openCatchup(ui.positionMs, 0L) else prepare(if (current?.isLive == true) 0L else at, usingHls)
    }

    private var pictures = 0
    private var picturesAt = 0L
    /** Half seconds in which the picture really moved. A radio channel that shows one still never has any. */
    private var lively = 0
    private var thaws = 0
    private var thawedAt = 0L

    /**
     * A channel that seems to play while its picture stands still: the decoder has given up, or what comes can't be shown
     * for some other reason. It's opened afresh, a few times at most.
     */
    private fun thaw(p: ExoPlayer) {
        val now = System.currentTimeMillis()
        val c = p.videoDecoderCounters?.also { it.ensureUpdated() }
        // With nothing to draw on, pictures are skipped instead of shown.
        val n = if (c == null) 0 else c.renderedOutputBufferCount + c.skippedOutputBufferCount
        if (n != pictures || !p.isPlaying) {
            if (n - pictures >= 3) lively++
            pictures = n
            picturesAt = now
            return
        }
        if (now - picturesAt < 5_000L || lively < 6) return
        if (now - thawedAt > 600_000L) thaws = 0
        if (thaws >= 3 || !countStop()) return
        thaws++
        thawedAt = now
        picturesAt = now
        halt()
        prepare(0L, usingHls)
    }

    private var decoderStops = 0
    private var decoderStopsSince = 0L
    /** False once the decoder has failed more than three times in half a minute: then it really can't do it. */
    private fun countDecoder(): Boolean {
        val now = System.currentTimeMillis()
        if (now - decoderStopsSince > 30_000L) { decoderStops = 0; decoderStopsSince = now }
        return ++decoderStops <= 3
    }

    private fun showBusy() { scope.launch { waitingSince = System.currentTimeMillis(); if (isOpen && ui.error == null && ui.buffering) ui = ui.copy(providerBusy = true) } }

    // ---------- errors ----------

    private fun handleError(error: PlaybackException) {
        val p = exo ?: return
        if (current == null) return
        val position = if (isCatchup) 0L else p.currentPosition.coerceAtLeast(0L)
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
        // The TV's decoder hadn't let go of the last channel yet, or was taken away: it is free again in a moment. When it's
        // the one for sound that fails again, the app does without it.
        val sound = (error as? ExoPlaybackException)?.takeIf { it.type == ExoPlaybackException.TYPE_RENDERER }?.rendererFormat?.sampleMimeType?.takeIf { MimeTypes.isAudio(it) }
        if (sound != null && error.errorCode in DECODER_ERRORS && decoderStops > 0 && Decoders.doWithout(sound)) decoderStops = 0
        if (error.errorCode in DECODER_BUSY && countDecoder()) {
            ui = ui.copy(buffering = true, error = null)
            halt()
            pendingJob?.cancel()
            pendingJob = scope.launch {
                delay(300L * decoderStops * decoderStops)
                if (isCatchup) openCatchup(ui.positionMs, 0L) else prepare(if (current?.isLive == true) 0L else position, usingHls)
            }
            return
        }
        val http = (error.cause as? HttpDataSource.InvalidResponseCodeException)?.responseCode
        val transient = error.errorCode in NETWORK_ERRORS || (http != null && http >= 500)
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
                if (isCatchup) openCatchup(ui.positionMs, 0L) else prepare(position, usingHls)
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
        generateSequence(error.cause) { it.cause }.take(6).any { it is javax.net.ssl.SSLException } -> "The secure (https) connection to your provider's stream server failed. ${Errors.secure(error)}"
        error.errorCode in NETWORK_ERRORS -> "The stream couldn't be reached. Check your internet connection, then try again."
        error.errorCode in DECODER_ERRORS -> "This device can't decode this stream's video or audio format."
        error.errorCode in FORMAT_ERRORS -> "The stream format wasn't recognised. Try another Live stream format in Settings."
        else -> "Playback failed (${error.errorCodeName})."
    }

    private fun onEnded() {
        val item = current ?: return
        if (item.isLive) {
            // The next connection is already on its way (see loads).
            if (relayJob?.isActive == true) { ui = ui.copy(buffering = true); return }
            if (usingHls && countStop()) {
                ui = ui.copy(buffering = true)
                pendingJob?.cancel()
                pendingJob = scope.launch { delay(if (liveStops < 3) 200L else 1_500L); prepare(0L, true) }
            } else {
                ui = ui.copy(error = "The live stream stopped.", buffering = false)
            }
            return
        }
        // A recording that was cut off part-way: ask for the rest.
        if (isCatchup && ui.durationMs > 0 && ui.positionMs < ui.durationMs - 180_000L && retries < 2 &&
            (item.airedFrom == 0L || item.airedFrom + ui.durationMs < System.currentTimeMillis())) {
            retries++
            openCatchup(ui.positionMs, 500L)
            return
        }
        saveProgress(final = true)
        if (nextEpisode != null && autoplay && !stays) {
            ui = ui.copy(notice = "Playing the next episode")
            step(1)
        // One that was over before it began isn't what the provider said it was: that's for the page of errors, not for going back.
        } else if (ui.positionMs > 20_000L || ui.durationMs > 60_000L) host.onFinished()
    }

    // ---------- controls ----------

    fun retry() {
        val at = ui.positionMs
        retries = 0
        liveStops = 0
        triedOtherFormat = false
        candidates = emptyList()
        ui = ui.copy(error = null, notice = null, buffering = true)
        if (isCatchup) openCatchup(at, 0L) else prepare(if (current?.isLive == true) 0L else at, null)
    }

    fun togglePlay() {
        val p = exo ?: return
        when {
            ui.error != null -> retry()
            p.playbackState == Player.STATE_ENDED -> if (isCatchup) openCatchup(0L, 0L) else { p.seekTo(0); p.play() }
            p.playbackState == Player.STATE_IDLE && pendingJob?.isActive != true -> goOn()
            p.isPlaying || p.playWhenReady -> { pausedAt = System.currentTimeMillis(); p.pause() }
            // A channel paused for a while starts again at what's on now.
            current?.isLive == true && System.currentTimeMillis() - pausedAt > 10_000L -> { halt(); ui = ui.copy(buffering = true); prepare(0L, usingHls) }
            else -> p.play()
        }
    }

    /** Skips by [deltaMs]. Quick or held presses add up and jump once, instead of a jump for each press. */
    fun seekBy(deltaMs: Long) {
        if (!canSeek) return
        val from = scrubTo ?: ui.positionMs
        var to = (from + deltaMs).coerceIn(0L, (ui.durationMs - 1_000L).coerceAtLeast(0L))
        if (isCatchup) {
            // A programme that's still on can only be watched up to now.
            val aired = current?.airedFrom ?: 0L
            if (aired > 0L) to = to.coerceAtMost((System.currentTimeMillis() - aired - 60_000L).coerceAtLeast(0L))
        }
        scrubTo = to
        ui = ui.copy(positionMs = to)
        scrubJob?.cancel()
        scrubJob = scope.launch {
            delay(450L)
            val target = scrubTo ?: return@launch
            scrubTo = null
            if (isCatchup) openCatchup(target, 0L) else exo?.seekTo(target)
        }
    }

    val isScrubbing: Boolean get() = scrubTo != null
    private fun cancelScrub() { scrubJob?.cancel(); relayJob?.cancel(); scrubTo = null }

    /** Plays a recording from [atMs] by asking the provider for it from that minute. */
    private fun openCatchup(atMs: Long, wait: Long) {
        val item = current ?: return
        val minute = (atMs / 60_000L).toInt()
        halt()
        val urls = try { host.catchupUrls(item, minute) } catch (e: Exception) { ui = PlayerUi(error = Errors.friendly(e)); return }
        // Stay with the kind of address that worked.
        val keep = candidateIndex
        val same = candidates.size == urls.size
        candidates = urls
        candidateIndex = if (same) keep else 0
        baseMs = minute * 60_000L
        val length = Catchup.lengthMs(item.ref.id, item.ref.directUrl.isNotBlank())
        ui = ui.copy(positionMs = baseMs, durationMs = length, buffering = true, error = null)
        pendingJob?.cancel()
        pendingJob = scope.launch { delay(wait); prepare(0L, null) }
    }

    // ---------- sound and subtitles ----------

    var languages: Languages? = null
    private var spokenFor = ""

    /** What was chosen before counts from the first moment: changed later, the film would have to be asked for once more. */
    private fun speak(p: ExoPlayer, item: PlayItem) {
        val wanted = languages?.subtitles(soundKey(item.ref, item.parentId))
        val b = p.trackSelectionParameters.buildUpon()
        if (spokenFor != item.ref.key) { spokenFor = item.ref.key; b.clearOverrides() }
        b.setPreferredAudioLanguage(languages?.sound?.ifBlank { null })
        // Subtitles stay off until someone turns them on.
        b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, wanted == null)
        b.setPreferredTextLanguage(wanted?.language?.ifBlank { null }).setSelectUndeterminedTextLanguage(wanted?.language == "")
        val to = b.build()
        if (to != p.trackSelectionParameters) p.trackSelectionParameters = to
    }

    private fun tracksOf(type: Int): List<TrackChoice> {
        val p = exo ?: return emptyList()
        val off = p.trackSelectionParameters.disabledTrackTypes.contains(type)
        return p.currentTracks.groups.filter { it.type == type && it.isSupported }.flatMap { g ->
            (0 until g.length).map { i ->
                val f = g.getTrackFormat(i)
                val lang = f.language?.takeIf { it.isNotBlank() && it != "und" }
                TrackChoice(listOfNotNull(lang?.let(::languageName), f.label).distinct().joinToString(" · "), lang.orEmpty(), f.label.orEmpty(), !off && g.isTrackSelected(i)) {
                    p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                        .setTrackTypeDisabled(type, false).setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, i)).build()
                }
            }
        }.mapIndexed { i, t -> if (t.label.isBlank()) t.copy(label = (if (type == C.TRACK_TYPE_TEXT) "Subtitles " else "Track ") + (i + 1)) else t }
    }

    val audioTracks: List<TrackChoice> get() = tracksOf(C.TRACK_TYPE_AUDIO)
    val subtitleTracks: List<TrackChoice> get() = tracksOf(C.TRACK_TYPE_TEXT)

    fun nextAudio() {
        val t = audioTracks
        if (t.size < 2) return
        val n = t[(t.indexOfFirst { it.selected } + 1).mod(t.size)]
        n.apply()
        if (n.language.isNotEmpty()) languages?.chooseSound(n.language)
        flash("Sound: ${n.label}")
    }

    /** Off, then each subtitle track in turn. */
    fun nextSubtitle() {
        val t = subtitleTracks
        val n = t.getOrNull(t.indexOfFirst { it.selected } + 1)
        if (n == null) exo?.let { p -> p.trackSelectionParameters = p.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build() }
        else n.apply()
        current?.let { languages?.chooseSubtitles(soundKey(it.ref, it.parentId), n?.let { s -> SubtitleChoice(s.language, s.name) }) }
        flash(if (n == null) "Subtitles off" else "Subtitles: ${n.label}")
    }

    /** When the picture turns itself off, for falling asleep in front of it ([SystemClock.elapsedRealtime]); 0 for never. */
    var sleepAt by mutableStateOf(0L)
        private set
    private var sleepWarned = 0L

    /** Half an hour, an hour, an hour and a half, two hours, and off again. */
    fun nextSleep() {
        val left = if (sleepAt == 0L) 0L else sleepAt - SystemClock.elapsedRealtime()
        // Within the first seconds of the last choice it's the next one that's wanted; later on the count starts over.
        val next = SLEEPS.firstOrNull { it > left + 20_000L } ?: 0L
        sleepIn(next)
        flash(if (next == 0L) "Sleep timer off" else "The picture turns itself off in ${next / 60_000} minutes")
    }

    fun sleepIn(ms: Long) { sleepAt = if (ms <= 0L) 0L else SystemClock.elapsedRealtime() + ms; sleepWarned = 0L }

    /** A minute before the end it says so, and any button keeps it on. */
    private fun watchSleep() {
        if (sleepAt == 0L) return
        val now = SystemClock.elapsedRealtime()
        if (now >= sleepAt) { sleepIn(0L); host.onSleep(); return }
        if (sleepWarned == 0L) { if (sleepAt - now < 60_000L) { sleepWarned = now; flash("Turning off in a minute. Press any button to keep watching.", 20_000L) } }
        else if (host.lastTouch() > sleepWarned) { sleepIn(0L); flash("Sleep timer off") }
    }

    fun say(text: String) = flash(text)

    private fun flash(text: String, forMs: Long = 2_500L) {
        ui = ui.copy(notice = text)
        scope.launch { delay(forMs); if (ui.notice == text) ui = ui.copy(notice = null) }
    }

    /** What people know a kind of picture or sound as, for saying that the TV can't do it. */
    private fun called(f: Format): String = when (f.sampleMimeType) {
        MimeTypes.VIDEO_H265 -> "HEVC"; MimeTypes.VIDEO_DOLBY_VISION -> "Dolby Vision"; MimeTypes.VIDEO_AV1 -> "AV1"; MimeTypes.VIDEO_VP9 -> "VP9"; MimeTypes.VIDEO_MPEG2 -> "MPEG-2"
        MimeTypes.VIDEO_H264 -> "H.264"; MimeTypes.AUDIO_AC4 -> "Dolby AC-4"; MimeTypes.AUDIO_AC3 -> "Dolby Digital"; MimeTypes.AUDIO_E_AC3, MimeTypes.AUDIO_E_AC3_JOC -> "Dolby Digital Plus"
        MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD, MimeTypes.AUDIO_DTS_X, MimeTypes.AUDIO_DTS_EXPRESS -> "DTS"; else -> null
    }?.let { " ($it)" }.orEmpty()

    private fun kind() = when (current?.ref?.kind) { ContentKind.LIVE -> "a channel"; ContentKind.CATCHUP -> "catch-up"; else -> "a film" }

    fun close() {
        Trouble.doing = "in the menus"
        sleepIn(0L)
        saveProgress(final = true)
        pendingJob?.cancel()
        tickJob?.cancel()
        cancelScrub()
        baseMs = 0L
        halt()
        exo?.clearMediaItems()
        queue = emptyList()
        index = 0
        stays = false; upNext = null
        speed = 1f
        ui = PlayerUi()
    }

    /** Another app is in front. The connection goes too: an account that allows one device would stay taken by this one. */
    fun onStop() {
        resumeOnStart = exo?.playWhenReady == true && isOpen
        exo?.pause()
        saveProgress(final = true)
        if (!isOpen) return
        pendingJob?.cancel()
        cancelScrub()
        halt()
    }

    fun onStart() {
        if (!isOpen || ui.error != null) return
        if (resumeOnStart) goOn()
        // A film that was held still shows its picture again.
        else if (current?.isLive != true && !isCatchup) exo?.prepare()
    }

    /** From where it was, after the connection was let go. A channel goes on with what's on now. */
    private fun goOn() {
        val p = exo ?: return
        ui = ui.copy(buffering = true)
        when {
            current?.isLive == true -> { halt(); prepare(0L, usingHls) }
            isCatchup -> openCatchup(ui.positionMs, 0L)
            p.mediaItemCount == 0 -> prepare(ui.positionMs, null)
            else -> { p.prepare(); p.play() }
        }
    }

    fun release() {
        tickJob?.cancel()
        pendingJob?.cancel()
        exo = null
        channelPlayer?.release(); channelPlayer = null
        filmPlayer?.release(); filmPlayer = null
        thread.quitSafely()
    }

    private fun startTicker() {
        tickJob?.cancel()
        tickJob = scope.launch {
            var ticks = 0
            while (isActive && isOpen) {
                watchSleep()
                exo?.let { p ->
                    unstick(p)
                    // Nothing shows how long a channel has been on, so nothing needs to be told.
                    if (current?.isLive == true) { thaw(p); watchStops(p); return@let }
                    val d = p.duration
                    val at = when {
                        scrubTo != null -> ui.positionMs
                        isCatchup -> if (p.playbackState == Player.STATE_IDLE) ui.positionMs else baseMs + p.currentPosition.coerceAtLeast(0L)
                        else -> p.currentPosition.coerceAtLeast(0L)
                    }
                    ui = ui.copy(positionMs = at, durationMs = if (isCatchup) ui.durationMs else if (d == C.TIME_UNSET || d < 0) 0L else d)
                    watchNext()
                }
                ticks++
                if (ticks % 30 == 0) saveProgress(final = false)
                delay(500)
            }
        }
    }

    private fun saveProgress(final: Boolean) {
        val item = current ?: return
        val p = exo ?: return
        if (item.isLive) return
        if (isCatchup) {
            if (ui.durationMs > 0) host.onProgress(item, ui.positionMs, ui.durationMs, final)
            return
        }
        val d = p.duration
        if (d == C.TIME_UNSET || d <= 0) return
        host.onProgress(item, p.currentPosition.coerceAtLeast(0L), d, final)
    }

    companion object {
        private const val MAX_RETRIES = 1
        /** So long before its end an episode says what comes next. */
        private const val NEXT_MS = 20_000L
        private val SPEEDS = listOf(1f, 1.25f, 1.5f, 2f, 0.75f)
        /** "1.25×" */
        fun times(speed: Float) = (if (speed % 1f == 0f) "${speed.toInt()}" else "$speed") + "×"
        private val SLEEPS = longArrayOf(30, 60, 90, 120).map { it * 60_000L }

        private val NETWORK_ERRORS = setOf(
            PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
            PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
            PlaybackException.ERROR_CODE_IO_UNSPECIFIED
        )
        private val FORMAT_ERRORS = setOf(
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED,
            PlaybackException.ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED,
            PlaybackException.ERROR_CODE_PARSING_MANIFEST_MALFORMED
        )
        private val DECODER_BUSY = setOf(
            PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
            PlaybackException.ERROR_CODE_DECODING_FAILED,
            PlaybackException.ERROR_CODE_DECODING_RESOURCES_RECLAIMED,
            PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED,
            PlaybackException.ERROR_CODE_AUDIO_TRACK_WRITE_FAILED,
            PlaybackException.ERROR_CODE_TIMEOUT,
            PlaybackException.ERROR_CODE_FAILED_RUNTIME_CHECK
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
