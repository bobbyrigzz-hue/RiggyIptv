package com.riggyiptv.app.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AcUnit
import androidx.compose.material.icons.outlined.AllInclusive
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.ChildCare
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material.icons.outlined.EmojiEvents
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.FamilyRestroom
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Fingerprint
import androidx.compose.material.icons.outlined.Flight
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined._4k
import androidx.compose.material.icons.outlined.LocalFireDepartment
import androidx.compose.material.icons.outlined.MilitaryTech
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.MusicNote
import androidx.compose.material.icons.outlined.NewReleases
import androidx.compose.material.icons.outlined.Newspaper
import androidx.compose.material.icons.outlined.NightsStay
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material.icons.outlined.Radio
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material.icons.outlined.RocketLaunch
import androidx.compose.material.icons.outlined.SentimentVerySatisfied
import androidx.compose.material.icons.outlined.SportsSoccer
import androidx.compose.material.icons.outlined.Terrain
import androidx.compose.material.icons.outlined.TheaterComedy
import androidx.compose.material.icons.outlined.TrendingUp
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.Weekend
import androidx.compose.material.icons.outlined.WorkspacePremium
import androidx.compose.ui.graphics.vector.ImageVector
import com.riggyiptv.app.core.NameParts
import com.riggyiptv.app.core.Names
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

// A sign for a category that has no flag, from the words in its name. The first that fits counts, so the
// more telling ones stand first: "Kids Movies" is for children.

private fun words(s: String) = s.split(' ')

@Suppress("DEPRECATION")
private val signs: List<Pair<ImageVector, List<String>>> by lazy {
    listOf(
        Icons.Outlined.ConfirmationNumber to words("ppv event events pay-per-view"),
        Icons.Outlined.SportsSoccer to words("sport footb futbol fussball soccer cricket tennis golf racing motor boxing ufc wwe nba nfl nhl mlb rugby basket hockey olymp formula αθλητ ποδοσφ спорт футбол رياض deporte esport spor"),
        Icons.Outlined.ChildCare to words("kid child junior cartoon toon anim çocuk cocuk enfant kinder infantil παιδικ детск أطفال اطفال"),
        Icons.Outlined.Newspaper to words("news haber nachricht noticia notizie wiadomo info ειδησ новост أخبار اخبار weather business financ"),
        Icons.Outlined.Radio to words("radio"),
        Icons.Outlined.MusicNote to words("music muzik müzik musik musica música hits concert μουσικ музык موسيق"),
        Icons.Outlined.Explore to words("docu doku nature histor science discover belgesel wild ντοκιμαντ документ وثائق"),
        Icons.Outlined.RocketLaunch to words("sci sci-fi scifi space"),
        Icons.Outlined.LocalFireDepartment to words("action aksiyon"),
        Icons.Outlined.Fingerprint to words("crime detective myster polis krimi"),
        Icons.Outlined.Bolt to words("thriller suspense"),
        Icons.Outlined.NightsStay to words("horror korku scary halloween"),
        Icons.Outlined.SentimentVerySatisfied to words("comed komed stand-up"),
        Icons.Outlined.FavoriteBorder to words("roman love"),
        Icons.Outlined.FamilyRestroom to words("famil aile"),
        Icons.Outlined.MilitaryTech to words("war military savaş"),
        Icons.Outlined.AutoAwesome to words("fantas magic superhero marvel"),
        Icons.Outlined.Terrain to words("adventur western macera"),
        Icons.Outlined.AcUnit to words("christmas xmas holiday"),
        Icons.Outlined.EmojiEvents to words("award oscar"),
        Icons.Outlined.NewReleases to words("new latest recent release neu yeni"),
        Icons.Outlined.TrendingUp to words("trend popular top best imdb"),
        Icons.Outlined.AllInclusive to words("24/7 24-7 247"),
        Icons.Outlined.VideoLibrary to words("serie dizi box-set boxset σειρ сериал مسلسل"),
        Icons.Outlined.Movie to words("movie film cinema kino sinema vod ταινι σινεμ фильм кино أفلام افلام"),
        Icons.Outlined.TheaterComedy to words("entertain drama theat general variety show unterhaltung ulusal ψυχαγωγ развлек ترفيه"),
        Icons.Outlined.Restaurant to words("food cook kitchen"),
        Icons.Outlined.Flight to words("travel"),
        Icons.Outlined.Weekend to words("lifestyle life home reality"),
        Icons.Outlined.Place to words("local region city"),
        Icons.Outlined.WorkspacePremium to words("vip premium"),
        Icons.Outlined._4k to words("4k 8k uhd ultra")
    )
}

private val between = Regex("""[^\p{L}\p{N}/\-]+""")
private val found = ConcurrentHashMap<String, ImageVector>()

/** The VIP packages have a sign of their own instead of a flag. */
fun premium(place: String): ImageVector? = if (place == com.riggyiptv.app.core.CategoryTree.VIP) Icons.Outlined.WorkspacePremium else null

/** What stands before a category: nothing here if it flies a flag, and a globe if it is from a region. */
fun signFor(p: NameParts): ImageVector? {
    if (Names.flag(Names.pin(p)) != null) return null
    val sign = found.getOrPut(p.title) {
        val l = p.title.lowercase(Locale.ROOT).split(between).filter { it.isNotEmpty() }
        signs.firstOrNull { (_, starts) -> starts.any { s -> l.any { it.startsWith(s) } } }?.first ?: premium(p.place) ?: Icons.Outlined.Folder
    }
    return sign.takeIf { it !== Icons.Outlined.Folder || p.place.isEmpty() }
}
