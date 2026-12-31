package com.riggyiptv.app.core

/** Converts saved data to and from JSON for the encrypted local store. */
object Codec {
    fun playlistsToJson(items: List<Playlist>): String = toJsonValue(items.map {
        jsonOf(
            "id" to it.id, "name" to it.name, "type" to it.type.name, "source" to it.source,
            "username" to it.username, "password" to it.password, "epgUrl" to it.epgUrl,
            "addedAt" to it.addedAt, "expiresAt" to it.expiresAt, "advertisedEpgUrl" to it.advertisedEpgUrl, "shift" to it.guideShift
        )
    }).toJson()

    fun playlistsFromJson(text: String): List<Playlist> = JsonValue.parse(text).list().mapNotNull { o ->
        val id = o["id"].str()
        if (id.isEmpty()) return@mapNotNull null
        val type = runCatching { PlaylistType.valueOf(o["type"].str()) }.getOrNull() ?: return@mapNotNull null
        Playlist(
            id = id, name = o["name"].str("Playlist"), type = type, source = o["source"].str(),
            username = o["username"].str(), password = o["password"].str(), epgUrl = o["epgUrl"].str(),
            addedAt = o["addedAt"].long(), expiresAt = o["expiresAt"].long(),
            advertisedEpgUrl = o["advertisedEpgUrl"].str(), guideShift = o["shift"].int(0).coerceIn(-720, 720)
        )
    }

    private fun refToJson(r: MediaRef) = jsonOf(
        "p" to r.playlistId, "k" to r.kind.name, "id" to r.id, "ext" to r.ext,
        "url" to r.directUrl, "ua" to r.userAgent, "ref" to r.referrer
    )

    private fun refFromJson(o: JsonValue): MediaRef? {
        val kind = runCatching { ContentKind.valueOf(o["k"].str()) }.getOrNull() ?: return null
        val id = o["id"].str()
        if (id.isEmpty()) return null
        return MediaRef(o["p"].str(), kind, id, o["ext"].str(), o["url"].str(), o["ua"].str(), o["ref"].str())
    }

    private fun entryToJson(e: WatchEntry) = jsonOf(
        "ref" to refToJson(e.ref), "title" to e.title, "subtitle" to e.subtitle, "image" to e.image,
        "pos" to e.positionMs, "dur" to e.durationMs, "at" to e.updatedAt, "parent" to e.parentId, "aside" to e.aside
    )

    private fun entryFromJson(o: JsonValue): WatchEntry? = refFromJson(o["ref"])?.let {
        WatchEntry(it, o["title"].str(), o["subtitle"].str(), o["image"].str(), o["pos"].long(), o["dur"].long(), o["at"].long(), o["parent"].str(), o["aside"].bool(false))
    }

    fun historyToJson(items: List<WatchEntry>): String = toJsonValue(items.map(::entryToJson)).toJson()
    fun historyFromJson(text: String): List<WatchEntry> = JsonValue.parse(text).list().mapNotNull(::entryFromJson)

    /** What comes after the episodes that were watched, by series. */
    fun nextsToJson(all: Map<String, NextUp>): String = JsonValue.Obj(all.mapValues { (_, n) ->
        jsonOf("after" to n.after, "next" to n.next?.let(::entryToJson), "new" to n.isNew, "asked" to n.asked, "changed" to n.changed)
    }).toJson()
    fun nextsFromJson(text: String): Map<String, NextUp> = JsonValue.parse(text).entries().mapValues { (_, o) ->
        NextUp(o["after"].str(), entryFromJson(o["next"]), o["new"].bool(false), o["asked"].long(), o["changed"].int())
    }

    fun favouritesToJson(items: List<Favourite>): String = toJsonValue(items.map {
        jsonOf("ref" to refToJson(it.ref), "title" to it.title, "image" to it.image, "group" to it.group, "at" to it.addedAt)
    }).toJson()

    fun favouritesFromJson(text: String): List<Favourite> = JsonValue.parse(text).list().mapNotNull { o ->
        val ref = refFromJson(o["ref"]) ?: return@mapNotNull null
        Favourite(ref, o["title"].str(), o["image"].str(), o["group"].str(), o["at"].long())
    }

    fun remindersToJson(items: List<Reminder>): String = toJsonValue(items.map {
        jsonOf("ref" to refToJson(it.channel), "on" to it.on, "logo" to it.logo, "title" to it.title, "from" to it.start, "to" to it.stop)
    }).toJson()

    fun remindersFromJson(text: String): List<Reminder> = JsonValue.parse(text).list().mapNotNull { o ->
        val ref = refFromJson(o["ref"]) ?: return@mapNotNull null
        Reminder(ref, o["on"].str(), o["logo"].str(), o["title"].str(), o["from"].long(), o["to"].long())
    }

    fun settingsToJson(s: AppSettings): String = jsonOf(
        "active" to s.activePlaylistId, "liveFormat" to s.liveFormat.name, "use24h" to s.use24h, "layout" to s.layout.name,
        "look" to LOOK, "pace" to s.matchPace, "sound" to s.plainSound, "even" to s.evenSound, "next" to s.autoplayNext, "openLast" to s.openLast, "news" to s.newsRead, "lips" to s.lips, "lipsOf" to JsonValue.Obj(s.lipsOf.mapValues { (_, v) -> JsonValue.Num(v.toString()) }), "picture" to s.picture.name, "weather" to s.weather, "town" to s.town,
        "soundIn" to s.soundIn, "subs" to JsonValue.Obj(s.subtitlesOf.mapValues { (_, v) -> JsonValue.Str(v) }), "words" to s.words.name, "boxed" to s.wordsBoxed, "order" to s.ownOrder,
        "lands" to JsonValue.Obj(s.landsOf.mapValues { (_, v) -> JsonValue.Arr(v.map { JsonValue.Str(it) }) }), "landsAsked" to s.landsAsked
    ).toJson()

    /** Goes up when the app gets a new home, which everyone then sees once; Settings still has the other layout. */
    private const val LOOK = 2

    fun settingsFromJson(text: String): AppSettings {
        val o = JsonValue.parse(text)
        return AppSettings(
            activePlaylistId = o["active"].str(),
            liveFormat = runCatching { LiveFormat.valueOf(o["liveFormat"].str()) }.getOrDefault(LiveFormat.AUTO),
            use24h = o["use24h"].bool(true),
            matchPace = o["pace"].bool(false),
            plainSound = o["sound"].bool(false),
            evenSound = o["even"].bool(false),
            autoplayNext = o["next"].bool(true),
            openLast = o["openLast"].bool(false),
            newsRead = o["news"].str(),
            lips = o["lips"].int(),
            lipsOf = o["lipsOf"].entries().mapValues { (_, v) -> v.int() }.filterValues { it != 0 },
            soundIn = o["soundIn"].str(),
            subtitlesOf = o["subs"].entries().mapValues { (_, v) -> v.str() },
            words = runCatching { WordSize.valueOf(o["words"].str()) }.getOrDefault(WordSize.NORMAL),
            wordsBoxed = o["boxed"].bool(false),
            ownOrder = o["order"].list().mapTo(LinkedHashSet()) { it.str() },
            landsOf = o["lands"].entries().mapValues { (_, v) -> v.list().map { it.str() } }.filterValues { it.isNotEmpty() },
            landsAsked = o["landsAsked"].list().mapTo(LinkedHashSet()) { it.str() },
            picture = runCatching { PictureSize.valueOf(o["picture"].str()) }.getOrDefault(PictureSize.WHOLE),
            layout = if (o["look"].int() < LOOK) AppLayout.CLASSIC else runCatching { AppLayout.valueOf(o["layout"].str()) }.getOrDefault(AppLayout.CLASSIC),
            weather = o["weather"].bool(true),
            town = o["town"].str()
        )
    }
}

/** Pure list operations for history, favourites and search, kept here so they can be unit tested. */
object Library {
    fun upsertHistory(list: List<WatchEntry>, entry: WatchEntry): List<WatchEntry> =
        Following.trimmed(listOf(entry) + list.filterNot { it.ref.key == entry.ref.key })

    fun toggleFavourite(list: List<Favourite>, fav: Favourite): List<Favourite> =
        if (list.any { it.ref.key == fav.ref.key }) list.filterNot { it.ref.key == fav.ref.key } else list + fav

    /** Those with [keys] one after the other in that order, in the places they had together. All others stay where they are. */
    fun inOrder(list: List<Favourite>, keys: List<String>): List<Favourite> {
        val here = list.associateBy { it.ref.key }
        val those = keys.distinct().filter { it in here }
        val set = those.toHashSet()
        val next = those.iterator()
        return list.map { if (it.ref.key in set) here.getValue(next.next()) else it }
    }

    /** Case- and accent-insensitive match on every word of the query. */
    fun matches(text: String, query: String): Boolean = Finder(query).matches(text)

    /** Should a movie/episode resume from the saved position? Not if nearly finished or barely started. */
    fun resumePosition(entry: WatchEntry?): Long {
        if (entry == null || entry.durationMs <= 0) return 0L
        if (entry.positionMs < 30_000L) return 0L
        if (entry.positionMs > entry.durationMs * 95 / 100) return 0L
        return entry.positionMs
    }
}
