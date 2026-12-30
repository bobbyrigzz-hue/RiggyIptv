package com.riggyiptv.app.data

import android.content.Context
import android.net.Uri
import com.riggyiptv.app.core.About
import com.riggyiptv.app.core.AppSettings
import com.riggyiptv.app.core.Catchup
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.Codec
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.EpgData
import com.riggyiptv.app.core.EpgMatcher
import com.riggyiptv.app.core.GuideFile
import com.riggyiptv.app.core.GuideWriter
import com.riggyiptv.app.core.Favourite
import com.riggyiptv.app.core.ListReader
import com.riggyiptv.app.core.JsonValue
import com.riggyiptv.app.core.LiveFormat
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.M3uLibrary
import com.riggyiptv.app.core.M3uParser
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.NextUp
import com.riggyiptv.app.core.Playlist
import com.riggyiptv.app.core.PlaylistType
import com.riggyiptv.app.core.Reminder
import com.riggyiptv.app.core.Season
import com.riggyiptv.app.core.Series
import com.riggyiptv.app.core.SeriesLibrary
import com.riggyiptv.app.core.Town
import com.riggyiptv.app.core.Towns
import com.riggyiptv.app.core.NotXtreamException
import com.riggyiptv.app.core.UserFacingException
import com.riggyiptv.app.core.tally
import kotlinx.coroutines.CancellationException
import com.riggyiptv.app.core.VodLibrary
import com.riggyiptv.app.core.WatchEntry
import com.riggyiptv.app.core.Weather
import com.riggyiptv.app.core.jsonOf
import com.riggyiptv.app.core.readGuide
import com.riggyiptv.app.core.XtreamAccount
import com.riggyiptv.app.core.XtreamAuth
import com.riggyiptv.app.core.XtreamParser
import com.riggyiptv.app.core.XtreamUrls
import com.riggyiptv.app.core.orderedGroups
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStreamReader
import java.util.concurrent.ConcurrentHashMap

/** Loads catalogues from providers and keeps the user's saved data in the encrypted store. */
class Repository(private val context: Context) {
    private val store = SecureStore(context)
    private val m3uCache = ConcurrentHashMap<String, M3uLibrary>()
    private val authCache = ConcurrentHashMap<String, XtreamAuth>()

    private val saved = SavedLists(context, store)

    /** Where a list comes from: what was saved last time, the provider, or the provider without anything remembered. */
    enum class Source { SAVED, PROVIDER, FRESH }

    val storageUnlockFailed: Boolean get() = store.unlockFailed

    // ---------- saved data ----------

    private fun <T> readSaved(key: String, default: T, parse: (String) -> T): T =
        store.read(key)?.let { runCatching { parse(it) }.getOrNull() } ?: default

    fun loadPlaylists(): List<Playlist> = readSaved(K_PLAYLISTS, emptyList(), Codec::playlistsFromJson)
    fun loadHistory(): List<WatchEntry> = readSaved(K_HISTORY, emptyList(), Codec::historyFromJson)
    fun loadFavourites(): List<Favourite> = readSaved(K_FAVOURITES, emptyList(), Codec::favouritesFromJson)
    fun loadSettings(): AppSettings = readSaved(K_SETTINGS, AppSettings(), Codec::settingsFromJson)

    fun savePlaylists(items: List<Playlist>) = store.write(K_PLAYLISTS, Codec.playlistsToJson(items))
    fun saveHistory(items: List<WatchEntry>) = store.write(K_HISTORY, Codec.historyToJson(items))
    /** What comes after the episodes that were watched, by series. */
    fun loadNexts(): Map<String, NextUp> = readSaved(K_NEXTS, emptyMap(), Codec::nextsFromJson)
    fun saveNexts(all: Map<String, NextUp>) = store.write(K_NEXTS, Codec.nextsToJson(all))
    fun saveFavourites(items: List<Favourite>) = store.write(K_FAVOURITES, Codec.favouritesToJson(items))
    /** Which categories are hidden, by playlist and section. */
    fun loadHidden(): Map<String, Set<String>> = readSaved(K_HIDDEN, emptyMap()) { t -> JsonValue.parse(t).entries().mapValues { (_, v) -> v.list().mapTo(HashSet()) { it.str() } } }
    fun saveHidden(all: Map<String, Set<String>>) = store.write(K_HIDDEN, JsonValue.Obj(all.mapValues { (_, s) -> JsonValue.Arr(s.map { JsonValue.Str(it) }) }).toJson())
    /** Favourites that came with a playlist from a phone and wait for its lists: their ids, by playlist and kind. */
    fun loadComing(): Map<String, List<String>> = readSaved(K_COMING, emptyMap()) { t -> JsonValue.parse(t).entries().mapValues { (_, v) -> v.list().map { it.str() } } }
    fun saveComing(all: Map<String, List<String>>) = store.write(K_COMING, JsonValue.Obj(all.mapValues { (_, s) -> JsonValue.Arr(s.map { JsonValue.Str(it) }) }).toJson())
    fun loadPin(): String? = store.read(K_PIN)?.takeIf { it.contains(':') }
    fun savePin(sealed: String?) = store.write(K_PIN, sealed.orEmpty())
    fun loadReminders(): List<Reminder> = readSaved(K_REMINDERS, emptyList(), Codec::remindersFromJson)
    fun saveReminders(items: List<Reminder>) = store.write(K_REMINDERS, Codec.remindersToJson(items))
    fun loadSearches(): List<String> = readSaved(K_SEARCHES, emptyList()) { t -> JsonValue.parse(t).list().map { it.str() }.filter { it.isNotBlank() } }
    fun saveSearches(items: List<String>) = store.write(K_SEARCHES, JsonValue.Arr(items.map { JsonValue.Str(it) }).toJson())
    /** The newest version that was heard of, when that was, and the last one that was told of. */
    fun loadNewest(): Triple<Newest.Version, Long, Int>? = store.read(K_NEWEST)?.let { t ->
        runCatching { val o = JsonValue.parse(t); Triple(Newest.Version(o["name"].str(), o["build"].int()), o["at"].long(), o["told"].int()) }.getOrNull()
    }
    fun saveNewest(v: Newest.Version, at: Long, told: Int) = store.write(K_NEWEST, jsonOf("name" to v.name, "build" to v.build, "at" to at, "told" to told).toJson())
    fun saveSettings(s: AppSettings) = store.write(K_SETTINGS, Codec.settingsToJson(s))

    /** The last forecast, so that opening the app again soon doesn't ask for another. */
    fun loadWeather(): Triple<Town, Long, Weather>? = store.read(K_WEATHER)?.let { text ->
        runCatching {
            val o = JsonValue.parse(text)
            Triple(Town.load(o["town"].str())!!, o["at"].long(), Weather.parse(o["forecast"])!!)
        }.getOrNull()
    }
    fun saveWeather(t: Town, at: Long, w: Weather) = store.write(K_WEATHER, jsonOf("town" to t.saved(), "at" to at, "forecast" to w.toJson()).toJson())

    fun towns(): Map<String, List<Town>> = context.assets.open("places/towns.txt").bufferedReader().use { Towns.read(it) }
    /** Until one is chosen: the town the device's time zone is named after, or its country's largest. */
    fun likelyTown(): Town? =
        context.assets.open("places/zones.txt").bufferedReader().use { Towns.forZone(java.util.TimeZone.getDefault().id, it) }
            ?: towns()[java.util.Locale.getDefault().country]?.firstOrNull()

    /** This TV's phone-pairing identity and the relay position already read. Created on first use. */
    fun loadOrCreatePairing(): Pair<com.riggyiptv.app.core.PairingIdentity, String> {
        store.read(K_PAIRING)?.let { com.riggyiptv.app.core.Pairing.identityFromJson(it) }?.let { return it }
        val fresh = com.riggyiptv.app.core.Pairing.generate()
        savePairing(fresh, "")
        return fresh to ""
    }

    fun savePairing(id: com.riggyiptv.app.core.PairingIdentity, since: String) =
        store.write(K_PAIRING, com.riggyiptv.app.core.Pairing.identityToJson(id, since))

    fun eraseEverything() {
        store.clearAll()
        saved.deleteAll()
        guides.deleteRecursively()
        playlistDir().deleteRecursively()
        m3uCache.clear(); authCache.clear()
    }

    // ---------- adding playlists ----------

    /**
     * Logs in to an Xtream server at the first of [XtreamUrls.candidates] that answers like one. Returns the working
     * server address and the account details.
     */
    suspend fun verifyXtream(server: String, username: String, password: String): Pair<String, XtreamAuth> = withContext(Quiet.io()) {
        if (server.isBlank()) throw UserFacingException("Enter the server address from your provider.")
        val typed = XtreamUrls.hasScheme(XtreamUrls.normalizeServer(server))
        var problem: Throwable? = null
        for (candidate in XtreamUrls.candidates(server)) {
            try {
                val account = XtreamAccount(candidate, username, password)
                val auth = XtreamParser.parseAuth(JsonValue.parse(Http.text(account.apiUrl())))
                return@withContext account.base to auth
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // The provider itself said no: another kind of address won't change that.
                if (e is UserFacingException && e !is NotXtreamException) throw e
                // What went wrong at the address that was typed says more than what went wrong at a guess.
                if (problem == null || !typed) problem = e
                if (typed && (e is java.net.UnknownHostException || e is java.net.SocketTimeoutException)) break
            }
        }
        throw problem ?: UserFacingException("Couldn't connect to the server.")
    }

    suspend fun fetchM3u(playlistId: String, url: String): M3uLibrary = withContext(Quiet.io()) {
        val copy = saved.Copy(playlistId, "m3u")
        try {
            val lib = Http.stream(url, readTimeoutMs = 60_000) { input ->
                M3uParser.library(playlistId, InputStreamReader(SavedLists.Tee(input, copy), Charsets.UTF_8).buffered(64 * 1024).lineSequence())
            }
            if (lib.isEmpty) throw UserFacingException("No channels or videos were found at that address. Check that it's an M3U playlist link.")
            copy.keep()
            lib.also { m3uCache[playlistId] = it }
        } finally { copy.drop() }
    }

    /** Copies a picked M3U file into private app storage so it keeps working if the original is moved. */
    suspend fun importM3uFile(playlistId: String, uri: Uri): M3uLibrary = withContext(Quiet.io()) {
        val target = File(playlistDir(), "$playlistId.m3u")
        val input = context.contentResolver.openInputStream(uri) ?: throw UserFacingException("The selected file couldn't be opened.")
        input.use { src -> target.outputStream().use { src.copyTo(it) } }
        val lib = parseLocal(playlistId, target)
        if (lib.isEmpty) {
            target.delete()
            throw UserFacingException("That file doesn't contain any M3U entries.")
        }
        lib
    }

    private fun parseLocal(playlistId: String, file: File): M3uLibrary {
        if (!file.exists()) throw UserFacingException("This playlist's file is missing. Delete the playlist and import the file again.")
        return file.bufferedReader(Charsets.UTF_8).use { M3uParser.library(playlistId, it.lineSequence()) }.also { m3uCache[playlistId] = it }
    }

    fun deletePlaylistData(p: Playlist) {
        File(playlistDir(), "${p.id}.m3u").delete()
        invalidate(p.id)
    }

    fun invalidate(playlistId: String, keepSaved: Boolean = false) {
        m3uCache.remove(playlistId)
        authCache.remove(playlistId)
        if (!keepSaved) { saved.delete(playlistId); File(guides, "$playlistId.guide").delete() }
    }

    /** Lists that were still arriving when the app was closed are of no use, and can be very large. */
    fun tidyUp() {
        val old = System.currentTimeMillis() - 10 * 60_000L
        for (dir in listOf(guides, File(context.cacheDir, "catalogue"))) dir.listFiles()?.forEach { if (it.name.endsWith(".part") && it.lastModified() < old) it.delete() }
    }

    /** How old the saved list is, in milliseconds; null when nothing is saved. */
    fun savedAge(p: Playlist, kind: ContentKind): Long? = when (p.type) {
        PlaylistType.M3U_FILE -> 0L
        PlaylistType.M3U_URL -> saved.age(p.id, "m3u")
        PlaylistType.XTREAM -> saved.age(p.id, when (kind) { ContentKind.MOVIE -> "get_vod_streams"; ContentKind.SERIES -> "get_series"; else -> "get_live_streams" })
    }

    /** Everything is there to open without waiting for the provider. */
    fun hasSaved(p: Playlist) = listOf(ContentKind.LIVE, ContentKind.MOVIE, ContentKind.SERIES).all { savedAge(p, it) != null }

    private fun nothingSaved(): Nothing = throw java.io.FileNotFoundException("nothing saved")

    private fun playlistDir() = File(context.filesDir, "playlists").apply { mkdirs() }

    // ---------- catalogues ----------

    private suspend fun m3u(p: Playlist, from: Source = Source.PROVIDER): M3uLibrary {
        if (from != Source.FRESH) m3uCache[p.id]?.let { return it }
        return when {
            p.type == PlaylistType.M3U_FILE -> withContext(Quiet.io()) { parseLocal(p.id, File(playlistDir(), p.source)) }
            from == Source.SAVED -> withContext(Quiet.io()) {
                (saved.open(p.id, "m3u") ?: nothingSaved()).bufferedReader(Charsets.UTF_8).use { M3uParser.library(p.id, it.lineSequence()) }.also { m3uCache[p.id] = it }
            }
            else -> fetchM3u(p.id, p.source)
        }
    }

    private fun account(p: Playlist) = XtreamAccount(p.source, p.username, p.password)

    /** A small reply from the provider, or its saved copy. Only good replies are kept. */
    private fun <T> reply(p: Playlist, name: String, url: String, from: Source, parse: (JsonValue) -> T): T {
        if (from == Source.SAVED) return parse(JsonValue.parse((saved.open(p.id, name) ?: nothingSaved()).bufferedReader(Charsets.UTF_8).use { it.readText() }))
        val text = Http.text(url)
        val value = parse(JsonValue.parse(text))
        val bytes = text.toByteArray(Charsets.UTF_8)
        saved.Copy(p.id, name).apply { write(bytes, 0, bytes.size); keep() }
        return value
    }

    private suspend fun auth(p: Playlist, from: Source = Source.PROVIDER): XtreamAuth {
        if (from != Source.FRESH) authCache[p.id]?.let { return it }
        return withContext(Quiet.io()) { reply(p, "auth", account(p).apiUrl(), from, XtreamParser::parseAuth).also { authCache[p.id] = it } }
    }

    suspend fun renewAuth(p: Playlist) { if (p.type == PlaylistType.XTREAM) auth(p, Source.FRESH) }

    fun cachedAuth(playlistId: String): XtreamAuth? = authCache[playlistId]

    /** Streams a JSON array endpoint item by item. A non-array reply (error object, empty) yields nothing. */
    private suspend fun <T> streamList(p: Playlist, action: String, from: Source, map: (JsonValue) -> T?): List<T> = withContext(Quiet.io()) {
        val out = ArrayList<T>()
        val ctx = currentCoroutineContext()
        fun read(input: java.io.InputStream) = ListReader(input, XtreamParser.LISTED).read { item ->
            if (!ctx.isActive) throw java.util.concurrent.CancellationException()
            map(item)?.let { out += it }
        }
        if (from == Source.SAVED) {
            (saved.open(p.id, action) ?: nothingSaved()).use { read(it) }
        } else {
            val copy = saved.Copy(p.id, action)
            try {
                Http.stream(account(p).apiUrl(action), readTimeoutMs = 90_000) { read(SavedLists.Tee(it, copy)) }
                // An error message instead of a list must not replace a good copy.
                if (out.isNotEmpty() || saved.age(p.id, action) == null) copy.keep()
            } finally { copy.drop() }
        }
        out
    }

    /** The categories; the ones it had before, when the provider doesn't give any this time. */
    private suspend fun categories(p: Playlist, action: String, from: Source): Map<String, String> = withContext(Quiet.io()) {
        fun some(v: JsonValue) = XtreamParser.parseCategories(v).also { if (it.isEmpty()) throw java.io.IOException("no categories") }
        runCatching { reply(p, action, account(p).apiUrl(action), from, ::some) }
            .recoverCatching { reply(p, action, "", Source.SAVED, ::some) }.getOrDefault(emptyMap())
    }

    /**
     * What's in the categories that came back empty. Some panels name one category for a channel and no more, so a package
     * made of channels from elsewhere seems to have nothing in it until it's asked for by itself. A handful are asked for,
     * the VIP ones first, and only for a few seconds. [used] are the categories that have something, [all] is how much there is.
     */
    private suspend fun <T> left(p: Playlist, action: String, from: Source, cats: Map<String, String>, used: Set<String>, all: Int, map: (JsonValue, String) -> T?): List<T> = withContext(Quiet.io()) {
        val name = "$action.left"
        fun read(id: String, list: List<JsonValue>) = cats[id]?.let { c -> list.mapNotNull { map(it, c) } }.orEmpty()
        if (from == Source.SAVED) {
            val text = saved.open(p.id, name)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: return@withContext emptyList()
            return@withContext (JsonValue.parse(text) as? JsonValue.Obj)?.fields.orEmpty().flatMap { (id, l) -> read(id, l.list()) }
        }
        val out = ArrayList<T>()
        val kept = StringBuilder("{")
        val empty = cats.entries.filter { it.value !in used }.sortedBy { if (Names.isVip(it.value)) 0 else 1 }.take(60)
        val until = android.os.SystemClock.elapsedRealtime() + if (empty.firstOrNull()?.let { Names.isVip(it.value) } == true) 12_000L else 5_000L
        var failed = 0
        val ctx = currentCoroutineContext()
        for ((id, _) in empty) {
            if (!ctx.isActive || android.os.SystemClock.elapsedRealtime() > until || failed > 1) break
            val got = runCatching {
                val text = Http.text(account(p).apiUrl(action, "&category_id=$id"), most = 4_000_000)
                val v = JsonValue.parse(text)
                text to if (v is JsonValue.Obj && v.fields.keys.any { it.toIntOrNull() == null }) throw java.io.IOException("no list") else v.list()
            }.onFailure { failed++ }.getOrNull() ?: continue
            if (XtreamParser.isEverything(got.second.size, all)) { out.clear(); kept.setLength(1); break }
            if (got.second.isEmpty()) continue
            out += read(id, got.second)
            if (kept.length > 1) kept.append(',')
            kept.append(JsonValue.Str(id).toJson()).append(':').append(got.first)
        }
        val bytes = kept.append('}').toString().toByteArray(Charsets.UTF_8)
        saved.Copy(p.id, name).apply { write(bytes, 0, bytes.size); keep() }
        out
    }

    suspend fun live(p: Playlist, format: LiveFormat, from: Source = Source.PROVIDER): LiveLibrary = when (p.type) {
        PlaylistType.XTREAM -> {
            val a = auth(p, from)
            val ext = XtreamUrls.chooseLiveExt(format, a.allowedFormats)
            val cats = categories(p, "get_live_categories", from)
            val action = "get_live_streams"
            var channels = XtreamParser.onceLive(streamList(p, action, from) { XtreamParser.parseLive(it, p.id, cats, ext) })
            val more = left(p, action, from, cats, tally(channels, { it.group }, { it.also }).keys, channels.size) { v, c -> XtreamParser.parseLive(v, p.id, emptyMap(), ext)?.copy(group = c) }
            if (more.isNotEmpty()) channels = XtreamParser.onceLive(channels + more)
            LiveLibrary(channels, XtreamParser.filled(cats, tally(channels, { it.group }, { it.also }), channels.asSequence().map { it.group }))
        }
        else -> m3u(p, from).live
    }

    suspend fun movies(p: Playlist, from: Source = Source.PROVIDER): VodLibrary = when (p.type) {
        PlaylistType.XTREAM -> {
            auth(p, from)
            val cats = categories(p, "get_vod_categories", from)
            val action = "get_vod_streams"
            var items = XtreamParser.onceMovies(streamList(p, action, from) { XtreamParser.parseMovie(it, p.id, cats) })
            val more = left(p, action, from, cats, tally(items, { it.group }, { it.also }).keys, items.size) { v, c -> XtreamParser.parseMovie(v, p.id, emptyMap())?.copy(group = c) }
            if (more.isNotEmpty()) items = XtreamParser.onceMovies(items + more)
            VodLibrary(items, XtreamParser.filled(cats, tally(items, { it.group }, { it.also }), items.asSequence().map { it.group }))
        }
        else -> m3u(p, from).movies
    }

    suspend fun series(p: Playlist, from: Source = Source.PROVIDER): SeriesLibrary = when (p.type) {
        PlaylistType.XTREAM -> {
            auth(p, from)
            val cats = categories(p, "get_series_categories", from)
            val action = "get_series"
            var items = XtreamParser.onceSeries(streamList(p, action, from) { XtreamParser.parseSeries(it, p.id, cats) })
            val more = left(p, action, from, cats, tally(items, { it.group }, { it.also }).keys, items.size) { v, c -> XtreamParser.parseSeries(v, p.id, emptyMap())?.copy(group = c) }
            if (more.isNotEmpty()) items = XtreamParser.onceSeries(items + more)
            SeriesLibrary(items, XtreamParser.filled(cats, tally(items, { it.group }, { it.also }), items.asSequence().map { it.group }))
        }
        else -> m3u(p, from).series
    }

    /** A series' episodes, and what it is about: the list of all series goes without that, because it's read one at a time. */
    suspend fun seasons(p: Playlist, s: Series): Pair<List<Season>, About> = when (p.type) {
        PlaylistType.XTREAM -> withContext(Quiet.io()) {
            val json = JsonValue.parse(Http.text(account(p).apiUrl("get_series_info", "&series_id=${s.ref.id}")))
            XtreamParser.parseSeriesInfo(json, p.id).map { x -> x.copy(episodes = x.episodes.distinctBy { it.ref.key }) } to About.of(json["info"])
        }
        else -> m3u(p).seasons[s.ref.id].orEmpty() to About()
    }

    /** What a film is about, who is in it and how long it is, and a poster if it had none. */
    suspend fun movieDetails(p: Playlist, m: Movie): Pair<Movie, About> {
        if (p.type != PlaylistType.XTREAM) return m to About()
        return withContext(Quiet.io()) {
            runCatching {
                val info = JsonValue.parse(Http.text(account(p).apiUrl("get_vod_info", "&vod_id=${m.ref.id}")))["info"]
                val about = About.of(info)
                m.copy(plot = about.plot.ifBlank { m.plot }, year = m.year.ifBlank { about.year }, poster = m.poster.ifBlank { info["movie_image"].str().ifBlank { info["cover_big"].str() } }) to about
            }.getOrDefault(m to About())
        }
    }

    fun epgUrlFor(p: Playlist): String = p.epgUrl.ifBlank {
        when (p.type) {
            PlaylistType.XTREAM -> account(p).xmltvUrl()
            else -> m3uCache[p.id]?.epgUrl?.ifBlank { null } ?: p.advertisedEpgUrl
        }
    }

    private val guides = File(context.cacheDir, "guide")
    private fun guideFile(p: Playlist) = File(guides, "${p.id}.guide")
    /** Another address means another guide. */
    private fun guideKey(p: Playlist) = "${p.type}|${p.source}|${p.epgUrl.ifBlank { p.advertisedEpgUrl }}".hashCode()

    /** The guide as it was last received and how old it is, as long as it says what is on now. */
    suspend fun savedGuide(p: Playlist): Pair<EpgData, Long>? = withContext(Quiet.io()) {
        val now = System.currentTimeMillis()
        val g = GuideFile.open(guideFile(p), p.guideShift * 60_000L)?.takeIf { it.key == guideKey(p) && it.until > now + 2 * 3600_000L } ?: return@withContext null
        // From the future: the clock was wrong then, or is now.
        g.toData() to (now - g.madeAt).let { if (it < 0) Long.MAX_VALUE else it }
    }

    suspend fun epg(p: Playlist, channels: List<Channel>): EpgData = withContext(Quiet.io()) {
        val url = epgUrlFor(p)
        if (url.isBlank()) throw UserFacingException("No TV guide address is set for this playlist. Add an XMLTV address in Playlists.")
        val ctx = currentCoroutineContext()
        // M3U catch-up programmes come from the guide, so keep past days for those playlists.
        val catchupDays = if (p.type == PlaylistType.XTREAM) 0 else channels.maxOfOrNull { it.catchupDays }?.coerceAtMost(14) ?: 0
        val keepBefore = if (catchupDays > 0) catchupDays * Catchup.DAY_MS else 3 * 3600_000L
        guides.mkdirs()
        val writer = GuideWriter(File(guides, "${p.id}.${System.nanoTime()}.part"))
        try {
            val now = System.currentTimeMillis()
            val left = Http.stream(url, readTimeoutMs = 120_000) { input ->
                readGuide(input, now - p.guideShift * 60_000L, keepBefore, writer, { ctx.isActive }, EpgMatcher.wantedPredicate(channels))
            }
            writer.finish(now, guideKey(p), left)
            val file = guideFile(p)
            if (!writer.file.renameTo(file)) throw java.io.IOException("The guide couldn't be saved.")
            (GuideFile.open(file, p.guideShift * 60_000L) ?: throw java.io.IOException("The guide couldn't be opened.")).toData()
        } finally { writer.drop() }
    }

    /** The provider's past programme list for one Xtream channel, with recording flags. */
    suspend fun catchupListings(p: Playlist, ch: Channel): List<Programme> = withContext(Quiet.io()) {
        auth(p)
        val json = JsonValue.parse(Http.text(account(p).apiUrl("get_simple_data_table", "&stream_id=${ch.ref.id}")))
        XtreamParser.parseEpgTable(json, ch.epgId.ifBlank { ch.ref.id }).map { it.moved(p.guideShift) }
    }

    fun serverTimezone(p: Playlist): String = authCache[p.id]?.serverTimezone.orEmpty()

    /**
     * All addresses worth trying for [ref], best first. Channels come as TS and as HLS. Catch-up differs between Xtream panels, so it
     * returns the common variants (TS / HLS, both start-time conventions, timeshift.php); the player
     * moves on to the next one if a variant fails.
     */
    fun streamUrls(p: Playlist, ref: MediaRef, format: LiveFormat): List<String> {
        if (ref.kind != ContentKind.CATCHUP || ref.directUrl.isNotBlank() || p.type != PlaylistType.XTREAM) {
            val first = streamUrl(p, ref, format)
            // A provider that says it has both kinds may only have one of them for a channel.
            if (ref.kind == ContentKind.LIVE && ref.directUrl.isBlank() && p.type == PlaylistType.XTREAM && format == LiveFormat.AUTO) {
                val other = if (first.endsWith(".m3u8")) "ts" else "m3u8"
                val known = authCache[p.id]?.allowedFormats.orEmpty()
                if (known.isEmpty() || known.any { it.equals(other, true) }) return listOf(first, account(p).liveUrl(ref.id, other))
            }
            return listOf(first)
        }
        // id = "<stream id>|<start from provider list>|<minutes>[|<start computed in provider time zone>]"
        val parts = ref.id.split('|')
        if (parts.size < 3) throw UserFacingException("This catch-up programme can't be played.")
        val id = parts[0]
        val minutes = parts[2].toIntOrNull() ?: 60
        val starts = listOfNotNull(parts[1].ifBlank { null }, parts.getOrNull(3)?.ifBlank { null }).distinct()
        val a = account(p)
        val preferred = XtreamUrls.chooseLiveExt(format, authCache[p.id]?.allowedFormats.orEmpty())
        val exts = listOf(preferred, if (preferred == "ts") "m3u8" else "ts")
        val urls = ArrayList<String>()
        for (ext in exts) for (start in starts) urls += a.timeshiftUrl(id, start, minutes, ext)
        for (start in starts) urls += a.timeshiftPhpUrl(id, start, minutes)
        return urls.distinct()
    }

    /** Builds the playable URL for a reference. Xtream URLs are rebuilt from the saved credentials every time. */
    fun streamUrl(p: Playlist, ref: MediaRef, format: LiveFormat): String {
        if (ref.directUrl.isNotBlank()) return ref.directUrl
        if (p.type != PlaylistType.XTREAM) throw UserFacingException("This item is no longer in the playlist. Update the content in Settings and try again.")
        val a = account(p)
        return when (ref.kind) {
            ContentKind.LIVE -> {
                val known = authCache[p.id]
                val ext = when {
                    known != null -> XtreamUrls.chooseLiveExt(format, known.allowedFormats)
                    format == LiveFormat.AUTO && ref.ext.isNotBlank() -> ref.ext
                    else -> XtreamUrls.chooseLiveExt(format, emptyList())
                }
                a.liveUrl(ref.id, ext)
            }
            ContentKind.MOVIE -> a.movieUrl(ref.id, ref.ext)
            ContentKind.EPISODE -> a.episodeUrl(ref.id, ref.ext)
            ContentKind.SERIES -> throw UserFacingException("Choose an episode to play.")
            ContentKind.CATCHUP -> {
                // id = "<stream id>|<start yyyy-MM-dd:HH-mm in provider time>|<minutes>"
                val parts = ref.id.split('|')
                if (parts.size < 3) throw UserFacingException("This catch-up programme can't be played.")
                a.timeshiftUrl(parts[0], parts[1], parts[2].toIntOrNull() ?: 60, ref.ext.ifBlank { "ts" })
            }
        }
    }

    companion object {
        private const val K_PLAYLISTS = "playlists"
        private const val K_HISTORY = "history"
        private const val K_NEXTS = "nexts"
        private const val K_FAVOURITES = "favourites"
        private const val K_SETTINGS = "settings"
        private const val K_PAIRING = "pairing"
        private const val K_WEATHER = "weather"
        private const val K_SEARCHES = "searches"
        private const val K_REMINDERS = "reminders"
        private const val K_PIN = "pin"
        private const val K_NEWEST = "newest"
        private const val K_HIDDEN = "hidden"
        private const val K_COMING = "coming"
    }
}
