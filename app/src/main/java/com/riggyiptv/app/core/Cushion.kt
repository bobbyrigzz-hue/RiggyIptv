package com.riggyiptv.app.core

/**
 * How much has to be in store before it goes on after it had to stop. What was enough for the last pause of a slow line isn't always
 * enough for the next, so with every stop that soon follows another it gathers more: a few stops at the most instead of one every time.
 */
class Cushion {
    private val stops = ArrayDeque<Long>()
    private var asked = Long.MIN_VALUE / 2
    private var since = 0L

    /** So many milliseconds of it. */
    @Volatile var needs = STEPS[0]
        private set

    /** It's asked again and again while it stands still. [now] and [inStore] are in milliseconds. */
    fun enough(now: Long, inStore: Long): Boolean {
        if (now - asked > 1_500L) {
            while (stops.isNotEmpty() && now - stops.first() > 90_000L) stops.removeFirst()
            stops.addLast(now)
            needs = STEPS[minOf(stops.size, STEPS.size) - 1]
            since = now
        }
        asked = now
        // A line that brings less than it plays: as soon as it's worth it.
        return inStore >= needs || now - since > 15_000L && inStore >= STEPS[0]
    }

    private companion object { val STEPS = longArrayOf(2_500L, 4_000L, 6_500L, 9_000L) }
}
