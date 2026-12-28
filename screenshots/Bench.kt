package com.riggyiptv.app.ui

import android.os.SystemClock
import android.util.Log
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.data.Repository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/** Put into the app by bench-tv.yml only: how long a full-size playlist takes, four times over. */
object Bench {
    suspend fun run(vm: AppViewModel, server: String, channels: List<Channel>) = withContext(Dispatchers.Default) {
        val p = vm.activePlaylist ?: return@withContext
        repeat(120) { if (vm.epg is Load.Loading || vm.epg is Load.Idle) delay(1_000) }
        delay(5_000)
        suspend fun time(name: String, what: suspend () -> Any?) = repeat(4) {
            System.gc(); delay(700)
            val t = SystemClock.elapsedRealtime()
            val r = runCatching { what() }
            Log.w("RiggyBench", "$name ${SystemClock.elapsedRealtime() - t} ms ${r.exceptionOrNull() ?: ""}")
        }
        time("channels") { vm.repo.live(p, vm.settings.liveFormat, Repository.Source.SAVED) }
        time("films") { vm.repo.movies(p, Repository.Source.SAVED) }
        time("series") { vm.repo.series(p, Repository.Source.SAVED) }
        time("guide") { vm.repo.epg(p, channels) }
        time("m3u") { vm.repo.fetchM3u("bench", "$server/list.m3u") }
        time("town") { vm.repo.likelyTown() }
        Log.w("RiggyBench", "done")
    }
}
