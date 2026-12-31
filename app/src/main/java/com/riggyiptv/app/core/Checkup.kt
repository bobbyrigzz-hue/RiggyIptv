package com.riggyiptv.app.core

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * What a check of the connection found, and what that means: in words that anybody understands, and with who can do something about it.
 * The same rules as in the iPhone app (Checkup.swift), with what matters to a stick behind a TV: how it's on Wi-Fi.
 */
data class Checkup(
    val line: Line = Line.WIFI, val vpn: Boolean = false,
    /** How much comes in from the internet, and from the provider: in bits a second, nothing if it couldn't be measured. */
    val home: Double? = null, val provider: Double? = null,
    /** How long the provider's server took to answer, in seconds. */
    val answer: Double? = null,
    val trouble: Trouble? = null,
    /** When the subscription ends (ms since 1970, 0 if nobody says so), how many connections it has, and how many of them others are using. */
    val ends: Long = 0, val allowed: Int = 0, val others: Int = 0,
    /** How often what was watched last had to wait, and for how many minutes it was on. */
    val stops: Int = 0, val minutes: Int = 0,
    val now: Long = 0,
    /** There's no playlist yet, or none with a server of its own. */
    val alone: Boolean = false,
    /** The Wi-Fi's radio band in GHz ("2.4" or "5"), and how strong it is where the device stands: 0 to 4, -1 if nobody knows. */
    val band: String = "", val strength: Int = -1
) {
    enum class Line { NONE, WIFI, MOBILE, CABLE }
    enum class Mark { GOOD, FAIR, BAD }
    /** Why the provider doesn't let anybody in. */
    sealed interface Trouble {
        data object Silent : Trouble
        data object Login : Trouble
        data object Off : Trouble
        data class Answered(val code: Int) : Trouble
    }

    private val ended get() = ends in 1 until now
    private val taken get() = allowed > 0 && others >= allowed
    /** The provider can't be asked for a film just now, or somebody would be thrown out by it. */
    val isShut get() = trouble != null || ended || taken

    data class Verdict(val mark: Mark, val title: String, val text: String)
    val verdict: Verdict get() {
        fun bad(title: String, text: String) = Verdict(Mark.BAD, title, text)
        fun fair(title: String, text: String) = Verdict(Mark.FAIR, title, text)
        fun good(title: String, text: String) = Verdict(Mark.GOOD, title, text)
        if (line == Line.NONE) return bad("This TV is offline", "Open the network settings of your TV or stick, and connect it to your Wi-Fi again.")
        when (trouble) {
            // Where even the rest of the internet says nothing it isn't the provider.
            Trouble.Silent -> return if ((home ?: 0.0) <= 1e6) bad("Your internet doesn't answer", if (line == Line.WIFI) "It's on Wi-Fi, but nothing comes in. Turn your router off and on, and wait two minutes." else "It's connected, but nothing comes in. Turn your router off and on, and wait two minutes.")
                else bad("Your provider doesn't answer", "Your internet is fine, so it's on their side. Try again later, or ask them whether their address has changed." + if (vpn) " Try it without your VPN too: some providers don't let one in." else "")
            Trouble.Login -> return bad("Your provider doesn't know this login", "Check the user name and password in Playlists. If they're right, ask your provider.")
            Trouble.Off -> return bad("Your provider has turned this login off", "Only they can turn it on again.")
            is Trouble.Answered -> return bad("Your provider's server has a problem", "It answered with the error ${trouble.code}. Your internet is fine. Try again later." + if (vpn) " Try it without your VPN too." else "")
            null -> Unit
        }
        if (ended) return bad("Your subscription has ended", "It was valid until ${day(ends)}. Your provider can renew it.")
        if (taken) return bad("Somebody else is watching", (if (allowed == 1) "Your subscription has one connection, and it's in use" else "Your subscription has $allowed connections, and they're all in use") + " on another TV, phone or app. Stop it there and wait a minute. If nobody is watching, your provider can close it.")
        val sent = provider ?: run {
            if (home != null && home < HD) return slowLine(home)
            if (alone) return if (home == null) fair("Nothing could be measured", "Try again in a moment.") else good("Your internet is fine", "It brings ${speed(home)}, ${enough(home)}. There's no provider to check yet.")
            return good("Your provider answers", "There was nothing to measure its speed with, but it's there and lets you in.")
        }
        if (sent >= FOUR_K) return if (stops > 3) fair("It's fine right now", "Your provider sends fast enough for 4K at the moment. What you watched last had to wait $stops times, so it isn't always.") else good("Everything is fine", "Your provider sends fast enough for 4K.")
        // Who's to blame: the way to the provider can't be faster than the one to the internet.
        if (home != null && home < FOUR_K && home < sent * 1.6) return if (sent >= FULL_HD) fair("Fine for Full HD, slow for 4K", "That's as much as your internet brings at the moment: ${speed(home)}. 4K channels need about 25.$nearer") else slowLine(home)
        val known = if (home != null) "Your internet brings ${speed(home)}, but your provider sends only ${speed(sent)}." else "It sends ${speed(sent)}."
        if (sent >= FULL_HD) return fair("Fine for Full HD, slow for 4K", "$known 4K channels need about 25, so they may stop now and then.")
        return bad("Your provider is slow at the moment", "$known Many are busy in the evening. Try a channel in ${if (sent >= HD) "HD" else "SD"}, or try again later." + if (vpn) " Your VPN may be slowing it down too." else "")
    }

    /** What can be done about a slow line. */
    private val nearer: String get() = when {
        line != Line.WIFI -> ""
        band == "2.4" -> " It's on the slower kind of Wi-Fi (2.4 GHz). If your router has a 5 GHz network too, choose that one in your TV's network settings."
        strength in 0..2 -> " The Wi-Fi is weak where this TV stands. Bring the router nearer, or use a network cable."
        else -> " A network cable is faster than Wi-Fi."
    }
    private fun slowLine(home: Double) = Verdict(Mark.BAD, "Your internet is slow at the moment", "It brings ${speed(home)}. HD needs about 7, and 4K about 25." + nearer + if (vpn) " Your VPN may be slowing it down too." else "")

    enum class Sign { WIFI, CABLE, MOBILE, OFF, VPN, SERVER, PERSON, SPEED, PLAYED }
    data class Row(val sign: Sign, val title: String, val detail: String, val mark: Mark?)
    /** What it was put together from. */
    val rows: List<Row> get() {
        val out = ArrayList<Row>()
        val place = when (line) {
            Line.WIFI -> "Wi-Fi" + (if (band.isEmpty()) "" else " at $band GHz") + when (strength) { 0, 1 -> ", very weak"; 2 -> ", weak"; else -> "" }
            Line.CABLE -> "Cable"; Line.MOBILE -> "Mobile data"; Line.NONE -> "No internet"
        }
        val weak = line == Line.WIFI && strength in 0..1
        out += Row(when (line) { Line.WIFI -> Sign.WIFI; Line.CABLE -> Sign.CABLE; Line.MOBILE -> Sign.MOBILE; Line.NONE -> Sign.OFF }, "Your internet", place + if (home != null) ", ${speed(home)}" else "",
            if (line == Line.NONE) Mark.BAD else home?.let(::mark)?.let { if (weak && it == Mark.GOOD) Mark.FAIR else it })
        if (vpn) out += Row(Sign.VPN, "VPN", "On. Everything takes the way through it.", null)
        if (line == Line.NONE) return out
        if (answer != null) out += Row(Sign.SERVER, "Your provider", String.format(Locale.ENGLISH, if (answer < 0.95) "Answers in %.1f seconds" else "Takes %.1f seconds to answer", max(0.1, answer)), if (answer < 1.5) Mark.GOOD else if (answer < 5) Mark.FAIR else Mark.BAD)
        else if (trouble != null) out += Row(Sign.SERVER, "Your provider", when (trouble) { Trouble.Silent -> "Doesn't answer"; Trouble.Login -> "Doesn't know this login"; Trouble.Off -> "Has turned this login off"; else -> "Has a problem" }, Mark.BAD)
        if (trouble == null && (ends > 0 || allowed > 0)) {
            val left = if (ends > 0) ceil((ends - now) / 86_400_000.0).toInt() else 999
            val text = listOf(if (ends <= 0) "" else if (ended) "Ended on ${day(ends)}" else "Until ${day(ends)}", if (allowed > 0) "${if (others == 0) "none" else "$others"} of $allowed ${if (allowed == 1) "connection" else "connections"} in use elsewhere" else "").filter { it.isNotEmpty() }.joinToString(", ")
            out += Row(Sign.PERSON, "Your subscription", text.replaceFirstChar { it.uppercase(Locale.ENGLISH) }, if (ended || taken) Mark.BAD else if (left <= 7) Mark.FAIR else Mark.GOOD)
        }
        if (provider != null) out += Row(Sign.SPEED, "What it sends", "${speed(provider)}, ${enough(provider)}", mark(provider))
        if (minutes > 0) {
            val long = "$minutes ${if (minutes == 1) "minute" else "minutes"}"
            out += Row(Sign.PLAYED, "What you watched last", if (stops == 0) "Played without a stop for $long" else "Had to wait ${if (stops == 1) "once" else "$stops times"} in $long", if (stops == 0) Mark.GOOD else if (stops <= 2) Mark.FAIR else Mark.BAD)
        }
        return out
    }

    companion object {
        /** What a picture needs, with something to spare: channels aren't sent evenly. */
        const val FOUR_K = 32e6; const val FULL_HD = 12e6; const val HD = 7e6; const val SD = 2.5e6
        fun enough(bits: Double) = if (bits >= FOUR_K) "enough for 4K" else if (bits >= FULL_HD) "enough for Full HD, not for 4K" else if (bits >= HD) "enough for HD" else if (bits >= SD) "enough for SD only" else "too slow to watch"
        fun mark(bits: Double) = if (bits >= FOUR_K) Mark.GOOD else if (bits >= HD) Mark.FAIR else Mark.BAD
        fun speed(bits: Double) = if (bits < 9.95e6) String.format(Locale.ENGLISH, "%.1f Mbit/s", bits / 1e6) else "${(bits / 1e6).roundToInt()} Mbit/s"
        private fun day(ms: Long) = SimpleDateFormat("d MMMM yyyy", Locale.ENGLISH).format(Date(ms))

        /** "5" for a Wi-Fi channel at 5,180 MHz. */
        fun band(mhz: Int) = when (mhz) { in 2_400..2_500 -> "2.4"; in 4_900..5_900 -> "5"; in 5_901..7_200 -> "6"; else -> "" }
        /** How strong a Wi-Fi is, in the bars of a phone: 0 to 4. */
        fun bars(dbm: Int) = if (dbm >= 0 || dbm < -126) -1 else if (dbm >= -55) 4 else if (dbm >= -66) 3 else if (dbm >= -74) 2 else if (dbm >= -82) 1 else 0

        /**
         * How fast something comes in: from what had come by when (in seconds), since its first byte. The first moments don't count, in which it gets
         * going, and neither does a stop at the end.
         */
        fun pace(all: List<Pair<Double, Long>>): Double? {
            val (at, bytes) = all.lastOrNull() ?: return null
            if (!(at > 0.4 && bytes > 100_000 || at > 0.02 && bytes > 8_000_000)) return null
            val from = min(1.2, at * 0.3)
            val a = all.lastOrNull { it.first <= from } ?: (0.0 to 0L)
            if (at - a.first <= 0.01 || bytes <= a.second) return null
            return (bytes - a.second) * 8 / (at - a.first)
        }
    }
}
