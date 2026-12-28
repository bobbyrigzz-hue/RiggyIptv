package com.riggyiptv.app.core

/** What a provider put into its lists last, and what somebody was in the middle of. */
object Fresh {
    const val MOST = 200
    /** With fewer than this there's nothing to look for: all of it is on two pages. */
    private const val FEW = 40
    private val GROWN_UP = Regex("adult|xxx|porn|\\b18\\s*\\+|\\+\\s*18\\b", RegexOption.IGNORE_CASE)

    /** A category that isn't for everyone who may be in the room: what's in it is only shown to those who open it. */
    fun isForAdults(group: String): Boolean = GROWN_UP.containsMatchIn(Names.simple(group))

    /** When something was added, in seconds; 0 for everything that can't be a time. */
    fun time(v: Long): Int = if (v in 1_000_000_000L..Int.MAX_VALUE.toLong()) v.toInt() else 0

    /** The last ones that were added, the newest first. Nothing when the provider doesn't say, or says the same of all of them. */
    fun <T> newest(all: List<T>, most: Int = MOST, added: (T) -> Int, seen: (T) -> Boolean = { true }): List<T> {
        val n = all.size
        if (n < FEW) return emptyList()
        // The time and the place in one number, so that sorting ninety thousand of them makes nothing new. Of those that came together the provider's first is first.
        val at = LongArray(n)
        var k = 0
        for ((i, x) in all.withIndex()) { val a = added(x); if (a > 0 && seen(x)) at[k++] = (a.toLong() shl 32) or (n - i).toLong() }
        if (k == 0) return emptyList()
        java.util.Arrays.sort(at, 0, k)
        if (at[0] ushr 32 == at[k - 1] ushr 32) return emptyList()
        return List(minOf(most, k)) { all[n - (at[k - 1 - it] and 0xFFFFFFFFL).toInt()] }
    }

    /** These ones of all, in the order they're asked for. */
    fun <T> pick(want: List<String>, all: List<T>, id: (T) -> String): List<T> {
        if (want.isEmpty()) return emptyList()
        val set = want.toHashSet()
        val found = HashMap<String, T>()
        for (x in all) { val k = id(x); if (k in set && k !in found) { found[k] = x; if (found.size == set.size) break } }
        return want.mapNotNull { found[it] }
    }
}
