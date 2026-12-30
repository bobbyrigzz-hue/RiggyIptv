package com.riggyiptv.app.core

/** What comes after the episode of a series that was watched to its end. */
data class NextUp(
    /** The one that was watched, by its key. */
    val after: String,
    /** Nothing while the series has no more. */
    val next: WatchEntry? = null,
    /** It came out after all the others had been watched. */
    val isNew: Boolean = false,
    /** When the provider was asked last (ms), and when it had changed the series last by then (seconds, 0 when it doesn't say). */
    val asked: Long = 0L,
    val changed: Int = 0
)

/** A line under "Continue watching". */
data class GoingOn(val entry: WatchEntry, val why: Why = Why.BEGUN) { enum class Why { BEGUN, NEXT, NEW } }

/** What somebody is in the middle of, and which episode is to be watched next. */
object Following {
    /** Past this it was watched to its end: the rest is names. */
    const val END = 0.95f
    private const val DAY = 86_400_000L

    /** As much of the history as is kept, the newest first. Going through a hundred channels doesn't push a film out. */
    fun trimmed(all: List<WatchEntry>, live: Int = 40, others: Int = 200): List<WatchEntry> {
        var channels = 0
        var rest = 0
        return all.filter { if (it.ref.kind == ContentKind.LIVE) ++channels <= live else ++rest <= others }
    }

    /** Films and recordings that were begun and, for every series, the one episode to go on with. The last one watched is first. */
    fun lines(history: List<WatchEntry>, nexts: Map<String, NextUp>): List<GoingOn> {
        val real = history.filter { it.ref.kind == ContentKind.EPISODE && it.progress > 0.01f }.mapTo(HashSet()) { it.parentId }
        val seen = HashSet<String>()
        val out = ArrayList<GoingOn>()
        for (e in history.sortedByDescending { it.updatedAt }) {
            if (e.ref.kind == ContentKind.LIVE) continue
            val series = if (e.ref.kind == ContentKind.EPISODE) e.parentId else ""
            if (series.isNotEmpty() && !seen.add(series) || e.aside) continue
            if (e.progress >= END) { val g = onwards(e, nexts); if (g.why != GoingOn.Why.BEGUN) out += if (g.why == GoingOn.Why.NEW) g.copy(entry = g.entry.copy(updatedAt = maxOf(e.updatedAt, nexts[series]?.asked ?: 0L))) else g }
            else if (e.progress > 0.01f) out += GoingOn(e)
            // Hardly begun, after others of the same series.
            else if (series.isNotEmpty() && series in real) out += GoingOn(e, GoingOn.Why.NEXT)
        }
        return out.sortedByDescending { it.entry.updatedAt }
    }

    /** To go on with something that was watched: the next episode, when that one is over. */
    fun onwards(e: WatchEntry, nexts: Map<String, NextUp>): GoingOn {
        if (e.ref.kind != ContentKind.EPISODE || e.progress < END) return GoingOn(e)
        val n = nexts[e.parentId]?.takeIf { it.after == e.ref.key } ?: return GoingOn(e)
        val x = n.next ?: return GoingOn(e)
        return GoingOn(x.copy(updatedAt = e.updatedAt), if (n.isNew) GoingOn.Why.NEW else GoingOn.Why.NEXT)
    }

    /** The last episode of each series that was watched, the newest first. */
    fun last(history: List<WatchEntry>): List<WatchEntry> =
        history.filter { it.ref.kind == ContentKind.EPISODE && it.parentId.isNotEmpty() }.sortedByDescending { it.updatedAt }.distinctBy { it.parentId }

    /**
     * The series whose next episode isn't known yet or that may have got a new one by now, as the episodes that were watched last in them.
     * [changed]: when the provider changed a series last, 0 when it doesn't say, nothing for one that it no longer has.
     */
    fun toAsk(history: List<WatchEntry>, nexts: Map<String, NextUp>, now: Long, most: Int = 12, changed: (String) -> Int?): List<WatchEntry> {
        val out = ArrayList<WatchEntry>()
        for (e in last(history)) {
            if (out.size >= most) break
            if (e.progress < END || e.aside) continue
            val c = changed(e.parentId) ?: continue
            val n = nexts[e.parentId]
            if (n != null && n.after == e.ref.key && (n.next != null || !(c > n.changed || c == 0 && now - n.asked > DAY))) continue
            out += e
        }
        return out
    }

    /** What the provider's list of episodes ([all], in their order) says about it. */
    fun answer(e: WatchEntry, all: List<WatchEntry>, was: NextUp?, changed: Int, now: Long): NextUp {
        val x = place(e, all)?.let { all.getOrNull(it + 1) }
        // It had been asked for before, and wasn't there then.
        val waited = was != null && was.after == e.ref.key && was.next == null
        return NextUp(e.ref.key, x, x != null && waited, now, changed)
    }

    /** "Harbour Lights, S2 E5": whose episode it is, and which one. */
    fun which(subtitle: String): Triple<String, Int, Int>? {
        val i = subtitle.lastIndexOf(", S").takeIf { it >= 0 } ?: return null
        val n = subtitle.substring(i + 3).split(" E")
        if (n.size != 2) return null
        return Triple(subtitle.substring(0, i), n[0].toIntOrNull() ?: return null, n[1].toIntOrNull() ?: return null)
    }

    private val CODE = Regex("[Ss]\\d{1,2}\\s*\\.?[Ee]\\d{1,4}")
    /** "Show - S01E02 - The Trip" is "The Trip" among its own series' episodes. */
    fun named(title: String, series: String, number: Int): String {
        var s = title.trim()
        val code = CODE.find(s)
        if (code != null) s = s.substring(code.range.last + 1) else if (s.length > series.length && s.startsWith(series, ignoreCase = true)) s = s.substring(series.length)
        s = s.trim { it in " -–:.|_" }
        return if (s.isEmpty() || Names.simple(s).equals(Names.simple(series), ignoreCase = true) || s.toIntOrNull() == number) "Episode $number" else s
    }

    /** Where it is among them. A provider that puts a series in anew gives its episodes other numbers, but it's still season 2, episode 5. */
    private fun place(e: WatchEntry, all: List<WatchEntry>): Int? {
        all.indexOfFirst { it.ref.key == e.ref.key }.let { if (it >= 0) return it }
        val p = which(e.subtitle) ?: return null
        return all.indexOfFirst { x -> which(x.subtitle)?.let { it.second == p.second && it.third == p.third } == true }.takeIf { it >= 0 }
    }
}
