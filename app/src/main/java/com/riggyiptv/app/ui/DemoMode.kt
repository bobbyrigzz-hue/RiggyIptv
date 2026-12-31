package com.riggyiptv.app.ui

import android.content.Intent
import android.util.Log
import androidx.lifecycle.LifecycleCoroutineScope
import com.riggyiptv.app.core.GoingOn
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.SeriesLibrary
import com.riggyiptv.app.core.VodLibrary
import com.riggyiptv.app.data.WeatherSource
import com.riggyiptv.app.player.PlayItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Screenshot mode for store listings. Only used by debug builds (MainActivity checks BuildConfig.DEBUG),
 * so it is removed from the release app.
 *
 * adb shell am start -n com.riggyiptv.app.debug/com.riggyiptv.app.MainActivity \
 *   --es demoPlaylist URL --es demoEpg URL --es demoScreen home|live|guide|movies|movie|show|player
 *
 * Logs "RiggyDemo: ready <screen>" once the screen is showing.
 */
object DemoMode {
    fun run(scope: LifecycleCoroutineScope, vm: AppViewModel, intent: Intent?) {
        val server = intent?.getStringExtra("demoServer")
        if (server != null && intent.getStringExtra("demoScreen") == "selftest") { SelfTest.run(scope, vm, server); return }
        val url = server ?: intent?.getStringExtra("demoPlaylist") ?: return
        val epg = intent?.getStringExtra("demoEpg").orEmpty()
        val screen = intent?.getStringExtra("demoScreen") ?: "home"
        if (screen == "opening") {
            // The opening itself, stopped at a given point; with a playlist already there it's the quick one.
            Opening.hold = intent?.getFloatExtra("hold", 9f)
            if (vm.playlists.isEmpty()) scope.launch { while (vm.busy != null) delay(100); vm.saveXtream(null, "My TV", url, "u", "p", "") }
            return
        }
        vm.skipOpening = true; vm.opening = null
        if (server != null && intent.getStringExtra("demoWeather") != "real") WeatherSource.address = "$server/weather"
        scope.launch {
            if (vm.playlists.isEmpty()) {
                // saveM3uUrl ignores calls while busy, so retry until it starts.
                repeat(20) {
                    if (vm.playlists.isEmpty() && vm.busy == null) {
                        if (server != null) vm.saveXtream(null, "My TV", server, "u", "p", "") else vm.saveM3uUrl(null, "My TV", url, epg)
                    }
                    delay(500)
                    if (vm.playlists.isNotEmpty()) return@repeat
                }
            }
            repeat(120) { if (vm.live !is Load.Ready<*>) delay(500) }
            vm.ensureMovies()
            vm.ensureSeries()
            vm.ensureEpg(force = false)
            repeat(120) { if (vm.movies !is Load.Ready<*> || vm.series !is Load.Ready<*>) delay(500) }
            val channels = ((vm.live as? Load.Ready<*>)?.data as? LiveLibrary)?.channels.orEmpty()
            val films = ((vm.movies as? Load.Ready<*>)?.data as? VodLibrary)?.movies.orEmpty()
            val shows = ((vm.series as? Load.Ready<*>)?.data as? SeriesLibrary)?.series.orEmpty()
            if (vm.favourites.isEmpty()) {
                channels.drop(1).take(3).forEach { vm.toggleFavourite(it) }
                films.takeLast(2).forEach { vm.toggleFavourite(it) }
            }
            vm.dismissMessage(vm.message?.id ?: -1)
            vm.setLayout(if (screen.startsWith("box")) com.riggyiptv.app.core.AppLayout.CLASSIC else com.riggyiptv.app.core.AppLayout.MODERN)
            when (screen.removePrefix("box")) {
                "town" -> vm.push(Screen.TownChoice)
                "lands" -> vm.push(Screen.LandsChoice)
                // The check of the connection: while it measures, and what it says about a slow provider.
                "line", "lineslow" -> {
                    vm.go(Section.SETTINGS); vm.settingsPart = LINE; vm.focus.request("settings:line"); delay(1_500)
                    val now = System.currentTimeMillis()
                    val c = com.riggyiptv.app.core.Checkup(home = 94e6, provider = 6.2e6, answer = 0.3, ends = now + 90 * 86_400_000L, allowed = 2, others = 1, stops = 7, minutes = 34, now = now, band = "2.4", strength = 2)
                    if (screen.endsWith("line")) vm.lineCheck.pretend(c.copy(provider = null, answer = null), LineCheck.Step.STREAM, 46e6) else vm.lineCheck.pretend(c, LineCheck.Step.DONE, 0.0)
                }
                "live" -> vm.go(Section.LIVE, focusContent = true)
                "guide" -> vm.go(Section.GUIDE, focusContent = true)
                "movies" -> vm.go(Section.MOVIES, focusContent = true)
                "series" -> vm.go(Section.SERIES, focusContent = true)
                "movie" -> {
                    vm.go(Section.MOVIES)
                    films.firstOrNull()?.let { vm.push(Screen.MovieDetail(it)) }
                }
                "show" -> {
                    vm.go(Section.SERIES)
                    shows.firstOrNull()?.let { vm.push(Screen.SeriesDetail(it)) }
                }
                "player" -> channels.firstOrNull()?.let { vm.playChannel(it, channels) }
                "slow" -> channels.firstOrNull { it.name.startsWith("Wild Earth ") }?.let { c ->
                    vm.playChannel(c, listOf(c) + channels)
                    repeat(40) { if (vm.versions.isEmpty()) delay(250) }
                    delay(5_000); vm.playback.pretendStops()
                }
                "film" -> films.getOrNull(1)?.let { vm.playMovie(it) }
                "going" -> {
                    // Half a film, one series to go on with, and one that has a new episode.
                    fun seen(i: PlayItem, far: Float) { vm.onStarted(i); vm.onProgress(i, (6_600_000 * far).toLong(), 6_600_000L, true) }
                    suspend fun set(q: String) = withContext(Dispatchers.IO) { runCatching { java.net.URL("$server/_set?$q").readText() } }
                    set("more=0"); films.getOrNull(1)?.let { seen(PlayItem(it.ref, it.name, it.year, it.poster), 0.47f) }
                    for ((k, x) in shows.take(2).withIndex().reversed()) {
                        vm.ensureSeasons(x); repeat(40) { if (vm.seasons[x.ref.key] !is Load.Ready<*>) delay(250) }
                        val all = vm.episodes(x, (vm.seasons[x.ref.key] as? Load.Ready)?.data.orEmpty())
                        if (all.size > 3) seen(if (k == 0) all.last() else all[2], 0.99f)
                        repeat(40) { if (vm.nexts[x.ref.key] == null) delay(250) }
                    }
                    set("more=1"); vm.ensureSeries(force = true); repeat(80) { if (vm.goingOn.none { it.why == GoingOn.Why.NEW }) delay(250) }
                    set("more=0"); vm.go(Section.HOME, focusContent = true)
                }
                "episode" -> shows.firstOrNull()?.let { x ->
                    vm.go(Section.SERIES); vm.push(Screen.SeriesDetail(x)); vm.ensureSeasons(x)
                    repeat(40) { if (vm.seasons[x.ref.key] !is Load.Ready<*>) delay(250) }
                    val all = (vm.seasons[x.ref.key] as? Load.Ready)?.data.orEmpty()
                    vm.showsDetails = true
                    vm.playEpisode(x, all, all.first().episodes.first())
                    delay(12_000); vm.playback.seekBy(vm.playback.ui.durationMs - 19_500 - vm.playback.ui.positionMs)
                }
                "mini" -> { vm.go(Section.MOVIES, focusContent = true); channels.firstOrNull()?.let { vm.playChannel(it, channels) }; delay(8_000); vm.shrinkPlayer() }
                "catchup" -> vm.go(Section.CATCHUP, focusContent = true)
                "catchupday" -> { vm.go(Section.CATCHUP); channels.firstOrNull { it.hasCatchup }?.let { vm.openCatchup(it) } }
                "favourites" -> vm.go(Section.FAVOURITES, focusContent = true)
                "search" -> vm.go(Section.SEARCH, focusContent = true)
                "settings" -> vm.go(Section.SETTINGS, focusContent = true)
                "playlists" -> vm.go(Section.PLAYLISTS, focusContent = true)
                "vpn" -> vm.go(Section.VPN, focusContent = true)
                "addplaylist" -> { vm.go(Section.PLAYLISTS); vm.push(Screen.EditPlaylist(null)) }
                else -> vm.go(Section.HOME, focusContent = true)
            }
            delay(if (screen == "player" || screen == "film") 15_000 else if (screen == "slow") 1_500 else if (screen == "episode") 5_000 else 6_000)
            vm.dismissMessage(vm.message?.id ?: -1)
            Log.i("RiggyDemo", "ready $screen")
        }
    }
}
