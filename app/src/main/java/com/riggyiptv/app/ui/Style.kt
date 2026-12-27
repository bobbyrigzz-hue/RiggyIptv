package com.riggyiptv.app.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.riggyiptv.app.R
import com.riggyiptv.app.core.Names
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/** The app's lettering: Archivo, and its wide cut for headings and big numbers. */
object Faces {
    val Text = FontFamily(
        Font(R.font.archivo_regular, FontWeight.Normal), Font(R.font.archivo_medium, FontWeight.Medium),
        Font(R.font.archivo_semibold, FontWeight.SemiBold), Font(R.font.archivo_bold, FontWeight.Bold)
    )
    val Wide = FontFamily(Font(R.font.archivo_wide, FontWeight.SemiBold), Font(R.font.archivo_wide_bold, FontWeight.Bold))
    /** Only the letters of the app's name. */
    val Mark = FontFamily(Font(R.font.archivo_mark, FontWeight.Black))
}

/** Red lacquer with a line of light along its top: whatever is chosen. */
fun Modifier.lacquer(shape: Shape): Modifier = this.background(Riggy.Lacquer, shape).border(1.dp, LacquerEdge, shape)
private val LacquerEdge = Brush.verticalGradient(0f to Color(0x73FFFFFF), 0.12f to Color(0x24FFFFFF), 1f to Color(0x0FFFFFFF))

/**
 * The home's pictures, read in the background and then kept. They are asked for while the opening plays,
 * so they are there when it ends.
 */
object Pictures {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    // Not Compose state: a page being composed can't be written to from another thread until it's done.
    private val kept = HashMap<Int, MutableStateFlow<ImageBitmap?>>()

    fun get(context: Context, id: Int): StateFlow<ImageBitmap?> = kept.getOrPut(id) {
        val slot = MutableStateFlow<ImageBitmap?>(null)
        val res = context.applicationContext.resources
        scope.launch {
            try {
                val b: Bitmap? = BitmapFactory.decodeResource(res, id, BitmapFactory.Options().apply { inScaled = false })
                b?.prepareToDraw()
                slot.value = b?.asImageBitmap()
            } catch (_: OutOfMemoryError) {
                // The page works without its picture.
            }
        }
        slot
    }
}

@Composable
fun picture(id: Int): ImageBitmap? {
    val context = LocalContext.current
    return remember(id) { Pictures.get(context, id) }.collectAsState().value
}

// ---------- flags ----------

/** Round flags on one sheet, twelve across, in the order of [Names.countries]. */
object Flags {
    const val CELL = 64
    private const val ACROSS = 12
    fun cell(iso: String): IntOffset? {
        val i = Names.countries.binarySearch(iso)
        return if (i < 0) null else IntOffset(i % ACROSS * CELL, i / ACROSS * CELL)
    }
}

fun DrawScope.flag(sheet: ImageBitmap, cell: IntOffset, at: Offset, side: Float, alpha: Float = 1f) {
    // The flags have a little air around them on the sheet.
    val s = side * 64f / 60f
    drawImage(
        sheet, srcOffset = cell, srcSize = IntSize(Flags.CELL, Flags.CELL),
        dstOffset = IntOffset((at.x - (s - side) / 2).roundToInt(), (at.y - (s - side) / 2).roundToInt()), dstSize = IntSize(s.roundToInt(), s.roundToInt()), alpha = alpha
    )
}

/** A country's flag; a globe for a region ("LATAM"), and dots for categories that say no country. */
@Composable
fun PlacePin(place: String, size: Dp, modifier: Modifier = Modifier) {
    val cell = remember(place) { Names.flag(place)?.let { Flags.cell(it) } }
    if (cell != null) {
        val sheet = picture(R.drawable.flags)
        Canvas(modifier.size(size)) { if (sheet != null) flag(sheet, cell, Offset.Zero, this.size.width) }
    } else Box(modifier.size(size).background(Color(0xFF2A2324), CircleShape), contentAlignment = Alignment.Center) {
        Icon(if (place.isEmpty()) Icons.Outlined.MoreHoriz else Icons.Outlined.Public, null, tint = Riggy.Muted, modifier = Modifier.size(size * 0.78f))
    }
}

/** Fades a scrolling list out at its top and bottom edge. */
fun Modifier.fadeEdges(top: Dp, bottom: Dp, colour: Color = Riggy.BgDeep): Modifier = drawWithContent {
    drawContent()
    if (top > 0.dp) drawRect(Brush.verticalGradient(listOf(colour, colour.copy(alpha = 0f)), endY = top.toPx()), size = size.copy(height = top.toPx()))
    if (bottom > 0.dp) {
        val h = bottom.toPx()
        drawRect(Brush.verticalGradient(listOf(colour.copy(alpha = 0f), colour), startY = size.height - h, endY = size.height), topLeft = Offset(0f, size.height - h), size = size.copy(height = h))
    }
}
