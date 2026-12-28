package com.riggyiptv.app.core

import kotlin.math.min

/** A programme that hasn't begun yet, and that somebody wants to be told about when it does. */
data class Reminder(val channel: MediaRef, val on: String, val logo: String, val title: String, val start: Long, val stop: Long) {
    fun isFor(ch: Channel, p: Programme) = start == p.start && channel.same(ch.ref)
}

/** Which are told, and when. It can only be done while the app is open: a TV doesn't let an app come up by itself. */
object Reminders {
    /** A little before it begins, to get there in time, */
    const val EARLY = 60_000L
    /** and for a while after, for when the app was opened late. */
    const val LATE = 15 * 60_000L
    private const val MOST = 100

    /** With it, or without it when it was there. */
    fun toggled(all: List<Reminder>, r: Reminder): List<Reminder> {
        val rest = all.filterNot { it.start == r.start && it.channel.same(r.channel) }
        return if (rest.size < all.size) rest else (rest + r).sortedBy { it.start }.take(MOST)
    }

    /** Those that there's still any use in telling. */
    fun ahead(all: List<Reminder>, now: Long): List<Reminder> = all.filter { now < min(it.stop, it.start + LATE) }

    fun due(all: List<Reminder>, now: Long): Reminder? = ahead(all, now).filter { now >= it.start - EARLY }.minByOrNull { it.start }

    /** How long there's nothing to do, or null when there's nothing left. */
    fun rest(all: List<Reminder>, now: Long): Long? = ahead(all, now).minOfOrNull { (it.start - EARLY - now).coerceAtLeast(0L) }
}
