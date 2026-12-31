package com.riggyiptv.app.core

import java.util.Calendar
import java.util.TimeZone

/**
 * What's on this evening on the channels somebody watches: the longer programmes, by the time they begin.
 * The same rules as in the iPhone app (Tonight.swift).
 */
object Tonight {
    data class Pick(val channel: Int, val programme: Programme)

    /** The part of this evening that's still to come. Nothing late at night, when it's over. */
    fun span(now: Long, zone: TimeZone = TimeZone.getDefault()): LongRange? {
        val c = Calendar.getInstance(zone).apply { timeInMillis = now }
        if (c.get(Calendar.HOUR_OF_DAY) < 5) return null
        fun at(h: Int, m: Int) = (c.clone() as Calendar).apply { set(Calendar.HOUR_OF_DAY, h); set(Calendar.MINUTE, m); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0) }.timeInMillis
        return (maxOf(at(19, 0), now + 60_000) until at(23, 15)).takeIf { !it.isEmpty() }
    }

    /** [lists]: the programmes of each channel by time, the channel that's watched most first. Everybody's best comes before anybody's second. */
    fun pick(lists: List<List<Programme>>, now: Long, most: Int = 12, zone: TimeZone = TimeZone.getDefault()): List<Pick> {
        val t = span(now, zone) ?: return emptyList()
        val rounds = listOf(ArrayList<Pick>(), ArrayList<Pick>())
        val titles = HashSet<String>()
        for ((c, list) in lists.withIndex()) {
            val all = list.filter { it.start in t && it.stop - it.start >= 25 * 60_000 && it.title.isNotBlank() }.sortedWith(compareByDescending<Programme> { it.stop - it.start }.thenBy { it.start })
            var n = 0
            for (p in all) {
                if (n == 2) break
                // The same on two channels, or twice in an evening, is there once.
                if (titles.add(Finder.fold(p.title))) rounds[n++] += Pick(c, p)
            }
        }
        return (rounds[0] + rounds[1]).take(most).sortedWith(compareBy({ it.programme.start }, { it.channel }))
    }
}
