package com.riggyiptv.app.ui

import android.util.Log
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.WatchEntry
import com.riggyiptv.app.player.PlayItem
import kotlin.math.abs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Drives the real app against the pretend one-connection provider (screenshots/mock_provider.py) the way a
 * person would, and logs the results as "RiggyTest". Debug builds only (see DemoMode).
 */
object SelfTest {
    private lateinit var vm: AppViewModel
    private lateinit var server: String

    private fun note(s: String) = Log.i("RiggyTest", s).let { }
    private fun check(ok: Boolean, what: String) = note((if (ok) "ok    " else "FAIL  ") + what + if (ok) "" else "   [${vm.playback.ui}]")
    private suspend fun until(limitMs: Long, f: () -> Boolean): Boolean {
        val t = System.currentTimeMillis()
        while (System.currentTimeMillis() - t < limitMs) { if (f()) return true; delay(50) }
        return false
    }
    private suspend fun get(path: String): String = withContext(Dispatchers.IO) { runCatching { java.net.URL(server + path).readText() }.getOrDefault("") }

    /** The longest that the picture stands still while a channel is watched for a while. */
    private suspend fun stillest(seconds: Int): Long {
        var last = -1; var since = System.currentTimeMillis(); var worst = 0L
        repeat(seconds * 10) {
            val n = vm.playback.player().videoDecoderCounters?.let { it.ensureUpdated(); it.renderedOutputBufferCount } ?: 0
            val now = System.currentTimeMillis()
            if (n != last) { last = n; since = now } else worst = maxOf(worst, now - since)
            delay(100)
        }
        return worst
    }

    private suspend fun opened(): Int = Regex(""""connections": (\d+)""").find(get("/_stats"))?.groupValues?.get(1)?.toIntOrNull() ?: 0
    private suspend fun connections(): Int = Regex(""""active": (\d+)""").find(get("/_stats"))?.groupValues?.get(1)?.toIntOrNull() ?: -1

    /** The picture is moving: the clock goes forward by itself. */
    private suspend fun moving(what: String, limitMs: Long = 25_000) {
        val pb = vm.playback
        val t0 = System.currentTimeMillis()
        delay(800)
        val ok = until(limitMs) { !pb.isScrubbing && pb.ui.playing && !pb.ui.buffering && pb.ui.error == null && pb.player().videoSize.width > 0 }
        val took = System.currentTimeMillis() - t0
        if (!ok) {
            check(false, what)
            val p = pb.player()
            note("      state ${p.playbackState} loading ${p.isLoading} buffered ${p.totalBufferedDuration} items ${p.mediaItemCount} size ${p.videoSize.width} frames ${p.videoDecoderCounters?.renderedOutputBufferCount} dropped ${p.videoDecoderCounters?.droppedBufferCount} audio ${p.audioDecoderCounters?.renderedOutputBufferCount}")
            return
        }
        val a = pb.player().currentPosition
        delay(1_600)
        val b = pb.player().currentPosition
        // A channel that was cut off carries on with the next connection, whose clock starts again.
        val moved = if (b < a && pb.current?.isLive == true) 1_600L else b - a
        check(moved in 600L..3_500L && pb.ui.error == null, "$what (${took / 100 / 10.0} s, clock +$moved ms)")
        if (took > 5_000) note("      slow: " + get("/_stats").substringBefore("\"log\""))
    }

    fun run(scope: CoroutineScope, model: AppViewModel, address: String) {
        vm = model; server = address
        vm.skipOpening = true; vm.opening = null
        scope.launch {
            try { steps() } catch (e: Exception) { note("FAIL  crashed: $e") }
            note("done")
        }
    }

    private suspend fun steps() {
        val pb = vm.playback
        if (vm.playlists.isEmpty()) vm.saveXtream(null, "Test TV", server, "u", "p", "")
        until(30_000) { vm.live is Load.Ready }
        vm.ensureMovies(); vm.ensureSeries()
        until(30_000) { vm.movies is Load.Ready && vm.series is Load.Ready }
        val chans = ((vm.live as? Load.Ready<LiveLibrary>)?.data?.channels).orEmpty()
        val films = (vm.movies as? Load.Ready)?.data?.movies.orEmpty()
        if (chans.size < 9 || films.size < 6) { note("FAIL  catalogue ${vm.formError}"); return }

        // Lists saved for the next start
        vm.activePlaylist?.let { p ->
            check(vm.repo.hasSaved(p), "lists are saved")
            val again = com.riggyiptv.app.data.Repository(vm.getApplication<android.app.Application>())
            val from = com.riggyiptv.app.data.Repository.Source.SAVED
            val l = runCatching { again.live(p, vm.settings.liveFormat, from) }.getOrNull()
            val m = runCatching { again.movies(p, from) }.getOrNull()
            val s = runCatching { again.series(p, from) }.getOrNull()
            check(l == (vm.live as? Load.Ready)?.data && m == (vm.movies as? Load.Ready)?.data && s == (vm.series as? Load.Ready)?.data, "saved lists open the same as the provider's")
            val raw = java.io.File(vm.getApplication<android.app.Application>().cacheDir, "catalogue").listFiles().orEmpty()
            check(raw.isNotEmpty() && raw.none { f -> f.name.endsWith(".part") || f.readBytes().toString(Charsets.ISO_8859_1).contains("stream_id") }, "saved lists are complete and encrypted")
        }

        vm.playChannel(chans[0], chans); moving("a channel starts")
        for (i in 1..3) { pb.step(1); moving("next channel $i") }
        repeat(7) { pb.step(1); delay(150) }
        check(pb.index == 10, "seven quick presses end on the right channel")
        moving("quick channel changes")
        pb.togglePlay(); delay(800)
        val held = pb.player().currentPosition; delay(1_000)
        check(abs(pb.player().currentPosition - held) < 60, "pause holds the picture")
        pb.togglePlay(); moving("play carries on")
        vm.shrinkPlayer(); delay(1_000); moving("mini player keeps playing")
        check(vm.back() && pb.isOpen, "back in the menus leaves the mini player alone")
        vm.playChannel(chans[4], chans); moving("another channel opened from the mini player")
        check(!vm.mini, "a new channel opens full screen")

        // Back and forth between two channels
        val one = pb.current?.ref?.key; pb.step(1); moving("the channel after it"); val two = pb.current?.ref?.key
        vm.lastChannel(); moving("the last channel again"); check(pb.current?.ref?.key == one && pb.queue.size == chans.size, "it's the one from before, in its list")
        vm.lastChannel(); moving("and back"); check(pb.current?.ref?.key == two, "back at the other one")

        // How many pictures a second there are, for TVs that can change to that
        check(pb.pace == 0f, "nobody asked for the pace, so it isn't measured")
        vm.setMatchPace(true)
        check(until(12_000) { pb.pace > 0f }, "the pace gets known"); check(pb.pace == 25f, "it's 25 (${pb.pace})")
        pb.step(1); check(pb.pace == 0f, "unknown for the next one"); moving("the next channel with the pace measured"); check(until(12_000) { pb.pace == 25f }, "known again")
        vm.setMatchPace(false); delay(300); check(pb.pace == 0f, "no longer measured"); moving("it goes on")

        // Every kind of picture and sound that channels come in. What the TV has no decoder for, the app does by itself.
        note("      sound that the app can do: " + (com.riggyiptv.app.player.Decoders.version() ?: "NONE"))
        for ((id, kind) in listOf(21 to "HEVC", 22 to "MPEG layer 2 sound", 23 to "Dolby Digital", 24 to "Dolby Digital Plus 5.1", 26 to "MPEG-2, as older channels are")) {
            val c = chans[0].copy(ref = chans[0].ref.copy(id = "$id"), name = kind)
            vm.playChannel(c, listOf(c))
            if (id == 26 && until(5_000) { pb.ui.blind != null || pb.player().videoSize.width == 720 } && pb.ui.blind != null) { note("      there's no decoder for it here: ${pb.ui.blind}"); continue }
            moving("a channel in $kind")
            val n = pb.player().audioDecoderCounters?.renderedOutputBufferCount ?: 0
            check(n > 10 && pb.audioTracks.any { it.selected } && pb.ui.blind == null, "it has sound ($n)")
        }
        for (ext in listOf("mkv", "ts")) {
            vm.closePlayer(); vm.playMovie(films[0].copy(ref = films[0].ref.copy(id = "900", ext = ext), name = "DTS")); moving("a film with DTS sound ($ext)")
            check((pb.player().audioDecoderCounters?.renderedOutputBufferCount ?: 0) > 10, "it has sound")
        }
        // A decoder of the TV's that doesn't work is left out from then on
        val mp3 = chans[0].copy(ref = chans[0].ref.copy(id = "27"), name = "MP3 sound")
        vm.playChannel(mp3, listOf(mp3)); moving("a channel in MP3, with the TV's own decoder")
        check(com.riggyiptv.app.player.Decoders.doWithout("audio/mpeg") && !com.riggyiptv.app.player.Decoders.doWithout("audio/mpeg"), "the TV's decoder is given up on once")
        vm.closePlayer(); vm.playChannel(mp3, listOf(mp3)); moving("the same with the app's")
        check((pb.player().audioDecoderCounters?.renderedOutputBufferCount ?: 0) > 10, "and it has sound")
        vm.closePlayer(); vm.playChannel(chans[8], chans); moving("an ordinary channel after that")
        // The other way of doing sound can be chosen while something plays
        vm.setPlainSound(true); moving("it goes on with the sound worked out here"); check(vm.playback.plainSound && (pb.player().audioDecoderCounters?.renderedOutputBufferCount ?: 0) > 10, "and has sound")
        vm.setPlainSound(false); moving("and with the TV's own way again")

        // Damaged on its way: what's left of a piece of Dolby sound isn't played, and the channel goes on
        for ((id, kind) in listOf(23 to "Dolby Digital", 24 to "Dolby Digital Plus 5.1")) {
            get("/_set?spoil=0.01&lose=0.001")
            val c = chans[0].copy(ref = chans[0].ref.copy(id = "$id"), name = kind)
            val before = com.riggyiptv.app.core.Dolby.left
            vm.playChannel(c, listOf(c)); moving("a damaged channel in $kind"); delay(12_000)
            val left = com.riggyiptv.app.core.Dolby.left - before
            check(left > 1 && pb.ui.error == null && pb.ui.playing, "$left damaged pieces of its sound weren't played")
            get("/_set?spoil=0&lose=0"); moving("it goes on")
        }
        // A line that brings less than the channel needs: it stops seldom, and it isn't opened anew for that
        run {
            get("/_set?line=0.8")
            pb.step(1); vm.playChannel(chans[8], chans); moving("a channel over a thin line")
            val before = opened(); var waits = 0; var was = false; var waited = 0
            repeat(600) { delay(100); val b = pb.ui.buffering; if (b) waited++; if (b && !was) waits++; was = b }
            check(waits in 1..5 && opened() == before && pb.ui.error == null, "over a thin line: it stopped $waits times in a minute, for ${waited / 10} s, opened again ${opened() - before} times")
            get("/_set?line=0"); moving("the line is fast enough again", 40_000)
        }

        // The same channel in other kinds of picture. One that keeps stopping over a thin line has a lighter one offered
        run {
            val big = chans.firstOrNull { it.name.startsWith("Wild Earth ") } ?: return@run check(false, "a channel that's there three times")
            vm.playChannel(big, listOf(big, chans[0])); moving("a channel that's there three times")
            check(until(15_000) { vm.versions.size == 3 } && vm.versions.map { it.called } == listOf("4K", "Normal", "HD") && vm.version?.called == "4K", "its versions: ${vm.versions.map { it.called }}")
            check(vm.betterOne == null, "nothing is offered while it plays")
            get("/_set?line=0.5")
            val t = System.currentTimeMillis()
            check(until(150_000) { vm.betterOne != null }, "it keeps stopping, and after ${(System.currentTimeMillis() - t) / 1000} s a lighter one is offered: ${vm.betterOne?.called}")
            get("/_set?line=0")
            val to = vm.betterOne; to?.let { vm.play(it) }; moving("the lighter one")
            check(to != null && pb.current?.ref?.key == to.channel.ref.key && pb.queue.size == 2 && !pb.struggles && vm.versions.size == 3 && vm.version == to, "it's in the other's place (${pb.current?.title}, ${pb.queue.size})")
            repeat(2) { vm.nextVersion(); delay(150) }; delay(1_000); moving("two further on")
            check(pb.current?.ref?.key == vm.version?.channel?.ref?.key && vm.versions.indexOf(vm.version) == (vm.versions.indexOf(to) + 2) % 3 && pb.queue.size == 2, "only the one it ends on is opened (${pb.current?.title})")
        }

        get("/_set?livedrop=5")
        vm.playChannel(chans[8], chans); moving("back in the list"); pb.step(1); moving("a channel with drops starts")
        var stops = 0
        repeat(40) { delay(500); if (pb.ui.error != null) stops++ }
        check(stops == 0, "dropping channel never shows an error")
        get("/_set?livedrop=0")
        moving("dropping channel still plays")

        // The provider's own source begins again while a channel is watched: its clock goes back by a minute, or on by twenty seconds
        for ((how, what) in listOf("wrap=8" to "back", "leap=8" to "on")) {
            get("/_set?wrap=0&leap=0"); get("/_set?$how")
            pb.step(1); moving("a channel whose clock will go $what")
            val before = opened()
            val still = stillest(26)
            check(still < 2_500 && opened() == before && pb.ui.error == null, "a clock that goes $what: the picture stood still for $still ms at most, opened again ${opened() - before} times")
        }
        // The same within the first second or two, before there has been a picture
        for (w in listOf("0.6", "1.3", "2.1")) {
            get("/_set?wrap=0&leap=0"); get("/_set?wrap=$w")
            val t = System.currentTimeMillis(); val before = opened()
            pb.step(1); moving("a channel whose clock goes back after $w s")
            check(System.currentTimeMillis() - t < 9_000 && opened() - before <= 1, "it starts at the first try")
        }
        get("/_set?wrap=0&leap=0")

        vm.versionsOf(films[0]).let { v -> check(v.map { it.called } == listOf("4K", "Normal") && v[1].movie == films[0], "a film that's there in 4K too: ${v.map { it.called }}") }
        listOf("MP4 film", "MKV film", "next film straight away").forEachIndexed { i, name ->
            if (i > 0) vm.closePlayer()
            vm.playMovie(films[i]); moving("$name starts")
        }
        vm.closePlayer(); vm.playMovie(films[1]); moving("MKV film again")
        check(abs(pb.ui.durationMs - 900_000) < 5_000, "film length known (${pb.ui.durationMs})")
        var p = pb.ui.positionMs
        pb.seekBy(30_000); moving("forward 30")
        check(pb.ui.positionMs - p in 29_000..48_000, "forward 30 landed ($p → ${pb.ui.positionMs})")
        p = pb.ui.positionMs
        pb.seekBy(-10_000); moving("back 10")
        check(p - pb.ui.positionMs in 1_500..11_000, "back 10 landed ($p → ${pb.ui.positionMs})")
        p = pb.ui.positionMs
        repeat(4) { pb.seekBy(30_000); delay(200) }
        moving("four quick skips")
        check(pb.ui.positionMs - p in 118_000..142_000, "four quick skips landed ($p → ${pb.ui.positionMs})")
        pb.seekBy(720_000 - pb.ui.positionMs); moving("skip to 80%")
        check(abs(pb.ui.positionMs - 722_000) < 14_000, "skip landed (${pb.ui.positionMs})")
        pb.seekBy(-900_000); moving("skip back to the start")
        check(pb.subtitleTracks.isNotEmpty() && pb.subtitleTracks.none { it.selected }, "subtitles listed and off")
        pb.nextSubtitle(); delay(1_000)
        check(pb.subtitleTracks.any { it.selected }, "subtitles turn on")
        check(until(9_000) { pb.player().currentCues.cues.any { it.text?.contains("Hello") == true } }, "subtitles show")
        pb.nextSubtitle(); delay(500)
        check(pb.subtitleTracks.none { it.selected }, "subtitles turn off")
        get("/_set?drop=3000000")
        pb.seekBy(450_000 - pb.ui.positionMs); moving("film on a connection that keeps dropping")
        stops = 0
        repeat(70) { delay(500); if (pb.ui.error != null) stops++ }
        check(stops == 0, "still no error"); moving("dropping film still plays")
        get("/_set?drop=0")

        val ch = chans[0]
        vm.closePlayer(); vm.openCatchup(ch); vm.ensureCatchup(ch)
        until(20_000) { vm.catchupLists[ch.ref.key] is Load.Ready || vm.catchupLists.values.any { it is Load.Ready } }
        val now = System.currentTimeMillis()
        val prog: Programme? = (vm.catchupFor(ch) as? Load.Ready)?.data?.lastOrNull { it.hasArchive && it.stop < now && it.stop - it.start >= 3_000_000 }
        check(prog != null, "catch-up list")
        if (prog != null) {
            vm.playCatchup(ch, prog); moving("catch-up starts")
            check(pb.ui.durationMs == prog.stop - prog.start, "catch-up length known")
            pb.seekBy(60_000); moving("catch-up forward")
            check(pb.ui.positionMs in 60_000..80_000, "catch-up forward landed (${pb.ui.positionMs})")
            val half = pb.ui.durationMs / 2
            pb.seekBy(half - pb.ui.positionMs); moving("catch-up skip to the middle")
            check(abs(pb.ui.positionMs - half) < 75_000, "catch-up skip landed (${pb.ui.positionMs} of ${pb.ui.durationMs})")
            pb.seekBy(-60_000); moving("catch-up back")
            pb.togglePlay(); delay(1_500); pb.togglePlay(); moving("catch-up pause and play")
        }
        for (i in 1..10) { vm.closePlayer(); vm.playChannel(chans[i % 3], chans); moving("live from closed $i") }

        // Loud and quiet channels equally loud: the tone of these is 1.3 dB louder than it's to be
        vm.setEvenSound(true); moving("it goes on with even volume")
        check(until(20_000) { abs(com.riggyiptv.app.player.EvenSound.factor - 0.86f) < 0.06f }, "it's turned down a little (${com.riggyiptv.app.player.EvenSound.factor})")
        check((pb.player().audioDecoderCounters?.renderedOutputBufferCount ?: 0) > 10, "and has sound"); pb.step(1); moving("the next channel with even volume"); pb.step(-1); moving("and back")
        check(until(3_000) { abs(com.riggyiptv.app.player.EvenSound.factor - 0.86f) < 0.06f }, "it remembers how loud that one is")
        vm.setEvenSound(false); moving("and without it again")

        // Films faster and slower, and what is being played
        vm.closePlayer(); vm.playMovie(films[0]); moving("a film at the usual speed")
        vm.showsDetails = true; pb.nextSpeed(); pb.nextSpeed(); delay(1_500); val at0 = pb.player().currentPosition; val t0 = System.currentTimeMillis(); delay(5_000)
        val quick = (pb.player().currentPosition - at0) / (System.currentTimeMillis() - t0).toFloat(); check(pb.speed == 1.5f && quick in 1.35f..1.65f, "one and a half times as fast ($quick)")
        repeat(3) { pb.nextSpeed(); delay(300) }; check(pb.speed == 1f, "and as usual again"); vm.showsDetails = false; moving("the film at the usual speed again")
        // Words and lips: the picture follows a clock that can be moved
        run {
            val p0 = pb.player().currentPosition; val t1 = System.currentTimeMillis()
            fun ahead() = (pb.player().currentPosition - p0) - (System.currentTimeMillis() - t1)
            delay(1_000); val before = ahead(); vm.moveSound(600, false); delay(2_500); val later = ahead(); vm.moveSound(-900, false); delay(3_000); val sooner = ahead()
            check(later - before in 400..800 && sooner - before in -500..-100, "the sound 600 ms later and then 300 ms sooner than the picture (${later - before}, ${sooner - before})")
            check(vm.soundMoved == -300 && vm.settings.lips == 0, "only for this one"); vm.moveSound(300, false); delay(1_500); check(vm.settings.lipsOf.isEmpty(), "and nothing is left of it"); moving("the film goes on")
        }
        // Several languages: the sound that was chosen counts for the next film too, and subtitles for the same film and the next episode
        run {
            fun film(id: String) = films[0].copy(ref = films[0].ref.copy(id = id, ext = "mkv"), name = "Languages $id")
            fun sound() = pb.audioTracks.firstOrNull { it.selected }?.language
            fun words() = pb.subtitleTracks.firstOrNull { it.selected }
            fun said() = pb.player().currentCues.cues.joinToString { it.text.toString() }
            suspend fun wordsOff() { while (words() != null) { pb.nextSubtitle(); delay(500) } }
            vm.closePlayer(); vm.playMovie(film("901")); moving("a film in two languages"); check(sound() == "en" && words() == null && pb.subtitleTracks.size == 3, "it begins as it's sent (${sound()}, ${pb.subtitleTracks.map { it.label }})")
            pb.nextAudio(); delay(1_200); check(sound() == "el" && vm.settings.soundIn == "el", "in the other one (${sound()})"); moving("in the other one")
            vm.closePlayer(); vm.playMovie(film("902")); moving("the next film"); check(sound() == "el" && words() == null, "it begins in that too, without subtitles (${sound()})")
            repeat(2) { pb.nextSubtitle(); delay(600) }; check(words()?.name == "SDH", "the second subtitles (${words()?.label})"); check(until(5_000) { said().startsWith("[a tone]") }, "they show (${said()})")
            vm.closePlayer(); vm.playMovie(film("901")); moving("another film"); check(words() == null, "that one has none on")
            vm.closePlayer(); vm.playMovie(film("902")); moving("the one with subtitles again"); check(until(5_000) { words()?.name == "SDH" && said().startsWith("[a tone]") }, "they're on again (${words()?.label}, ${said()})"); wordsOff()
            val eps = listOf("951", "952").map { PlayItem(MediaRef(films[0].ref.playlistId, ContentKind.EPISODE, it, ext = "mkv"), "Episode $it", parentId = "${films[0].ref.playlistId}|SERIES|77") }
            pb.open(eps, 0, 0L); moving("an episode"); check(words() == null && sound() == "el", "subtitles off (${sound()})"); repeat(3) { pb.nextSubtitle(); delay(500) }; check(words()?.language == "el", "Greek ones (${words()?.label})")
            pb.step(1); moving("the next episode"); check(until(5_000) { words()?.language == "el" && said().startsWith("Γειά") }, "has them too (${words()?.label}, ${said()})")
            wordsOff(); vm.forgetSound(); check(vm.settings.subtitlesOf.isEmpty() && vm.settings.soundIn.isEmpty(), "and nothing is left of it")
            vm.closePlayer(); vm.playMovie(film("901")); moving("a film as it's sent"); check(sound() == "en", "in its own language (${sound()})")
            vm.closePlayer(); vm.playMovie(films[0]); moving("an ordinary film")
        }
        // It ends, and the page it came from is there again
        pb.seekBy(pb.ui.durationMs - 6_000 - pb.ui.positionMs); check(until(30_000) { !pb.isOpen }, "when a film is over the player closes")

        // The next episode shows itself before it begins
        (vm.series as? Load.Ready)?.data?.series?.firstOrNull()?.let { x ->
            vm.ensureSeasons(x); until(10_000) { vm.seasons[x.ref.key] is Load.Ready }
            val all = (vm.seasons[x.ref.key] as? Load.Ready)?.data.orEmpty(); val eps = all.flatMap { it.episodes }
            vm.playEpisode(x, all, eps[0]); moving("an episode"); check(pb.upNext == null && pb.nextEpisode?.ref?.key == eps[1].ref.key, "nothing about the next one yet")
            pb.seekBy(pb.ui.durationMs - 16_000 - pb.ui.positionMs); moving("near its end"); check(until(6_000) { pb.upNext != null }, "the next one is told of (${pb.upNext} s before)")
            check(until(30_000) { pb.index == 1 }, "and begins by itself"); moving("the next episode"); check(pb.upNext == null, "nothing about the one after it yet")
            pb.seekBy(pb.ui.durationMs - 14_000 - pb.ui.positionMs); moving("near the end of that"); check(until(6_000) { pb.upNext != null }, "told of again"); pb.stay()
            delay(1_500); check(pb.upNext == null && pb.index == 1, "not now, somebody said"); check(until(30_000) { !pb.isOpen }, "so it ends there")
            vm.playEntry(WatchEntry(eps[1].ref, eps[1].title, "${x.name}, S1 E2", x.poster, parentId = x.ref.key)); moving("an episode from Continue watching")
            check(until(20_000) { pb.queue.size == eps.size } && pb.index == 1 && pb.nextEpisode?.ref?.key == eps[2].ref.key, "the others are around it (${pb.queue.size} of ${eps.size})"); moving("and it goes on")
            vm.setAutoplayNext(false); vm.playEpisode(x, all, eps[0]); moving("an episode with the setting off"); pb.seekBy(pb.ui.durationMs - 8_000 - pb.ui.positionMs); delay(3_000); check(pb.upNext == null, "nothing is told"); check(until(30_000) { !pb.isOpen }, "and it ends there too")
            vm.setAutoplayNext(true)
        }

        // What comes next in a series: the episode after the one that's over, and a new one when it comes out
        (vm.series as? Load.Ready)?.data?.series?.firstOrNull()?.let { x ->
            get("/_set?more=0"); vm.clearHistory(); vm.ensureSeasons(x, force = true); until(10_000) { vm.seasons[x.ref.key] is Load.Ready }
            val all = (vm.seasons[x.ref.key] as? Load.Ready)?.data.orEmpty(); val eps = all.flatMap { it.episodes }
            fun first() = vm.goingOn.firstOrNull()?.let { "${it.why} ${it.entry.subtitle}" } ?: "-"
            suspend fun watch(e: com.riggyiptv.app.core.Episode) { vm.playEpisode(x, all, e); moving("episode ${e.season}.${e.number}"); pb.stay(); pb.seekBy((pb.ui.durationMs * 0.965).toLong() - pb.ui.positionMs); delay(2_500); vm.closePlayer() }
            watch(eps[0]); check(until(8_000) { first().startsWith("NEXT") && vm.goingOn[0].entry.ref.key == eps[1].ref.key }, "the next episode is under Continue watching (${first()})")
            vm.goingOn.firstOrNull()?.let { vm.playEntry(it.entry); moving("it plays from there"); check(pb.current?.ref?.key == eps[1].ref.key, "and it's the right one"); vm.closePlayer() }
            watch(eps.last()); check(until(8_000) { vm.nexts[x.ref.key]?.after == eps.last().ref.key } && vm.goingOn.isEmpty(), "after the last one there's nothing (${first()})")
            get("/_set?more=1"); vm.ensureSeries(force = true)
            check(until(40_000) { first().startsWith("NEW") } && vm.goingOn[0].entry.subtitle.endsWith("S2 E${all.last().episodes.size + 1}"), "a new one has come out (${first()})")
            check(vm.repo.loadNexts().containsKey(x.ref.key), "it's kept for the next start"); vm.goingOn.firstOrNull()?.let { vm.setAside(it) }; check(vm.goingOn.isEmpty(), "taken away"); get("/_set?more=0")
        }

        // A guide that's an hour late is moved, recordings and reminders with it
        run {
            val ago = System.currentTimeMillis(); val then = vm.nowNext(ch, ago).first; vm.moveGuide(60)
            check(until(8_000) { vm.nowNext(ch, ago + 3_600_000L).first?.start == (then?.start ?: 0L) + 3_600_000L }, "the guide is an hour later (${then?.title} at ${then?.start})")
            vm.ensureCatchup(ch, force = true); until(10_000) { vm.catchupLists[ch.ref.key] is Load.Ready }
            val moved = (vm.catchupFor(ch) as? Load.Ready)?.data?.lastOrNull { it.hasArchive }; check(moved != null && moved.serverStart.isNotEmpty(), "so are the recordings (${moved?.serverStart})")
            delay(9_000); check(vm.nowNext(ch, ago + 3_600_000L).first?.start == (then?.start ?: 0L) + 3_600_000L, "and so is a new guide"); vm.moveGuide(0); check(until(8_000) { vm.nowNext(ch, ago).first?.start == then?.start }, "and back")
            vm.ensureCatchup(ch, force = true)
        }
        vm.playChannel(chans[1], chans); moving("a channel after all that")

        // The size of the picture, and falling asleep in front of it
        repeat(3) { vm.nextPictureSize(); delay(300) }; moving("the picture in every size")
        check(vm.settings.picture == com.riggyiptv.app.core.PictureSize.WHOLE, "back to the whole picture")
        pb.nextSleep(); val half = pb.sleepAt - android.os.SystemClock.elapsedRealtime(); pb.nextSleep(); val hour = pb.sleepAt - android.os.SystemClock.elapsedRealtime()
        check(half in 1_790_000L..1_800_000L && hour in 3_590_000L..3_600_000L, "half an hour, then an hour"); repeat(3) { pb.nextSleep() }; check(pb.sleepAt == 0L, "and off again")
        pb.sleepIn(61_500L); check(until(5_000) { pb.ui.notice?.startsWith("Turning off") == true }, "it warns a minute before")
        delay(300); vm.touched = android.os.SystemClock.elapsedRealtime(); check(until(2_000) { pb.sleepAt == 0L } && pb.isOpen, "a button keeps it on")
        pb.sleepIn(2_500L); check(until(6_000) { !pb.isOpen }, "it turns itself off")
        vm.closePlayer()

        // Being told when something begins
        val soon = Programme("x", System.currentTimeMillis() + 62_500, System.currentTimeMillis() + 3_600_000, "The Late Match")
        vm.remind(chans[3], soon); check(vm.isReminded(chans[3], soon) && vm.repo.loadReminders().size <= 1, "a reminder is set")
        vm.remind(chans[3], soon); check(!vm.isReminded(chans[3], soon), "and taken back"); vm.remind(chans[3], soon)
        check(until(15_000) { vm.calling != null }, "it's told a minute before it begins")
        val ok = android.view.KeyEvent.KEYCODE_DPAD_CENTER
        vm.answerKey(ok, true); check(vm.calling != null, "a button that was pressed for something else doesn't answer it"); delay(900)
        vm.answerKey(android.view.KeyEvent.KEYCODE_DPAD_RIGHT, true); vm.answerKey(android.view.KeyEvent.KEYCODE_DPAD_LEFT, true); vm.answerKey(ok, true)
        moving("the channel of the reminder"); check(vm.calling == null && vm.reminders.isEmpty() && pb.current?.ref?.same(chans[3].ref) == true && !vm.mini, "it's the right one, and the reminder is over")
        vm.remind(chans[4], soon.copy(start = System.currentTimeMillis() + 60_500)); check(until(8_000) { vm.calling != null }, "told while a channel is on"); delay(900)
        vm.answerKey(android.view.KeyEvent.KEYCODE_BACK, true); check(vm.calling == null && pb.current?.ref?.same(chans[3].ref) == true, "Back leaves everything as it is")
        vm.closePlayer()

        // The Classic box layout
        vm.setLayout(com.riggyiptv.app.core.AppLayout.CLASSIC)
        vm.go(Section.LIVE, focusContent = true); delay(1_500)
        vm.playChannel(chans[2], chans, small = true); moving("classic box: a channel plays beside the list")
        check(vm.mini, "classic box: it stays beside the list")
        vm.playChannel(chans[2], chans, small = true); delay(1_000)
        check(!vm.mini, "classic box: OK again fills the screen"); moving("classic box: full screen")
        vm.back(); delay(1_000)
        check(vm.mini && pb.isOpen, "classic box: Back returns to the list, still playing"); moving("classic box: beside the list again")
        val numbered = chans.first { it.number > 0 && it.ref.key != chans[2].ref.key }
        "${numbered.number}".forEach { vm.typeDigit(it.digitToInt()) }; delay(3_500)
        check(vm.channelNumbered(numbered.number)?.number == numbered.number && pb.current?.ref?.key == vm.channelNumbered(numbered.number)?.ref?.key, "classic box: a typed number changes channel")
        moving("classic box: the typed channel plays")
        // Another app comes in front: the account is free for another device, and coming back it goes on.
        pb.onStop()
        delay(1_500); check(connections() == 0, "leaving the app lets go of the connection")
        pb.onStart(); moving("coming back to the app: the channel goes on")
        vm.closePlayer(); vm.playMovie(films[1]); moving("a film before the app is left")
        pb.seekBy(300_000 - pb.ui.positionMs); moving("a film from five minutes on")
        p = pb.ui.positionMs
        pb.onStop(); delay(1_500)
        check(connections() == 0, "leaving the app during a film lets go too")
        pb.onStart(); moving("coming back to the app: the film goes on")
        check(pb.ui.positionMs - p in -3_000..12_000, "the film goes on where it was ($p → ${pb.ui.positionMs})")
        vm.closePlayer(); vm.setLayout(com.riggyiptv.app.core.AppLayout.MODERN)

        // Looking for something on the pages of films and series
        val wanted = films[2].name
        vm.movieSearch.look(wanted.take(5).uppercase())
        check(until(3_000) { vm.movieSearch.found?.any { it.name == wanted } == true }, "the search box finds a film")
        vm.movieSearch.look("zzqx"); check(until(3_000) { vm.movieSearch.found?.isEmpty() == true }, "the search box finds nothing where nothing is")
        vm.movieSearch.look(""); check(vm.movieSearch.found == null, "an empty search box shows everything")

        // Categories that are hidden
        val whole = vm.channelsIn(AppViewModel.ALL).size; val some = vm.liveShelves!!.groups.take(2); val gone = vm.liveShelves!!.counts.filterKeys { it in some }.values.sum()
        vm.hide(Section.LIVE, some, true)
        check(until(5_000) { vm.channelsIn(AppViewModel.ALL).size == whole - gone && vm.liveShelves?.groups?.none { it in some } == true } && gone > 0, "hidden categories are gone everywhere ($gone of $whole channels)")
        vm.hide(Section.LIVE, vm.liveShelves!!.groups, true); check(until(5_000) { vm.live is Load.Ready && vm.channelsIn(AppViewModel.ALL).isEmpty() }, "all of them can be hidden")
        vm.hide(Section.LIVE, vm.hiddenIn(Section.LIVE), false); check(until(5_000) { vm.channelsIn(AppViewModel.ALL).size == whole }, "and shown again")
        // Only some countries: these categories don't say where they're from, so all of them are "everything else"
        val loved = vm.channelsIn(AppViewModel.ALL).first().also { if (vm.favourites.none { f -> f.ref.key == it.ref.key }) vm.toggleFavourite(it) }
        vm.chooseLands(listOf("GB")); check(until(5_000) { vm.live is Load.Ready && vm.channelsIn(AppViewModel.ALL).isEmpty() && vm.movies is Load.Ready && vm.moviesIn(AppViewModel.ALL).isEmpty() }, "a country this playlist has nothing from")
        check(vm.channelsIn(AppViewModel.FAVOURITES).any { it.ref.key == loved.ref.key } && vm.channelByRef(loved.ref) != null, "favourites stay, wherever they're from")
        vm.chooseLands(listOf("GB", "")); check(until(5_000) { vm.channelsIn(AppViewModel.ALL).size == whole && vm.moviesIn(AppViewModel.ALL).isNotEmpty() }, "with everything else beside it")
        vm.chooseLands(null); check(until(5_000) { vm.channelsIn(AppViewModel.ALL).size == whole } && vm.lands == null, "and all of them again")
        vm.choosePin("4711"); check(!vm.unlocked && !vm.unlock("4712") && !vm.unlocked && vm.unlock("4711") && vm.unlocked, "only the PIN opens what's hidden")
        vm.lockAgain(); repeat(5) { vm.unlock("0000") }; check(!vm.unlock("4711") && vm.pinWait() > 20_000, "after five wrong ones there's a pause"); vm.removePin(); check(vm.pin == null, "the PIN is gone again")

        // What's on tonight on the channels that were watched
        if (com.riggyiptv.app.core.Tonight.span(System.currentTimeMillis()) != null) {
            check(until(20_000) { vm.tonight.isNotEmpty() }, "tonight: ${vm.tonight.joinToString { com.riggyiptv.app.ui.formatClock(it.programme.start, true) + " " + it.programme.title }}")
            vm.tonight.firstOrNull()?.let { e -> vm.remind(e.channel, e.programme); check(vm.isReminded(e.channel, e.programme), "a reminder for the first of them"); vm.remind(e.channel, e.programme) }
        } else note("      tonight is over: ${vm.tonight.size}")

        // Whether it's the internet, the provider or the subscription
        vm.go(Section.SETTINGS); vm.settingsPart = LINE; delay(800); vm.lineCheck.start(vm.getApplication<android.app.Application>())
        check(until(45_000) { vm.lineCheck.step == LineCheck.Step.DONE }, "the check of the connection comes to its end")
        vm.lineCheck.found.let { c ->
            check(c.trouble == null && c.answer != null && c.provider != null && (c.provider ?: 0.0) > 1e6, "the provider answers, and sends: ${c.rows.joinToString { it.detail }}")
            check(c.home != null, "the internet's own speed (${c.home}): ${c.verdict.title}")
        }
        delay(1_500); check(connections() == 0, "the check lets go of the provider's connection")
        vm.go(Section.HOME)

        // What the pages of films and series tell
        vm.ensureMovieInfo(films[0]); check(until(6_000) { vm.about[films[0].ref.key]?.backdrop?.endsWith("backdrop-1.png") == true } && vm.about[films[0].ref.key]?.runtime == "2h 4m", "a film's own picture, and how long it is")
        val more = vm.moreLike(films[0]); check(more.isNotEmpty() && more.none { it.ref.key == films[0].ref.key } && more.all { it.isIn(films[0].group) }, "others like it: ${more.size}")
        (vm.series as? Load.Ready)?.data?.series?.firstOrNull()?.let { x -> vm.ensureSeasons(x); check(until(6_000) { (vm.seasons[x.ref.key] as? Load.Ready)?.data?.size == 2 && vm.about[x.ref.key]?.genres?.size == 2 }, "a series' seasons and what it's about") }

        // A day the provider has recordings of but no names for
        val hours = com.riggyiptv.app.core.Catchup.hours("", now / 86_400_000L * 86_400_000L - 6 * 86_400_000L, 7, now)
        check(hours.size == 24, "a day without names goes by the hour")
        hours.firstOrNull()?.let { vm.playCatchup(ch, it); moving("catch-up by the hour"); check(pb.ui.durationMs == 3_600_000L, "an hour of catch-up is an hour long") }
        vm.closePlayer()

        // The same provider on https
        val tls = Regex(""""tls": (\d+)""").find(get("/_stats"))?.groupValues?.get(1)?.toIntOrNull() ?: 0
        val host = server.substringAfter("://").substringBefore(':')
        suspend fun add(address: String, what: String) {
            val before = vm.playlists.size
            vm.saveXtream(null, what, address, "u", "p", "")
            if (!until(40_000) { vm.playlists.size > before || vm.formError != null } || vm.formError != null) { check(false, "$what: signs in   ${vm.formError}"); return }
            val list = { (vm.live as? Load.Ready<LiveLibrary>)?.data?.channels.orEmpty().filter { it.ref.playlistId == vm.activePlaylist?.id } }
            check(until(30_000) { list().isNotEmpty() }, "$what: lists load, from ${vm.activePlaylist?.source}")
            list().firstOrNull()?.let { vm.playChannel(it, list()); moving("$what: a channel plays"); pb.step(1); moving("$what: the next channel plays"); vm.closePlayer() }
            vm.ensureMovies(); until(20_000) { vm.movies is Load.Ready }
            (vm.movies as? Load.Ready)?.data?.movies?.firstOrNull()?.let { vm.playMovie(it); moving("$what: a film plays"); vm.closePlayer() }
        }
        if (tls == 0) note("      no https here") else {
            add("Https://$host:$tls/", "https typed with a capital")
            check(vm.activePlaylist?.source == "https://$host:$tls", "the address is put right (${vm.activePlaylist?.source})")
            add("http://$host:$tls", "http typed for a server on https")
            add("$host:$tls", "nothing typed before the address")
            get("/_set?move=-1"); add("https://$host:$tls", "https that sends its channels on to http")
            get("/_set?move=1"); add(server, "http that sends its channels on to https"); get("/_set?move=0")
        }
        vm.closePlayer()

        // A playlist is deleted while one of its channels plays and one of its categories is open
        if (vm.playlists.size > 1) vm.activePlaylist?.let { p ->
            until(20_000) { vm.live is Load.Ready }
            val all = (vm.live as? Load.Ready<LiveLibrary>)?.data?.channels.orEmpty()
            vm.playChannel(all[0], all); moving("a channel of the playlist that goes")
            vm.liveGroup = "Nowhere"; vm.movieGroup = "Nowhere"
            vm.deletePlaylist(p)
            check(!pb.isOpen, "deleting a playlist stops its channel")
            check(until(30_000) { vm.live is Load.Ready && vm.activePlaylist?.id != p.id }, "the next playlist opens")
            check(vm.liveGroup == AppViewModel.ALL && vm.channelsIn(vm.liveGroup).isNotEmpty(), "with all its channels")
        }
        vm.liveGroup = "A category that has gone"; vm.updateContent()
        check(until(30_000) { vm.live is Load.Ready && vm.liveGroup == AppViewModel.ALL }, "a category that has gone gives way to all channels")
        until(60_000) { !vm.updating }
        // Favourite channels, as the provider has them until somebody puts them in another order
        run {
            val before = vm.favourites; val some = vm.channelsIn(AppViewModel.ALL).filterNot { com.riggyiptv.app.core.Names.isHeading(it.name) }.take(6)
            vm.clearFavourites()
            for (c in some.reversed()) vm.toggleFavourite(c)
            fun list() = vm.channelsIn(AppViewModel.FAVOURITES).map { it.ref.key }
            check(list() == some.map { it.ref.key }, "favourites in the provider's order")
            val mine = listOf(some[4], some[0], some[5], some[1], some[2], some[3])
            vm.sortFavourites(mine)
            check(list() == mine.map { it.ref.key }, "and in their own")
            vm.toggleFavourite(some[0]); vm.toggleFavourite(some[0])
            check(list() == (mine - some[0] + some[0]).map { it.ref.key }, "a new one comes last")
            vm.clearFavourites(); for (f in before) vm.toggleFavourite(f.ref, f.title, f.image, f.group)
        }
        // Packages made of channels that have a category of their own too, as four kinds of panels tell it
        suspend fun update(): Boolean { delay(300); vm.updateContent(); return until(60_000) { !vm.updating } }
        for ((mode, how) in listOf(1 to "a list of categories", 2 to "a line for each", 3 to "only when asked for", 4 to "nowhere")) {
            get("/_set?vip=$mode")
            update(); until(5_000) { vm.liveShelves != null && vm.movieShelves != null && vm.seriesShelves != null }
            val sport = "VIP| UK: SPORTS"
            val n = vm.channelsIn(sport).size; val all = vm.channelsIn(AppViewModel.ALL).size
            val told = mode < 4
            check((sport in vm.liveShelves?.groups.orEmpty()) == told && (n > 0) == told && n < all, "VIP packages, told by $how: $n of $all channels")
            check(("VIP| NEW FILMS" in vm.movieShelves?.groups.orEmpty()) == told && ("VIP| BOX SETS" in vm.seriesShelves?.groups.orEmpty()) == told, "VIP films and series, told by $how")
            check("VIP| NOTHING IN IT" !in vm.liveShelves?.groups.orEmpty(), "an empty package isn't listed")
        }
        get("/_set?vip=3"); update()
        val first = vm.liveShelves?.tree?.let { t -> if (t.flat) "flat" else t.branches.first().title }
        check(vm.liveShelves?.groups?.firstOrNull()?.startsWith("VIP") == true, "categories come in the provider's order ($first)")

        // The provider is out of reach while everything is fetched anew
        val had = vm.channelsIn(AppViewModel.ALL).size
        get("/_set?down=1")
        check(update() && vm.live is Load.Ready && vm.channelsIn(AppViewModel.ALL).size == had && vm.message?.isError == true, "an update that fails leaves everything as it was: ${vm.message?.text}")
        check((vm.movies as? Load.Ready)?.data?.movies?.isNotEmpty() == true && "VIP| UK: SPORTS" in vm.liveShelves?.groups.orEmpty(), "with its films and packages")
        get("/_set?down=0")
        check(update() && vm.message?.isError == false, "the next update works: ${vm.message?.text}")
        get("/_set?vip=0"); update()
        val busy = Regex(""""refused": (\d+)""").find(get("/_stats"))?.groupValues?.get(1)
        note("      provider said busy $busy times in all")
    }
}
