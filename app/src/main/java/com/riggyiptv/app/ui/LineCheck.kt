package com.riggyiptv.app.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Error
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.NetworkCheck
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material.icons.outlined.SettingsEthernet
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.SignalCellularAlt
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.outlined.Wifi
import androidx.compose.material.icons.outlined.WifiOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Checkup
import com.riggyiptv.app.core.Checkup.Mark
import com.riggyiptv.app.core.Checkup.Sign
import com.riggyiptv.app.core.Checkup.Trouble
import com.riggyiptv.app.core.HttpStatusException
import com.riggyiptv.app.core.JsonValue
import com.riggyiptv.app.core.PlaylistType
import com.riggyiptv.app.core.XtreamAccount
import com.riggyiptv.app.core.XtreamUrls
import com.riggyiptv.app.data.Http
import com.riggyiptv.app.data.LineOf
import com.riggyiptv.app.player.PlayItem
import com.riggyiptv.app.player.StreamHttp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.roundToInt
import kotlin.math.sin

// Why does it stop? Is it the Wi-Fi, the internet, the provider, or somebody else who's watching? This finds out, and says it in plain words.

class LineCheck(private val vm: AppViewModel, private val scope: CoroutineScope) {
    enum class Step { READY, LINE, PROVIDER, STREAM, DONE }
    var step by mutableStateOf(Step.READY); private set
    /** How fast it is at this moment, in bits a second. */
    var speed by mutableStateOf(0.0); private set
    /** What's known so far. */
    var found by mutableStateOf(Checkup()); private set
    private var job: Job? = null
    val runs: Boolean get() = step != Step.READY && step != Step.DONE

    fun start(context: android.content.Context) {
        job?.cancel()
        go(Step.LINE)
        job = scope.launch { run(context.applicationContext); step = Step.DONE }
    }
    fun stop() { job?.cancel(); job = null; if (runs) { step = Step.READY; speed = 0.0 } }
    private fun go(s: Step) { step = s; speed = 0.0 }
    /** For a picture of it. */
    fun pretend(c: Checkup, s: Step, bits: Double) { job?.cancel(); found = c; step = s; speed = bits }

    private suspend fun run(context: android.content.Context) {
        // Whoever has only one connection needs it for this. (The provider goes on counting ours for a little while.)
        val went = vm.playback.lately()
        val mine = vm.playback.isOpen || went.ago < 60
        if (vm.playback.isOpen) vm.closePlayer()
        var c = withContext(Dispatchers.Default) { LineOf.now(context) }.copy(stops = went.stops, minutes = went.minutes, now = System.currentTimeMillis())
        found = c
        if (c.line == Checkup.Line.NONE) return
        val most = if (c.line == Checkup.Line.MOBILE) 14_000_000L else 70_000_000L
        val hear: (Double) -> Unit = { v -> scope.launch { if (runs) speed = v } }

        c = c.copy(home = StreamHttp.probe(FILE, Http.USER_AGENT, 4.5, most, hear).bits)
        found = c

        go(Step.PROVIDER)
        c = asks(c, mine); found = c
        // Whoever is watching isn't to be disturbed.
        if (c.isShut || c.alone) return

        go(Step.STREAM)
        vm.ensureMovies()
        repeat(24) { if (vm.movies !is Load.Ready && vm.movies !is Load.Failed) delay(250) }
        // Some film or other. (If one isn't there any more it's another one.)
        val films = (vm.movies as? Load.Ready)?.data?.movies.orEmpty().take(400).shuffled().take(3)
        for (m in films) {
            val url = runCatching { vm.resolveUrls(PlayItem(m.ref, "", "", "")) }.getOrNull()?.firstOrNull { XtreamUrls.hasScheme(it) && ".m3u8" !in it } ?: continue
            val t = StreamHttp.probe(url, m.ref.userAgent.ifBlank { Http.USER_AGENT }, 6.5, most, hear)
            if (t.bits != null) { c = c.copy(provider = t.bits); break }
            if (t.code in StreamHttp.BUSY) {
                // It lets nobody in at the moment: ours from before may still count, or somebody has just begun.
                delay(4_000)
                c = asks(c, false)
                if (c.isShut) break
            }
        }
        found = c
    }

    /** Whether the provider's server is there, and what it says about the subscription. */
    private suspend fun asks(c: Checkup, mine: Boolean): Checkup {
        val p = vm.activePlaylist ?: return c.copy(alone = true)
        if (p.type != PlaylistType.XTREAM) {
            // A list from an address: whether that answers. One from a file: whether its first channel's server does.
            val url = if (p.type == PlaylistType.M3U_URL) p.source else vm.wholeLive?.channels?.firstOrNull()?.ref?.directUrl.orEmpty()
            if (!XtreamUrls.hasScheme(url)) return c.copy(alone = true)
            val t = StreamHttp.probe(url, Http.USER_AGENT, 0.5, 200_000)
            return c.copy(answer = t.first, trouble = if (t.first == null) Trouble.Silent else if (t.code == 401 || t.code == 403) Trouble.Login else if (t.code >= 400) Trouble.Answered(t.code) else null)
        }
        val began = System.nanoTime()
        val said = withContext(Dispatchers.IO) { runCatching { JsonValue.parse(Http.text(XtreamAccount(p.source, p.username, p.password).apiUrl(), most = 200_000)) } }
        currentScope()
        val took = (System.nanoTime() - began) / 1e9
        val info = said.getOrElse { e -> return c.copy(answer = null, trouble = if (e is HttpStatusException) (if (e.code == 401 || e.code == 403) Trouble.Login else Trouble.Answered(e.code)) else if (took < 0.02 || e is java.io.IOException) Trouble.Silent else Trouble.Answered(200)) }["user_info"]
        if (info !is JsonValue.Obj) return c.copy(answer = took, trouble = Trouble.Answered(200))
        if (info["auth"].int(0) != 1) return c.copy(answer = took, trouble = Trouble.Login)
        if (info["status"].str().lowercase() in setOf("banned", "disabled")) return c.copy(answer = took, trouble = Trouble.Off)
        return c.copy(answer = took, trouble = null, ends = info["exp_date"].long(0) * 1000, allowed = info["max_connections"].int(0), others = (info["active_cons"].int(0) - if (mine) 1 else 0).coerceAtLeast(0))
    }
    private suspend fun currentScope() = kotlinx.coroutines.currentCoroutineContext().ensureActive()

    private companion object { const val FILE = "https://speed.cloudflare.com/__down?bytes=80000000" }
}

/** The part of Settings with the check. */
@Composable
fun LineCheckPart(vm: AppViewModel) {
    val check = vm.lineCheck
    val context = androidx.compose.ui.platform.LocalContext.current
    DisposableEffect(Unit) { onDispose { check.stop() } }
    val c = check.found; val step = check.step; val done = step == LineCheck.Step.DONE
    val bits = if (done) c.provider ?: c.home ?: 0.0 else check.speed
    val empty = step == LineCheck.Step.READY || step == LineCheck.Step.PROVIDER || done && c.provider == null && c.home == null
    Block {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Dial(bits, empty, check.runs, if (step == LineCheck.Step.LINE || done && c.provider == null && c.home != null) "Your internet" else "Your provider", 196.dp)
            Spacer(Modifier.width(22.dp))
            Column(Modifier.weight(1f).heightIn(min = 196.dp), verticalArrangement = Arrangement.Center) {
                when (step) {
                    LineCheck.Step.READY -> {
                        Text("Does something stop, or not start?", color = Color.White, fontSize = 17.sp, lineHeight = 22.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold)
                        Spacer(Modifier.height(7.dp))
                        Text("This finds out in about 15 seconds whether it's your Wi-Fi, your internet, your provider or your subscription." + if (vm.playback.isOpen) " What's playing is stopped for it." else "", color = Riggy.Muted, fontSize = 14.5.sp, lineHeight = 20.sp)
                    }
                    LineCheck.Step.DONE -> {
                        val v = c.verdict
                        Row(verticalAlignment = Alignment.CenterVertically) { MarkSign(v.mark, 24.dp); Spacer(Modifier.width(10.dp)); Text(v.title, color = Color.White, fontSize = 17.sp, lineHeight = 22.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold) }
                        Spacer(Modifier.height(7.dp))
                        Text(v.text, color = Riggy.Muted, fontSize = 14.5.sp, lineHeight = 20.sp)
                    }
                    else -> Text(if (step == LineCheck.Step.LINE) "How fast your internet is…" else if (step == LineCheck.Step.PROVIDER) "Whether your provider answers…" else "How fast your provider sends…", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                }
                Spacer(Modifier.height(14.dp))
                TvButton(
                    if (check.runs) "Stop" else if (done) "Check again" else "Start", { if (check.runs) check.stop() else check.start(context) },
                    icon = if (done) Icons.Filled.Refresh else if (check.runs) null else Icons.Outlined.NetworkCheck, focusKey = "settings:line", style = if (check.runs) ButtonStyle.Secondary else ButtonStyle.Primary
                )
            }
        }
    }
    if (step != LineCheck.Step.READY) Block(readable = true) {
        for ((i, r) in c.rows.withIndex()) {
            if (i > 0) Box(Modifier.fillMaxWidth().padding(start = 46.dp).height(1.dp).background(Color(0x12FFFFFF)))
            Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(33.dp).background(Color(0xFF1F191A), RoundedCornerShape(10.dp)).border(1.dp, Riggy.Metal, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) { Icon(icon(r.sign), null, tint = Riggy.Muted, modifier = Modifier.size(18.dp)) }
                Spacer(Modifier.width(13.dp))
                Column(Modifier.weight(1f)) {
                    Text(r.title, color = Color.White, fontSize = 14.5.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold)
                    Text(r.detail, color = Riggy.Muted, fontSize = 13.5.sp, lineHeight = 18.sp)
                }
                r.mark?.let { Spacer(Modifier.width(10.dp)); MarkSign(it, 18.dp) }
            }
        }
    }
    Text("Your internet's speed is measured with a test file from Cloudflare, and your provider's with the beginning of a film.", color = Riggy.Dim, fontSize = 12.5.sp, lineHeight = 17.sp, modifier = Modifier.padding(horizontal = 4.dp))
}

private fun icon(s: Sign): ImageVector = when (s) {
    Sign.WIFI -> Icons.Outlined.Wifi; Sign.CABLE -> Icons.Outlined.SettingsEthernet; Sign.MOBILE -> Icons.Outlined.SignalCellularAlt; Sign.OFF -> Icons.Outlined.WifiOff
    Sign.VPN -> Icons.Outlined.Shield; Sign.SERVER -> Icons.Outlined.Dns; Sign.PERSON -> Icons.Outlined.AccountCircle; Sign.SPEED -> Icons.Outlined.Speed; Sign.PLAYED -> Icons.Outlined.PlayCircle
}

@Composable
private fun MarkSign(m: Mark, size: Dp) = Icon(
    if (m == Mark.GOOD) Icons.Filled.CheckCircle else if (m == Mark.FAIR) Icons.Filled.RemoveCircle else Icons.Filled.Error, if (m == Mark.GOOD) "Good" else if (m == Mark.FAIR) "Fair" else "Bad",
    tint = if (m == Mark.GOOD) Color(0xFFF3ECE6) else if (m == Mark.FAIR) Riggy.Amber else Riggy.AccentBright, modifier = Modifier.size(size)
)

/** A gauge of black metal: red light runs along it as far as it's fast. */
@Composable
private fun Dial(bits: Double, empty: Boolean, runs: Boolean, label: String, size: Dp) {
    // Small speeds matter more than large ones: SD, HD and 4K are well apart, and 200 Mbit/s is the end of it.
    fun place(b: Double) = (log10(1 + b / 1e6) / log10(201.0)).coerceIn(0.0, 1.0).toFloat()
    val at by animateFloatAsState(if (empty) 0f else place(bits), tween(if (runs) 260 else 600), label = "dial")
    val measurer = rememberTextMeasurer()
    val marks = remember(measurer) {
        // (The third is by how many degrees a word is moved, so that two of them have room between them.)
        listOf(Triple("SD", Checkup.SD, 0), Triple("HD", Checkup.HD, -6), Triple("Full HD", Checkup.FULL_HD, 2), Triple("4K", Checkup.FOUR_K, 0)).map { (t, need, nudge) ->
            Triple(measurer.measure(t, TextStyle(fontFamily = Faces.Text, fontSize = 9.5.sp, fontWeight = FontWeight.Bold)), -225.0 + 270.0 * place(need) + nudge, need)
        }
    }
    Box(Modifier.size(size).clearAndSetSemantics { }, contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(size)) {
            val w = this.size.width; val r = w / 2
            drawCircle(Brush.radialGradient(listOf(Color(0xFF1B1516), Color(0xFF0A0708)), Offset(r, w * 0.36f), w * 0.6f))
            drawCircle(Brush.sweepGradient(listOf(Color(0xFF5C5654), Color(0xFF1E1A1A), Color(0xFF8A8380), Color(0xFF1A1616), Color(0xFF4B4543), Color(0xFF1E1A1A), Color(0xFF5C5654))), r - w * 0.011f, style = Stroke(w * 0.022f))
            for (i in 0..40) {
                val f = i / 40f; val on = !empty && f <= at; val big = i % 10 == 0
                rotate(-135f + 270f * f) { drawLine(if (on) Color(0xFFFF8A84) else Color.White.copy(alpha = if (big) 0.42f else 0.16f), Offset(r, r - w * 0.392f), Offset(r, r - w * (if (big) 0.358f else 0.37f)), (if (big) 1.8f else 1.1f).dp.toPx(), StrokeCap.Round) }
            }
            val thick = w * 0.052f; val inset = w * 0.066f
            arc(Color(0x14FFFFFF), 1f, thick, inset)
            if (at > 0.003f) {
                // The glow first, wide and faint, then the light itself.
                arc(Color(0x30FF4350), at, thick * 2.1f, inset); arc(Color(0x3DFF4350), at, thick * 1.5f, inset)
                rotate(135f) {
                    drawArc(Brush.sweepGradient(0f to Color(0xFF7A0F1F), 0.25f to Color(0xFFD3142D), 0.55f to Color(0xFFFF5A60), 0.75f to Color(0xFFFFC2B8), 0.76f to Color(0xFF7A0F1F), 1f to Color(0xFF7A0F1F)), 0f, 270f * at, false, Offset(inset, inset), Size(w - inset * 2, w - inset * 2), style = Stroke(thick, cap = StrokeCap.Round))
                }
            }
            for ((t, degrees, need) in marks) {
                val a = Math.toRadians(degrees)
                drawText(t, if (!empty && bits >= need) Color.White else Riggy.Dim, Offset(r + (cos(a) * w * 0.285).toFloat() - t.size.width / 2, r + (sin(a) * w * 0.285).toFloat() - t.size.height / 2))
            }
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(top = 6.dp)) {
            val shown = if (empty) "–" else if (bits < 9.95e6) String.format(java.util.Locale.ENGLISH, "%.1f", bits / 1e6) else "${(bits / 1e6).roundToInt()}"
            Text(shown, fontSize = 34.sp, lineHeight = 38.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, style = TextStyle(brush = Riggy.MetalText))
            Text("Mbit/s", color = Riggy.Dim, fontSize = 12.sp, lineHeight = 15.sp)
        }
        Text(label, color = Riggy.Muted, fontSize = 12.sp, fontWeight = FontWeight.Medium, modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 15.dp))
    }
}

private fun DrawScope.arc(colour: Color, part: Float, thick: Float, inset: Float) =
    drawArc(colour, 135f, 270f * part, false, Offset(inset, inset), Size(size.width - inset * 2, size.height - inset * 2), style = Stroke(thick, cap = StrokeCap.Round))
