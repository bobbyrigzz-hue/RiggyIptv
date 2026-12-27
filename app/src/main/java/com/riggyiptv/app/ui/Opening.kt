package com.riggyiptv.app.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.Names
import java.text.NumberFormat
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * The opening: a metal iris that opens as the playlist loads, the same as on the iPhone. This part decides
 * how far it has got. The number is the real progress of the lists; the picture only follows it.
 */
class Opening(val kind: Kind, private val vm: AppViewModel) {
    enum class Kind {
        /** No playlist yet: a short opening with just the name. */
        INTRO,
        /** Everything was saved last time, so it only takes a moment. */
        QUICK,
        FULL
    }
    data class Part(val name: String, val total: Int? = null, val shown: Int = 0, val since: Float = 0f, val suffix: String = "")

    var percent by mutableStateOf(0); private set
    var message by mutableStateOf(if (kind == Kind.QUICK) "Opening your playlist" else "Connecting to your provider"); private set
    /** The guide is never waited for in the quick one. */
    var parts by mutableStateOf(listOf(Part("Channels"), Part("Films"), Part("Series"), Part("TV guide")).let { if (kind == Kind.QUICK) it.dropLast(1) else it }); private set
    var canLeave by mutableStateOf(false); private set
    var isLeaving by mutableStateOf(false); private set
    /** The middle of the flight: nothing of the app can be seen through it, so it isn't drawn, and a weak stick
     *  has all its strength for the opening. By then the app's pictures have been drawn once and are ready. */
    var isAlone by mutableStateOf(false); private set
    /** Goes up with every picture, so only the drawing is repeated and not the layout. */
    var tick by mutableLongStateOf(0L); private set

    private var progress = 0f
    /** 0 while loading, then up to 1.4 as the camera flies in and the app appears. */
    private var leaving = 0f
    private var stage = 0
    private var clock = 0f
    private var stageSince = 0f
    private var hurry = false
    /** Animations are off in the device's settings, or the playlist couldn't be loaded: just fade. */
    private var calm = hold == null && Settings.Global.getFloat(vm.getApplication<android.app.Application>().contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    private var heldSince = 0L

    /** Which rendered picture to show: 0 to 120 while loading, 120 to 146 after. */
    val frame: Float get() = if (calm && !failed) 120f else progress * 120 + min(1f, leaving) * if (calm) 0f else 26f
    val zoom: Float get() = if (calm) 1f else 1 + 1.9f * smooth(0.25f, 1f, leaving).pow(2)
    val textOpacity: Float get() = 1 - smooth(0.05f, 0.4f, leaving)
    val red: Float get() = if (calm) 0f else smooth(0.62f, 0.97f, leaving)
    /** A hair under solid from the start of leaving, so the app behind is drawn (and its pictures fetched)
     *  while "Ready" stands still, and not in the middle of the flight. */
    val opacity: Float get() = if (calm) 1 - smooth(0f, 0.4f, leaving) else min(if (leaving > 0) 0.996f else 1f, 1 - smooth(FADES, 1.4f, leaving))
    val glow: Float get() = 0.05f + 0.16f * progress
    private var failed = false

    /** Stops waiting; anything unfinished carries on loading behind the app. */
    fun leaveNow() { hurry = true }

    /** Moves on by [seconds]. Called for every frame of the screen. */
    fun step(seconds: Float) {
        val dt = min(seconds, 0.05f)
        clock += dt
        tick++
        if (BuildConfig.DEBUG && holding()) return
        if (vm.playback.isOpen) { vm.opening = null; return }
        if (leaving > 0) {
            countUp()
            leaving += dt / if (kind == Kind.FULL) 1.35f else 1f
            val alone = !calm && leaving > 0.14f && leaving < FADES
            if (alone != isAlone) isAlone = alone
            if (leaving >= if (calm) 0.4f else 1.4f) vm.opening = null
            return
        }
        val target = if (kind == Kind.INTRO) 1f else goal()
        // The home page explains what went wrong and offers to try again.
        if (vm.live is Load.Failed && kind != Kind.INTRO) { failed = true; calm = true; leave(); return }
        val top = if (kind == Kind.FULL) 0.42f else 1.15f          // of the whole ring, per second
        if (hurry) progress = min(1f, progress + dt * 1.6f)
        else if (target > progress) progress = min(target, progress + top * dt * min(1f, (target - progress) / 0.05f + 0.12f))
        if (kind != Kind.INTRO) describe()
        countUp()
        val p = min(100, floor(progress * 100).toInt())
        if (p != percent) percent = p
        if (!canLeave && kind != Kind.INTRO && clock > 7) canLeave = true
        if (progress >= 0.9999f) {
            percent = 100
            if (kind != Kind.INTRO) message = "Ready"
            leave()
        }
    }

    private fun leave() {
        for (i in parts.indices) if (parts[i].total != null && parts[i].since == 0f) change(i) { it.copy(since = clock) }
        leaving = 0.0001f; isLeaving = true
    }

    /**
     * How far the loading has really got. Inside a list there's no telling how much is left, so the ring
     * slows down towards the list's end and only passes it when the list has arrived.
     */
    private fun goal(): Float {
        while (stage < 4) {
            val done = when (stage) {
                0 -> (vm.live as? Load.Ready)?.let { l -> if (parts[0].total == null) settle(0, l.data.channels.count { !Names.isHeading(it.name) }); true } ?: false
                1 -> {
                    if (vm.movies is Load.Idle) vm.ensureMovies()
                    when (val m = vm.movies) { is Load.Ready -> { settle(1, m.data.movies.size); true }; is Load.Failed -> true; else -> false }
                }
                2 -> {
                    if (vm.series is Load.Idle) vm.ensureSeries()
                    when (val m = vm.series) { is Load.Ready -> { settle(2, m.data.series.size); true }; is Load.Failed -> true; else -> false }
                }
                else -> when (val e = vm.epg) {
                    is Load.Ready -> {
                        val last = e.data.programmes.values.maxOfOrNull { it.lastOrNull()?.stop ?: 0L } ?: 0L
                        val days = ((last - System.currentTimeMillis() + 12 * 3600_000L) / (24 * 3600_000L)).toInt()
                        if (days > 0 && parts.size > 3) settle(3, days, if (days == 1) " day" else " days")
                        true
                    }
                    is Load.Failed -> true
                    // The guide can be very large. It carries on loading behind the app.
                    else -> kind == Kind.QUICK || clock - stageSince > 6
                }
            }
            if (!done) break
            stage++
            stageSince = clock
        }
        if (stage >= 4) return 1f
        val from = if (stage == 0) 0f else ENDS[stage - 1]
        return from + (ENDS[stage] - from) * 0.85f * (1 - exp(-(clock - stageSince) / 3.5f))
    }

    private fun change(i: Int, f: (Part) -> Part) { parts = parts.toMutableList().also { it[i] = f(it[i]) } }

    /** The words and counts keep step with the ring, even when a list arrives sooner than the ring can turn. */
    private fun describe() {
        val band = ENDS.indexOfFirst { progress < it }.let { if (it < 0) 3 else it }
        val s = if (kind == Kind.FULL && progress < 0.03f) "Connecting to your provider" else when (band) {
            0 -> "Loading your channels"
            1 -> "Loading your films"
            2 -> "Loading your series"
            else -> if (kind == Kind.QUICK) "Almost ready" else "Getting the TV guide"
        }
        if (message != s) message = s
        for (i in parts.indices) if (parts[i].total != null && parts[i].since == 0f && progress >= (if (i == 0) 0.05f else ENDS[i - 1])) change(i) { it.copy(since = clock) }
    }

    private fun settle(i: Int, n: Int, suffix: String = "") {
        if (i in parts.indices && parts[i].total == null) change(i) { it.copy(total = n, suffix = suffix) }
    }

    private fun countUp() {
        for (i in parts.indices) {
            val p = parts[i]
            val t = p.total ?: continue
            if (p.since <= 0 || p.shown >= t) continue
            val n = max(1, (t * smooth(-0.6f, 0.8f, clock - p.since)).roundToInt())
            if (n != p.shown) change(i) { it.copy(shown = n) }
        }
    }

    /** For pictures: stops at a given point (0 to 1 while loading, 1 to 2.4 while leaving). */
    private fun holding(): Boolean {
        val h = hold?.takeIf { kind != Kind.INTRO } ?: return false
        if (progress + leaving < h) return false
        if (kind != Kind.INTRO) describe()
        countUp()
        val now = SystemClock.elapsedRealtime()
        if (heldSince == 0L) heldSince = now
        if (heldSince > 0 && now - heldSince > 2_500) { heldSince = -1; Log.i("RiggyDemo", "ready opening $percent") }
        return true
    }

    companion object {
        private val ENDS = floatArrayOf(0.40f, 0.72f, 0.92f, 1f)
        /** From here on the app comes through. */
        private const val FADES = 0.68f
        /** Debug builds only (see DemoMode). */
        var hold: Float? = null

        fun smooth(a: Float, b: Float, x: Float): Float {
            val t = ((x - a) / (b - a)).coerceIn(0f, 1f)
            return t * t * (3 - 2 * t)
        }
    }
}

/**
 * Reads the rendered pictures ahead of time on its own thread. A slow TV stick that can't read all of them
 * in time gets every second or third, evenly, rather than falling behind.
 */
private class IrisPictures(private val context: Context) {
    private class Slot { var bitmap: Bitmap? = null; var image: ImageBitmap? = null; @Volatile var index = -1; @Volatile var drawnAt = 0L }
    private val slots = Array(7) { Slot() }
    @Volatile private var at = 0f
    @Volatile private var speed = 0f       // pictures per second
    @Volatile private var closed = false
    private var lastAt = 0f
    private var lastTime = 0L

    private val thread = Thread({
        android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_DISPLAY)
        var cost = 0.012f
        while (!closed) {
            val i = floor(at).toInt()
            val stride = ceil(speed * cost * 1.15f).toInt().coerceIn(1, 8)
            var next = -1
            for (k in 0 until 4) {
                val n = min(LAST, if (stride == 1) i + k else i + stride * (k + 1))
                if (slots.none { it.index == n }) { next = n; break }
            }
            val now = SystemClock.elapsedRealtime()
            // Never the picture on the screen, or one that may still be on its way there.
            val shown = slots.filter { it.index in 0..i }.maxByOrNull { it.index }
            val slot = if (next < 0) null else slots.filter { it !== shown && now - it.drawnAt > 120 && (it.index < i || it.index > i + stride * 5) }.minByOrNull { it.index }
            if (slot == null) { try { Thread.sleep(4) } catch (_: InterruptedException) { }; continue }
            slot.index = -1
            val b = read(next, slot.bitmap)
            if (b != null) {
                if (b !== slot.bitmap) { slot.bitmap = b; slot.image = b.asImageBitmap() }
                slot.index = next
            } else try { Thread.sleep(30) } catch (_: InterruptedException) { }
            cost = cost * 0.8f + (SystemClock.elapsedRealtime() - now) / 1000f * 0.2f
        }
        slots.forEach { it.index = -1; it.image = null; it.bitmap = null }
    }, "riggy-iris").apply { start() }

    fun close() { closed = true; thread.interrupt() }

    private fun read(n: Int, into: Bitmap?): Bitmap? = try {
        val o = BitmapFactory.Options().apply { inMutable = true; inBitmap = into; inScaled = false }
        context.assets.open("opening/iris-%03d.jpg".format(java.util.Locale.US, n)).use { BitmapFactory.decodeStream(it, null, o) }
    } catch (_: Exception) { null } catch (_: OutOfMemoryError) { null }

    /** Calls [draw] with the picture for [frame], and with the next one on top so it moves smoothly. */
    fun show(frame: Float, draw: (ImageBitmap, Float) -> Unit) {
        val now = SystemClock.elapsedRealtime()
        if (lastTime > 0 && now > lastTime) speed = speed * 0.8f + (frame - lastAt).coerceAtLeast(0f) / ((now - lastTime) / 1000f) * 0.2f
        lastTime = now; lastAt = frame; at = frame.coerceIn(0f, LAST.toFloat())
        val a = slots.filter { it.index in 0..floor(at).toInt() }.maxByOrNull { it.index } ?: slots.filter { it.index >= 0 }.minByOrNull { it.index } ?: return
        val ai = a.index
        val b = slots.filter { it.index in (ai + 1)..(ai + 8) }.minByOrNull { it.index }
        a.drawnAt = now
        a.image?.let { draw(it, 1f) }
        if (b != null) {
            val mix = ((at - ai) / max(1, b.index - ai)).coerceIn(0f, 1f)
            if (mix > 0.02f) { b.drawnAt = now; b.image?.let { draw(it, mix) } }
        }
    }

    private companion object { const val LAST = 146 }
}

@Composable
fun OpeningView(o: Opening) {
    val context = LocalContext.current
    val pictures = remember { IrisPictures(context.applicationContext) }
    DisposableEffect(Unit) { onDispose { pictures.close() } }
    LaunchedEffect(o) {
        var last = 0L
        while (true) withFrameNanos { t -> o.step(if (last == 0L) 0.016f else (t - last) / 1e9f); last = t }
    }
    BoxWithConstraints(
        Modifier.fillMaxSize()
            .graphicsLayer { o.tick; alpha = o.opacity }
            .background(Color.Black)
            .pointerInput(o) { detectTapGestures { if (o.canLeave) o.leaveNow() } }
    ) {
        val w = maxWidth
        val h = maxHeight
        val wide = w > h
        val iris = if (wide) minOf(h * 1.154f, w * 0.56f) else minOf(w * 1.28f, h * 0.62f)
        val k = if (wide) min(1.7f, min(w / 844.dp, h / 390.dp)) else min(1.6f, min(w / 390.dp, h / 844.dp))
        Canvas(Modifier.fillMaxSize()) {
            o.tick
            val mid = if (wide) Offset(size.width * 0.264f, size.height / 2) else Offset(size.width / 2, size.height * 0.308f)
            val side = iris.toPx() * o.zoom
            val at = IntOffset((mid.x - side / 2).roundToInt(), (mid.y - side / 2).roundToInt())
            pictures.show(o.frame) { image, alpha -> drawImage(image, dstOffset = at, dstSize = IntSize(side.roundToInt(), side.roundToInt()), alpha = alpha) }
            drawRect(Brush.radialGradient(listOf(Color(0xFFFF1A29).copy(alpha = o.glow), Color.Transparent), mid, iris.toPx() * 1.05f), blendMode = BlendMode.Screen)
            if (o.red > 0) drawRect(Color(0xFF800C16), alpha = o.red)
        }
        if (wide) {
            Box(Modifier.offset(x = w * 0.566f).width(w * 0.37f).fillMaxSize().graphicsLayer { o.tick; alpha = o.textOpacity }, contentAlignment = Alignment.CenterStart) { OpeningDetails(o, k, true) }
        } else {
            Box(Modifier.offset(y = h * 0.60f).fillMaxWidth().height(h * 0.38f).padding(horizontal = 24.dp).graphicsLayer { o.tick; alpha = o.textOpacity }, contentAlignment = Alignment.Center) { OpeningDetails(o, k, false) }
        }
    }
}

@Composable
private fun OpeningDetails(o: Opening, k: Float, left: Boolean) {
    if (o.kind == Opening.Kind.INTRO) { Wordmark((40 * k).sp); return }
    Column(horizontalAlignment = if (left) Alignment.Start else Alignment.CenterHorizontally) {
        Row(verticalAlignment = Alignment.Bottom) {
            val metal = TextStyle(brush = Riggy.MetalText)
            Text("${o.percent}", style = metal, fontSize = (104 * k).sp, lineHeight = (112 * k).sp, fontWeight = FontWeight.Thin, maxLines = 1, softWrap = false, modifier = Modifier.alignByBaseline())
            Spacer(Modifier.width((6 * k).dp))
            Text("%", style = metal, fontSize = (40 * k).sp, fontWeight = FontWeight.Light, modifier = Modifier.alignByBaseline())
        }
        Text(o.message, color = Color.White, fontSize = (18 * k).sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height((24 * k).dp))
        val rows = if (left) o.parts.chunked(2) else listOf(o.parts)
        Column(verticalArrangement = Arrangement.spacedBy((14 * k).dp)) {
            for (row in rows) Row(Modifier.fillMaxWidth()) {
                for (p in row) {
                    val here = p.total != null && p.since > 0
                    Column(Modifier.weight(1f).graphicsLayer { alpha = if (here) 1f else 0.5f }) {
                        Text(p.name, color = Riggy.Muted, fontSize = (13 * k).sp, maxLines = 1)
                        Text(if (here) NumberFormat.getIntegerInstance().format(p.shown) + p.suffix else "–", color = Color.White, fontSize = (19 * k).sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    }
                }
                repeat((if (left) 2 else row.size) - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        Spacer(Modifier.height((16 * k).dp))
        // Always takes its space, so nothing moves when it appears.
        Text(
            "Press OK to carry on while it loads", color = Riggy.Muted, fontSize = (13 * k).sp, textAlign = TextAlign.Start, maxLines = 1,
            modifier = Modifier.graphicsLayer { alpha = if (o.canLeave && !o.isLeaving) 1f else 0f }
        )
    }
}
