package com.riggyiptv.app.ui

import android.graphics.Bitmap
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.HighQuality
import androidx.compose.material.icons.outlined.SmartDisplay
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Size
import coil.transform.Transformation
import com.riggyiptv.app.core.FilmVersion
import com.riggyiptv.app.core.Following
import com.riggyiptv.app.core.numberOf
import com.riggyiptv.app.core.About
import com.riggyiptv.app.core.Episode
import com.riggyiptv.app.core.Library
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Season
import com.riggyiptv.app.core.Series
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.core.WatchEntry
import kotlinx.coroutines.delay

/** What the app leaves free around its pages, for a picture that goes to the edges of the screen all the same. */
class PageEdge(val left: Dp, val top: Dp, val right: Dp)
val LocalPageEdge = staticCompositionLocalOf { PageEdge(0.dp, 0.dp, 0.dp) }

// ---------- the picture ----------

/** Far out of focus: the light of a poster without its shapes. Made once and small. */
private object OutOfFocus : Transformation {
    private const val W = 40
    private const val H = 60
    override val cacheKey = "out of focus"
    override suspend fun transform(input: Bitmap, size: Size): Bitmap {
        val px = IntArray(W * H)
        Bitmap.createScaledBitmap(input, W, H, true).getPixels(px, 0, W, 0, 0, W, H)
        repeat(3) { soften(px, W, H, 6) }
        return Bitmap.createBitmap(px, W, H, Bitmap.Config.ARGB_8888)
    }
}

/** Every point becomes the middle of those around it, first along the rows and then along the columns. */
internal fun soften(px: IntArray, w: Int, h: Int, r: Int) {
    fun line(from: Int, step: Int, n: Int) {
        val a = IntArray(n) { px[from + it * step] }
        for (i in 0 until n) {
            var red = 0; var green = 0; var blue = 0
            for (k in -r..r) { val c = a[(i + k).coerceIn(0, n - 1)]; red += c shr 16 and 255; green += c shr 8 and 255; blue += c and 255 }
            val m = 2 * r + 1
            px[from + i * step] = (255 shl 24) or (red / m shl 16) or (green / m shl 8) or blue / m
        }
    }
    for (y in 0 until h) line(y * w, 1, w)
    for (x in 0 until w) line(x, w, h)
}

/**
 * The film's own picture from edge to edge, dark where the words are. Without a wide one the poster stands at the right, in
 * its own light. Both wait a moment for what the provider has to tell, so that one doesn't jump in for the other.
 */
@Composable
private fun Stage(title: String, poster: String, about: About?, cardWidth: Dp, list: LazyListState) {
    val compact = cardWidth <= 0.dp
    val edge = LocalPageEdge.current
    val context = LocalContext.current
    val wide = about?.backdrop.orEmpty()
    var there by remember(wide) { mutableStateOf(false) }
    var failed by remember(wide) { mutableStateOf(false) }
    var waited by remember(poster) { mutableStateOf(false) }
    LaunchedEffect(poster) { delay(1_200); waited = true }
    val picture by animateFloatAsState(if (there) 1f else 0f, tween(450), label = "picture")
    val card by animateFloatAsState(if (!there && ((about != null && (wide.isEmpty() || failed)) || waited)) 1f else 0f, tween(350), label = "card")
    fun gone(): Float = if (list.firstVisibleItemIndex > 0) 1f else (list.firstVisibleItemScrollOffset / 500f).coerceAtMost(1f)
    Box(Modifier.fillMaxSize().layout { m, c ->
        val left = edge.left.roundToPx(); val top = edge.top.roundToPx(); val right = edge.right.roundToPx()
        val p = m.measure(Constraints.fixed(c.maxWidth + left + right, c.maxHeight + top))
        layout(c.maxWidth, c.maxHeight) { p.place(-left, -top) }
    }) {
        if (poster.isNotBlank() && picture < 1f) AsyncImage(
            model = remember(poster) { ImageRequest.Builder(context).data(poster).size(120, 180).allowHardware(false).transformations(OutOfFocus).crossfade(300).build() },
            contentDescription = null, contentScale = ContentScale.Crop, alpha = 0.62f, modifier = Modifier.fillMaxSize()
        )
        if (wide.isNotEmpty() && !failed) AsyncImage(
            model = wide, contentDescription = null, contentScale = ContentScale.Crop, alignment = BiasAlignment(1f, -0.5f),
            onSuccess = { there = true }, onError = { failed = true },
            modifier = Modifier.fillMaxSize().graphicsLayer { alpha = picture; compositingStrategy = CompositingStrategy.ModulateAlpha }
        )
        Box(Modifier.fillMaxSize().drawWithCache {
            fun dark(a: Float) = Riggy.BgDeep.copy(alpha = a)
            val across = if (compact) null else Brush.horizontalGradient(0f to dark(0.97f), 0.3f to dark(0.86f), 0.52f to dark(0.45f), 0.78f to dark(0.06f), 1f to dark(0.1f))
            val down = if (compact) Brush.verticalGradient(0f to dark(0.3f), 0.5f to dark(0.86f), 1f to Riggy.BgDeep)
            else Brush.verticalGradient(0f to dark(0.3f), 0.25f to Color.Transparent, 0.55f to dark(0.15f), 0.82f to dark(0.85f), 1f to Riggy.BgDeep)
            onDrawBehind {
                if (across != null) drawRect(across)
                drawRect(down)
                val g = gone()
                if (g > 0f) drawRect(Riggy.BgDeep, alpha = 0.62f * g)
            }
        })
        if (card > 0f && !compact) {
            val shape = RoundedCornerShape(18.dp)
            Artwork(
                poster, Tidy.film(title).title,
                Modifier.align(Alignment.TopEnd).padding(top = 52.dp, end = 74.dp).width(cardWidth).aspectRatio(2f / 3f)
                    .graphicsLayer { alpha = card * (1f - gone()); translationY = -gone() * 160.dp.toPx() }
                    .shadow(28.dp, shape).clip(shape).border(1.dp, Riggy.Metal, shape)
            )
        }
    }
}

// ---------- the words ----------

/** Words over a picture. */
@Composable
private fun lit() = LocalTextStyle.current.copy(shadow = Shadow(Color.Black.copy(alpha = 0.7f), Offset(0f, 2f), 14f))

/** "★ 8.4   2025   2h 4m   [12A] [4K]" */
@Composable
private fun Facts(rating: String, items: List<String>, signs: List<String>) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        numberOf(rating)?.takeIf { it > 0 }?.let {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Star, "Rated", tint = Color(0xFFF2EDE9), modifier = Modifier.size(17.dp))
                Spacer(Modifier.width(4.dp))
                Text(String.format(java.util.Locale.US, "%.1f", it), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            }
        }
        for (i in items) if (i.isNotBlank()) Text(i, color = Riggy.Muted, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1)
        for (s in signs) if (s.isNotBlank()) Text(
            s, color = Riggy.Muted, fontSize = 12.sp, lineHeight = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
            modifier = Modifier.border(1.dp, Color(0x80D6CFCB), RoundedCornerShape(4.dp)).padding(horizontal = 6.dp, vertical = 2.dp)
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Words(title: String, rating: String, facts: List<String>, signs: List<String>, genres: String, plot: String, lines: Int, credit: String, left: Pair<Float, String>?, buttons: @Composable RowScope.(first: Modifier) -> Unit) {
    Column(Modifier.widthIn(max = 520.dp)) {
        val size = when { title.length <= 16 -> 38.sp; title.length <= 30 -> 32.sp; else -> 26.sp }
        Text(title, color = Color.White, fontSize = size, lineHeight = size * 1.12f, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis, style = lit())
        Spacer(Modifier.height(10.dp))
        Facts(rating, facts, signs)
        if (genres.isNotBlank()) { Spacer(Modifier.height(6.dp)); Text(genres, color = Riggy.Dim, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        if (plot.isNotBlank()) { Spacer(Modifier.height(12.dp)); Text(plot, color = Riggy.Muted, fontSize = 15.sp, lineHeight = 21.sp, maxLines = lines, overflow = TextOverflow.Ellipsis, style = lit()) }
        if (credit.isNotBlank()) { Spacer(Modifier.height(8.dp)); Text(credit, color = Riggy.Dim, fontSize = 13.sp, lineHeight = 18.sp, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        if (left != null) {
            Spacer(Modifier.height(14.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                ProgressLine(left.first, Modifier.width(240.dp))
                Spacer(Modifier.width(12.dp))
                Text(left.second, color = Riggy.Dim, fontSize = 13.sp, maxLines = 1)
            }
        }
        Spacer(Modifier.height(16.dp))
        // From below the remote always comes to the first one.
        val door = remember { Door() }
        FlowRow(Modifier.door(door), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) { buttons(Modifier.behind(door)) }
    }
}

/** With the remote on the buttons the page is at its top, title and all; further down the line it's on stays above the middle. */
@OptIn(ExperimentalFoundationApi::class)
private class Following(private val list: LazyListState) : BringIntoViewSpec {
    var onWords = false
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float = when {
        !onWords -> offset - ((containerSize - size) * 0.42f).coerceAtLeast(0f)
        list.firstVisibleItemIndex == 0 -> -list.firstVisibleItemScrollOffset.toFloat()
        else -> offset - containerSize
    }
}

/** The picture, the words over it, and what comes below them. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TitlePage(vm: AppViewModel, key: String, title: String, poster: String, about: About?, peek: Dp, card: Dp, words: @Composable (compact: Boolean) -> Unit, below: LazyListScope.() -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val compact = maxWidth < 600.dp
        val tall = maxHeight
        val list = vm.listState("title:$key")
        val following = remember(list) { Following(list) }
        Stage(title, poster, about, if (compact) 0.dp else card, list)
        CompositionLocalProvider(LocalBringIntoViewSpec provides following) {
            LazyColumn(Modifier.fillMaxSize(), list, contentPadding = PaddingValues(start = 4.dp, bottom = 26.dp)) {
                item(key = "words") {
                    Box(Modifier.fillMaxWidth().heightIn(min = tall - peek).onFocusChanged { following.onWords = it.hasFocus }, contentAlignment = Alignment.BottomStart) {
                        Box(Modifier.padding(top = 40.dp, bottom = 18.dp)) { words(compact) }
                    }
                }
                below()
            }
        }
    }
}

/** "58 min left" */
private fun remaining(e: WatchEntry?): Pair<Float, String>? {
    if (e == null || e.durationMs <= 0 || Library.resumePosition(e) <= 0) return null
    val m = ((e.durationMs - e.positionMs) / 60_000).coerceAtLeast(1)
    return e.progress to if (m >= 60) "${m / 60} h ${m % 60} min left" else "$m min left"
}

@Composable
private fun Trailer(vm: AppViewModel, a: About?, key: String) { if (!a?.trailer.isNullOrEmpty()) TvButton("Trailer", { vm.openTrailer(a!!.trailer) }, icon = Icons.Outlined.SmartDisplay, focusKey = key) }

private fun credit(a: About?): String = listOfNotNull(
    a?.cast?.takeIf { it.isNotEmpty() }?.let { "With ${it.joinToString(", ")}" },
    a?.director?.takeIf { it.isNotBlank() }?.let { "Directed by $it" }
).joinToString(". ")

// ---------- films ----------

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MovieDetailScreen(vm: AppViewModel, movie: Movie) {
    val key = movie.ref.key
    // The same film with another kind of picture (see Versions), once it's chosen.
    var on by remember(key) { mutableStateOf(movie) }
    val versions by produceState(emptyList<FilmVersion>(), key, vm.movies) { value = vm.versionsOf(movie) }
    LaunchedEffect(on.ref.key) { vm.ensureMovieInfo(on) }
    val first = vm.movieInfo[key] ?: movie
    // What the provider doesn't say about that one is taken from the one that was opened.
    val m = if (on.ref.key == key) first else (vm.movieInfo[on.ref.key] ?: on).let { it.copy(poster = it.poster.ifBlank { first.poster }, plot = it.plot.ifBlank { first.plot }, rating = it.rating.ifBlank { first.rating }, year = it.year.ifBlank { first.year }) }
    val about = vm.about[on.ref.key]?.or(vm.about[key]) ?: vm.about[key]
    val name = remember(m.name) { Tidy.film(m.name) }
    val entry = vm.history.firstOrNull { it.ref.key == on.ref.key }
    val resume = Library.resumePosition(entry)
    val screenKey = Screen.MovieDetail(movie).key
    val fav = vm.isFavourite(m.ref)
    val usual = LocalBringIntoViewSpec.current
    val more by produceState(emptyList<Movie>(), key, vm.movies) { value = vm.moreLike(movie) }
    TitlePage(vm, screenKey, m.name, m.poster, about, if (more.isEmpty()) 40.dp else 116.dp, 232.dp, { compact ->
        Words(
            name.title, m.rating, listOf(m.year.ifBlank { name.year }, about?.runtime.orEmpty()), listOf(about?.age.orEmpty()) + name.tags.take(2),
            about?.genres?.joinToString(", ").orEmpty().ifBlank { Tidy.group(m.group).title }, m.plot.ifBlank { if (about == null) " " else "Your provider doesn't say what it's about." },
            if (compact) 6 else 4, credit(about), remaining(entry)
        ) { first ->
            TvButton(if (resume > 0) "Resume" else "Play", { vm.playMovie(m) }, first, icon = Icons.Filled.PlayArrow, focusKey = "first:$screenKey", style = ButtonStyle.Primary)
            if (resume > 0) TvButton("From the start", {
                vm.onProgress(com.riggyiptv.app.player.PlayItem(m.ref, m.name), 0L, entry?.durationMs ?: 0L, final = true)
                vm.playMovie(m)
            }, icon = Icons.Filled.Replay, focusKey = "movie:restart")
            if (versions.isNotEmpty()) {
                val i = versions.indexOfFirst { it.movie.ref.key == on.ref.key }.coerceAtLeast(0)
                TvButton("Quality: ${versions[i].called}", { on = versions[(i + 1) % versions.size].movie }, icon = Icons.Outlined.HighQuality, focusKey = "movie:version")
            }
            Trailer(vm, about, "movie:trailer")
            TvButton(if (fav) "Saved" else "Favourite", { vm.toggleFavourite(m) }, icon = if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, focusKey = "movie:fav")
        }
    }) {
        if (more.isNotEmpty()) item(key = "more") {
            Column {
                SectionTitle("More like this")
                CompositionLocalProvider(LocalBringIntoViewSpec provides usual) {
                    LazyRow(state = vm.listState("more:$key"), horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(start = 2.dp, end = 12.dp, top = 6.dp, bottom = 6.dp)) {
                        items(more, key = { it.ref.key }) { o ->
                            PosterCard(o.name, underPoster(o.year, o.name, o.rating), o.poster, "more:${o.ref.key}", vm.isFavourite(o.ref), Modifier.width(122.dp)) { vm.push(Screen.MovieDetail(o)) }
                        }
                    }
                }
            }
        }
    }
}

// ---------- series ----------

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SeriesDetailScreen(vm: AppViewModel, series: Series) {
    val key = series.ref.key
    LaunchedEffect(key) { vm.ensureSeasons(series) }
    val screenKey = Screen.SeriesDetail(series).key
    val load = vm.seasons[key] ?: Load.Loading
    val about = vm.about[key]
    val name = remember(series.name) { Tidy.film(series.name) }
    val fav = vm.isFavourite(series.ref)
    val seasons = (load as? Load.Ready)?.data.orEmpty()
    val last = vm.history.firstOrNull { it.parentId == key }
    val nextUp = remember(seasons, last) { nextEpisode(last, seasons) }
    // It opens at the season that is being watched.
    val chosen = vm.selectedSeason[key] ?: nextUp?.season ?: seasons.firstOrNull()?.number
    val season = seasons.firstOrNull { it.number == chosen } ?: seasons.firstOrNull()
    val usual = LocalBringIntoViewSpec.current

    TitlePage(vm, screenKey, series.name, series.poster, about, 186.dp, 188.dp, { compact ->
        Words(
            name.title, series.rating, listOf(series.year.ifBlank { about?.year.orEmpty() }.ifBlank { name.year }, if (seasons.isNotEmpty()) counted(seasons.size, "season") else ""),
            listOf(about?.age.orEmpty()) + name.tags.take(2), about?.genres?.joinToString(", ").orEmpty().ifBlank { Tidy.group(series.group).title },
            about?.plot.orEmpty().ifBlank { series.plot }.ifBlank { if (load is Load.Loading) " " else "" }, if (compact) 5 else 3, credit(about),
            remaining(last?.takeIf { it.ref.key == nextUp?.ref?.key })?.let { it.first to "${it.second} of episode ${nextUp?.number}" }
        ) { first ->
            TvButton(
                when {
                    load is Load.Loading -> "Loading episodes…"
                    nextUp == null -> "Play"
                    else -> "${if (last != null) "Continue" else "Play"} S${nextUp.season} E${nextUp.number}"
                },
                { if (nextUp != null) vm.playEpisode(series, seasons, nextUp) else if (load is Load.Failed) vm.ensureSeasons(series, force = true) },
                first, icon = Icons.Filled.PlayArrow, focusKey = "first:$screenKey", style = ButtonStyle.Primary
            )
            Trailer(vm, about, "series:trailer")
            TvButton(if (fav) "Saved" else "Favourite", { vm.toggleFavourite(series) }, icon = if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, focusKey = "series:fav")
        }
    }) {
        when (load) {
            is Load.Loading, Load.Idle -> item(key = "loading") {
                Row(Modifier.padding(vertical = 18.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(color = Riggy.AccentBright, strokeWidth = 2.dp, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text("Loading seasons and episodes…", color = Riggy.Muted, fontSize = 15.sp)
                }
            }
            is Load.Failed -> item(key = "failed") {
                Column(Modifier.padding(vertical = 8.dp).widthIn(max = 620.dp)) {
                    Text("Couldn't load the episodes", color = Color(0xFFFF9EA2), fontSize = 17.sp, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(4.dp))
                    Text(load.message, color = Riggy.Muted, fontSize = 14.sp, lineHeight = 20.sp)
                    Spacer(Modifier.height(12.dp))
                    TvButton("Try again", { vm.ensureSeasons(series, force = true) }, icon = Icons.Filled.Refresh, focusKey = "series:retry")
                }
            }
            is Load.Ready -> if (season != null) {
                item(key = "seasons") {
                    CompositionLocalProvider(LocalBringIntoViewSpec provides usual) {
                        val door = remember { Door() }
                        LazyRow(state = vm.listState("seasons:$key"), horizontalArrangement = Arrangement.spacedBy(6.dp), contentPadding = PaddingValues(vertical = 4.dp), modifier = Modifier.padding(bottom = 6.dp).door(door)) {
                            items(seasons, key = { it.number }) { s -> GroupPill(s.name, s.number == season.number, { vm.selectedSeason[key] = s.number }, focusKey = "season:$key:${s.number}", modifier = if (s.number == season.number) Modifier.behind(door) else Modifier) }
                        }
                    }
                }
                itemsIndexed(season.episodes, key = { _, e -> e.ref.key }) { _, ep ->
                    EpisodeRow(ep, series.poster, name.title, vm.history.firstOrNull { it.ref.key == ep.ref.key }, ep.ref.key == nextUp?.ref?.key && last != null) { vm.playEpisode(series, seasons, ep) }
                }
            }
        }
    }
}

private fun nextEpisode(last: WatchEntry?, seasons: List<Season>): Episode? {
    val all = seasons.flatMap { it.episodes }
    if (all.isEmpty()) return null
    val idx = if (last == null) 0 else all.indexOfFirst { it.ref.key == last.ref.key }
    if (last == null || idx < 0) return all.first()
    val finished = last.durationMs > 0 && last.positionMs > last.durationMs * 95 / 100
    return if (finished) all.getOrNull(idx + 1) ?: all[idx] else all[idx]
}

@Composable
private fun EpisodeRow(ep: Episode, poster: String, series: String, entry: WatchEntry?, isNext: Boolean, play: () -> Unit) {
    TvSurface(
        onClick = play, focusKey = "ep:${ep.ref.key}", modifier = Modifier.fillMaxWidth().padding(bottom = 6.dp).height(74.dp),
        color = Color(0xB3100E0F), scaleOnFocus = 1.01f
    ) { _ ->
        Row(Modifier.fillMaxSize().padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(96.dp).height(54.dp).clip(RoundedCornerShape(6.dp))) {
                Artwork(ep.image.ifBlank { poster }, ep.title, Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0x99000000)))))
                Text("E${ep.number}", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, modifier = Modifier.align(Alignment.BottomStart).padding(5.dp))
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(remember(ep.title, series) { Following.named(ep.title, series, ep.number) }, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    if (isNext) { Spacer(Modifier.width(10.dp)); Text("Next up", color = Riggy.AccentBright, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1) }
                }
                val meta = listOfNotNull(if (ep.durationSecs >= 60) "${ep.durationSecs / 60} min" else null, ep.plot.takeIf { it.isNotBlank() }).joinToString("   ")
                if (meta.isNotBlank()) Text(meta, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry != null && entry.durationMs > 0) { Spacer(Modifier.height(5.dp)); ProgressLine(entry.progress, Modifier.width(200.dp), height = 3.dp) }
            }
        }
    }
}
