package com.riggyiptv.app.data

import android.content.Context
import android.net.Uri
import com.riggyiptv.app.core.AppSettings
import com.riggyiptv.app.core.Catchup
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.Codec
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.EpgData
import com.riggyiptv.app.core.EpgMatcher
import com.riggyiptv.app.core.Favourite
import com.riggyiptv.app.core.JsonParser
import com.riggyiptv.app.core.JsonValue
import com.riggyiptv.app.core.LiveFormat
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.M3uLibrary
import com.riggyiptv.app.core.M3uParser
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Playlist
import com.riggyiptv.app.core.PlaylistType
import com.riggyiptv.app.core.Season
import com.riggyiptv.app.core.Series
import com.riggyiptv.app.core.SeriesLibrary
import com.riggyiptv.app.core.UserFacingException
import com.riggyiptv.app.core.VodLibrary
import com.riggyiptv.app.core.WatchEntry
import com.riggyiptv.app.core.XmltvParser
import com.riggyiptv.app.core.XtreamAccount
import com.riggyiptv.app.core.XtreamAuth
import com.riggyiptv.app.core.XtreamParser
import com.riggyiptv.app.core.XtreamUrls
import com.riggyiptv.app.core.orderedGroups
import kotlinx.coroutines.Dispatchers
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
    fun saveFavourites(items: List<Favourite>) = store.write(K_FAVOURITES, Codec.favouritesToJson(items))
    fun saveSettings(s: AppSettings) = store.write(K_SETTINGS, Codec.settingsToJson(s))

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
        playlistDir().deleteRecursively()
        m3uCache.clear(); authCache.clear()
    }

    // ---------- adding playlists ----------

    /**
     * Logs in to an Xtream server. If the address has no http/https prefix, HTTPS is tried first and
     * plain HTTP only if HTTPS fails. Returns the working server address and the account details.
     */
    suspend fun verifyXtream(server: String, username: String, password: String): Pair<String, XtreamAuth> = withContext(Dispatchers.IO) {
        val trimmed = server.trim()
        if (trimmed.isEmpty()) throw UserFacingException("Enter the server address from your provider.")
        val candidates = if (XtreamUrls.hasScheme(trimmed)) listOf(trimmed) else listOf("https://$trimmed", "http://$trimmed")
        var last: Throwable? = null
        for (candidate in candidates) {
            try {
                val account = XtreamAccount(candidate, username, password)
                val auth = XtreamParser.parseAuth(JsonValue.parse(Http.text(account.apiUrl())))
                return@withContext account.base to auth
            } catch (e: UserFacingException) {
                throw e // the server answered; trying another scheme won't help
            } catch (e: Exception) {
                last = e
            }
        }
        throw last ?: UserFacingException("Couldn't connect to the server.")
    }

    suspend fun fetchM3u(playlistId: String, url: String): M3uLibrary = withContext(Dispatchers.IO) {
        val result = Http.stream(url, readTimeoutMs = 60_000) { input ->
            M3uParser.parse(InputStreamReader(input, Charsets.UTF_8).buffered(64 * 1024).lineSequence())
        }
        if (result.entries.isEmpty()) throw UserFacingException("No channels or videos were found at that address. Check that it's an M3U playlist link.")
        M3uParser.toLibrary(playlistId, result).also { m3uCache[playlistId] = it }
    }

    /** Copies a picked M3U file into private app storage so it keeps working if the original is moved. */
    suspend fun importM3uFile(playlistId: String, uri: Uri): M3uLibrary = withContext(Dispatchers.IO) {
        val target = File(playlistDir(), "$playlistId.m3u")
        val input = context.contentResolver.openInputStream(uri) ?: throw UserFacingException("The selected file couldn't be opened.")
        input.use { src -> target.outputStream().use { src.copyTo(it) } }
        val lib = parseLocal(playlistId, target)
        if (lib.live.channels.isEmpty() && lib.movies.movies.isEmpty() && lib.series.series.isEmpty()) {
            target.delete()
            throw UserFacingException("That file doesn't contain any M3U entries.")
        }
        lib
    }

    private fun parseLocal(playlistId: String, file: File): M3uLibrary {
        if (!file.exists()) throw UserFacingException("This playlist's file is missing. Delete the playlist and import the file again.")
        val result = file.bufferedReader(Charsets.UTF_8).use { M3uParser.parse(it.lineSequence()) }
        return M3uParser.toLibrary(playlistId, result).also { m3uCache[playlistId] = it }
    }

    fun deletePlaylistData(p: Playlist) {
        File(playlistDir(), "${p.id}.m3u").delete()
        invalidate(p.id)
    }

    fun invalidate(playlistId: String) {
        m3uCache.remove(playlistId)
        authCache.remove(playlistId)
    }

    private fun playlistDir() = File(context.filesDir, "playlists").apply { mkdirs() }

    // ---------- catalogues ----------

    private suspend fun m3u(p: Playlist): M3uLibrary = m3uCache[p.id] ?: when (p.type) {
        PlaylistType.M3U_FILE -> withContext(Dispatchers.IO) { parseLocal(p.id, File(playlistDir(), p.source)) }
        else -> fetchM3u(p.id, p.source)
    }

    private fun account(p: Playlist) = XtreamAccount(p.source, p.username, p.password)

    private suspend fun auth(p: Playlist): XtreamAuth = authCache[p.id] ?: withContext(Dispatchers.IO) {
        XtreamParser.parseAuth(JsonValue.parse(Http.text(account(p).apiUrl()))).also { authCache[p.id] = it }
    }

    fun cachedAuth(playlistId: String): XtreamAuth? = authCache[playlistId]

    /** Streams a JSON array endpoint item by item. A non-array reply (error object, empty) yields nothing. */
    private suspend fun <T> streamList(url: String, map: (JsonValue) -> T?): List<T> = withContext(Dispatchers.IO) {
        val out = ArrayList<T>()
        val ctx = currentCoroutineContext()
        Http.stream(url, readTimeoutMs = 90_000) { input ->
            JsonParser(InputStreamReader(input, Charsets.UTF_8)).streamArray { item ->
                if (!ctx.isActive) throw java.util.concurrent.CancellationException()
                map(item)?.let { out += it }
            }
        }
        out
    }

    private suspend fun categories(p: Playlist, action: String): Map<String, String> = withContext(Dispatchers.IO) {
        runCatching { XtreamParser.parseCategories(JsonValue.parse(Http.text(account(p).apiUrl(action)))) }.getOrDefault(emptyMap())
    }

    suspend fun live(p: Playlist, format: LiveFormat): LiveLibrary = when (p.type) {
        PlaylistType.XTREAM -> {
            val a = auth(p)
            val ext = XtreamUrls.chooseLiveExt(format, a.allowedFormats)
            val cats = categories(p, "get_live_categories")
            val channels = streamList(account(p).apiUrl("get_live_streams")) { XtreamParser.parseLive(it, p.id, cats, ext) }
                .distinctBy { it.ref.key }
            LiveLibrary(channels, orderedGroups(channels.asSequence().map { it.group }))
        }
        else -> m3u(p).live
    }

    suspend fun movies(p: Playlist): VodLibrary = when (p.type) {
        PlaylistType.XTREAM -> {
            auth(p)
            val cats = categories(p, "get_vod_categories")
            val items = streamList(account(p).apiUrl("get_vod_streams")) { XtreamParser.parseMovie(it, p.id, cats) }
                .distinctBy { it.ref.key }
            VodLibrary(items, orderedGroups(items.asSequence().map { it.group }))
        }
        else -> m3u(p).movies
    }

    suspend fun series(p: Playlist): SeriesLibrary = when (p.type) {
        PlaylistType.XTREAM -> {
            auth(p)
            val cats = categories(p, "get_series_categories")
            val items = streamList(account(p).apiUrl("get_series")) { XtreamParser.parseSeries(it, p.id, cats) }
                .distinctBy { it.ref.key }
            SeriesLibrary(items, orderedGroups(items.asSequence().map { it.group }))
        }
        else -> m3u(p).series
    }

    suspend fun seasons(p: Playlist, s: Series): List<Season> = when (p.type) {
        PlaylistType.XTREAM -> withContext(Dispatchers.IO) {
            val json = JsonValue.parse(Http.text(account(p).apiUrl("get_series_info", "&series_id=${s.ref.id}")))
            XtreamParser.parseSeriesInfo(json, p.id).map { s -> s.copy(episodes = s.episodes.distinctBy { it.ref.key }) }
        }
        else -> m3u(p).seasons[s.ref.id].orEmpty()
    }

    /** Latest movie details (plot, rating) for Xtream; returns the input if the provider has none. */
    suspend fun movieDetails(p: Playlist, m: Movie): Movie {
        if (p.type != PlaylistType.XTREAM) return m
        return withContext(Dispatchers.IO) {
            runCatching {
                val info = JsonValue.parse(Http.text(account(p).apiUrl("get_vod_info", "&vod_id=${m.ref.id}")))["info"]
                m.copy(
                    plot = info["plot"].str().ifBlank { info["description"].str() }.ifBlank { m.plot },
                    year = m.year.ifBlank { info["releasedate"].str().take(4) },
                    poster = m.poster.ifBlank { info["movie_image"].str() }
                )
            }.getOrDefault(m)
        }
    }

    fun epgUrlFor(p: Playlist): String = p.epgUrl.ifBlank {
        when (p.type) {
            PlaylistType.XTREAM -> account(p).xmltvUrl()
            else -> m3uCache[p.id]?.epgUrl?.ifBlank { null } ?: p.advertisedEpgUrl
        }
    }

    suspend fun epg(p: Playlist, channels: List<Channel>): EpgData = withContext(Dispatchers.IO) {
        val url = epgUrlFor(p)
        if (url.isBlank()) throw UserFacingException("No TV guide address is set for this playlist. Add an XMLTV address in Playlists.")
        val ctx = currentCoroutineContext()
        // M3U catch-up programmes come from the guide, so keep past days for those playlists.
        val catchupDays = if (p.type == PlaylistType.XTREAM) 0 else channels.maxOfOrNull { it.catchupDays }?.coerceAtMost(7) ?: 0
        val keepBefore = if (catchupDays > 0) catchupDays * Catchup.DAY_MS else 3 * 3600_000L
        Http.stream(url, readTimeoutMs = 120_000) { input ->
            XmltvParser(System.currentTimeMillis(), keepBeforeMs = keepBefore, isActive = { ctx.isActive })
                .parse(input, EpgMatcher.wantedPredicate(channels))
        }
    }

    /** The provider's past programme list for one Xtream channel, with recording flags. */
    suspend fun catchupListings(p: Playlist, ch: Channel): List<Programme> = withContext(Dispatchers.IO) {
        auth(p)
        val json = JsonValue.parse(Http.text(account(p).apiUrl("get_simple_data_table", "&stream_id=${ch.ref.id}")))
        XtreamParser.parseEpgTable(json, ch.epgId.ifBlank { ch.ref.id })
    }

    fun serverTimezone(p: Playlist): String = authCache[p.id]?.serverTimezone.orEmpty()

    /**
     * All addresses worth trying for [ref], best first. Catch-up differs between Xtream panels, so it
     * returns the common variants (TS / HLS, both start-time conventions, timeshift.php); the player
     * moves on to the next one if a variant fails.
     */
    fun streamUrls(p: Playlist, ref: MediaRef, format: LiveFormat): List<String> {
        if (ref.kind != ContentKind.CATCHUP || ref.directUrl.isNotBlank() || p.type != PlaylistType.XTREAM) {
            return listOf(streamUrl(p, ref, format))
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
        if (p.type != PlaylistType.XTREAM) throw UserFacingException("This item is no longer in the playlist. Refresh the playlist and try again.")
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
        private const val K_FAVOURITES = "favourites"
        private const val K_SETTINGS = "settings"
        private const val K_PAIRING = "pairing"
    }
}
