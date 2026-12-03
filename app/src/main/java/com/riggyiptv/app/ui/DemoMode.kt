package com.riggyiptv.app.ui

import android.content.Intent
import android.util.Log
import androidx.lifecycle.LifecycleCoroutineScope
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.SeriesLibrary
import com.riggyiptv.app.core.VodLibrary
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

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
        val url = intent?.getStringExtra("demoPlaylist") ?: return
        val epg = intent.getStringExtra("demoEpg").orEmpty()
        val screen = intent.getStringExtra("demoScreen") ?: "home"
        scope.launch {
            if (vm.playlists.isEmpty()) {
                // saveM3uUrl ignores calls while busy, so retry until it starts.
                repeat(20) {
                    if (vm.playlists.isEmpty() && vm.busy == null) vm.saveM3uUrl(null, "My TV", url, epg)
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
            when (screen) {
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
                else -> vm.go(Section.HOME, focusContent = true)
            }
            delay(if (screen == "player") 15_000 else 6_000)
            vm.dismissMessage(vm.message?.id ?: -1)
            Log.i("RiggyDemo", "ready $screen")
        }
    }
}
