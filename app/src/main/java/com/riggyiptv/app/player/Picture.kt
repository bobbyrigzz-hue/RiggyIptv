package com.riggyiptv.app.player

import android.content.Context
import android.graphics.Color as Colour
import android.graphics.Typeface
import android.view.ViewGroup
import android.view.accessibility.CaptioningManager
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.PlayerView
import androidx.media3.ui.SubtitleView
import com.riggyiptv.app.core.PictureSize
import com.riggyiptv.app.core.WordSize

/**
 * Where the picture goes while it doesn't fill the screen. The page that has a place for it says where that is;
 * the picture itself is always the same one and only moves (see [Picture]).
 */
class PicturePlace {
    var area by mutableStateOf(IntRect.Zero); private set
    var round by mutableStateOf(0.dp); private set
    fun set(at: IntRect, round: Dp) { if (area != at) area = at; if (this.round != round) this.round = round }
}

/** This part of a page is where the small picture belongs. */
fun Modifier.pictureHere(place: PicturePlace, round: Dp = 0.dp): Modifier = onGloballyPositioned { c ->
    val p = c.positionInRoot()
    val x = Math.round(p.x)
    val y = Math.round(p.y)
    if (c.size.width > 0 && c.size.height > 0) place.set(IntRect(x, y, x + c.size.width, y + c.size.height), round)
}

/**
 * The picture, above the pages and under whatever the player shows. There is one for the whole app: going from the
 * small window to the full screen and back only moves it, and when nothing plays it waits in a corner, four dots
 * large. With one for every place the TV had to take its decoder off the screen and find it another each time,
 * which stopped everything for up to two seconds and could end the stream.
 */
@Composable
fun Picture(pb: Playback, place: PicturePlace, full: Boolean, size: PictureSize, words: WordSize, boxed: Boolean, onTap: () -> Unit) {
    val open = pb.isOpen
    val small = Modifier.layout { m, c ->
        val r = if (!open) IntRect(c.maxWidth - 4, c.maxHeight - 4, c.maxWidth, c.maxHeight)
        else if (full || place.area.isEmpty) IntRect(0, 0, c.maxWidth, c.maxHeight) else place.area
        val p = m.measure(Constraints.fixed(r.width, r.height))
        layout(c.maxWidth, c.maxHeight) { p.place(r.left, r.top) }
    }
    Box(Modifier.fillMaxSize()) {
        if (full) Box(Modifier.fillMaxSize().background(Color.Black))
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    useController = false
                    isFocusable = false
                    isFocusableInTouchMode = false
                    isClickable = false
                    descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
                    resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    setShowBuffering(PlayerView.SHOW_BUFFERING_NEVER)
                }
            },
            update = {
                it.player = pb.onScreen; it.keepScreenOn = open
                val fit = when (if (full) size else PictureSize.WHOLE) {
                    PictureSize.WHOLE -> AspectRatioFrameLayout.RESIZE_MODE_FIT
                    PictureSize.FILLED -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                    PictureSize.STRETCHED -> AspectRatioFrameLayout.RESIZE_MODE_FILL
                }
                if (it.resizeMode != fit) it.resizeMode = fit
                it.subtitleView?.let { v -> write(v, words, boxed) }
            },
            onRelease = { it.player = null },
            modifier = small.graphicsLayer { clip = open && !full && place.round > 0.dp; shape = RoundedCornerShape(place.round) }
        )
        // Full screen has its own signs (see PlayerScreen).
        if (open && !full) Box(small.pointerInput(Unit) { detectTapGestures { onTap() } }, contentAlignment = Alignment.Center) {
            val ui = pb.ui
            val error = ui.error
            if (error != null) Text(error, color = Color.White, fontSize = 14.sp, textAlign = TextAlign.Center, modifier = Modifier.background(Color(0xCC000000)).padding(14.dp))
            else if (ui.blind != null && !ui.buffering) Text(ui.blind, color = Color.White, fontSize = 14.sp, textAlign = TextAlign.Center, modifier = Modifier.padding(14.dp))
            else if (ui.buffering) CircularProgressIndicator(color = Color.White, strokeWidth = 2.5.dp, modifier = Modifier.size(34.dp))
        }
    }
}

/** Subtitles as they were chosen in Settings. Whoever has set them for the whole TV sees them that way, only larger or smaller. */
private fun write(v: SubtitleView, words: WordSize, boxed: Boolean) {
    val all = v.context.getSystemService(Context.CAPTIONING_SERVICE) as? CaptioningManager
    val own = all?.isEnabled == true
    v.setFractionalTextSize(SubtitleView.DEFAULT_TEXT_SIZE_FRACTION * words.times * (if (own) all!!.fontScale else 1f))
    v.setApplyEmbeddedFontSizes(words == WordSize.NORMAL)
    if (own) v.setUserDefaultStyle()
    else v.setStyle(CaptionStyleCompat(Colour.WHITE, if (boxed) 0xB8000000.toInt() else Colour.TRANSPARENT, Colour.TRANSPARENT, if (boxed) CaptionStyleCompat.EDGE_TYPE_NONE else CaptionStyleCompat.EDGE_TYPE_OUTLINE, Colour.BLACK, Typeface.create("sans-serif-medium", Typeface.NORMAL)))
}
