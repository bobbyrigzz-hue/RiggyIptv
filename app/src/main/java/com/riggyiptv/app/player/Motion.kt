package com.riggyiptv.app.player

import android.app.Activity
import android.os.Build
import android.view.Display
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.platform.LocalContext
import com.riggyiptv.app.core.Pace
import com.riggyiptv.app.core.TvMode
import kotlinx.coroutines.delay

/** How many pictures a second the TV shows, and what else it could. */
object TvPace {
    /** What this app asked for; 0 is what the TV has by itself. */
    private var asked = 0

    @Suppress("DEPRECATION")
    private fun display(a: Activity): Display? = if (Build.VERSION.SDK_INT >= 30) a.display else a.windowManager.defaultDisplay
    private fun of(m: Display.Mode) = TvMode(m.modeId, m.physicalWidth, m.physicalHeight, m.refreshRate)

    fun now(a: Activity): TvMode? = runCatching { display(a)?.mode?.let(::of) }.getOrNull()
    fun all(a: Activity): List<TvMode> = runCatching { display(a)?.supportedModes?.map(::of) }.getOrNull().orEmpty()

    /** The screen goes black for a moment while a TV changes over. False when there's nothing to change. */
    fun ask(a: Activity, id: Int): Boolean {
        if (asked == id) return false
        asked = id
        return runCatching { a.window.attributes = a.window.attributes.apply { preferredDisplayModeId = id } }.isSuccess
    }
}

/**
 * With the setting on, the TV changes to the speed of what's playing once that fills the screen, so that every picture
 * is on it for equally long. It then stays like that for the pages and for the next channels, most of which have the
 * same one, because each change takes the picture away for a second. Only a speed that's too slow for the pages is left
 * together with the film.
 */
@Composable
fun MatchedMotion(pb: Playback, on: Boolean, full: Boolean) {
    val activity = LocalContext.current as? Activity ?: return
    LaunchedEffect(on) { pb.measures = on; if (!on) TvPace.ask(activity, 0) }
    if (!on) return
    val fps = pb.pace
    LaunchedEffect(full, fps) {
        val now = TvPace.now(activity) ?: return@LaunchedEffect
        if (full) Pace.choose(fps, now, TvPace.all(activity))?.let { if (TvPace.ask(activity, it.id)) pb.tvChanges() }
        else if (Pace.isSlow(now.hz)) { delay(300); TvPace.ask(activity, 0) }
    }
}
