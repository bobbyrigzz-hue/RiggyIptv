package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/** The same examples as the iPhone app's tests, so both show a playlist alike. */
class NamesTest {
    @Test fun channelsAreTakenApart() {
        val c = Names.channel("4K: MAX SPORT 5 ᵁᴴᴰ ³⁸⁴⁰ᴾ")
        assertEquals("MAX SPORT 5", c.title)
        assertEquals("raised letters are the picture's quality", listOf("4K"), c.tags)
        assertEquals(NameParts("CITY ONE", "UK", listOf("FHD", "HEVC")), Names.channel("UK| CITY ONE FHD HEVC"))
        assertEquals("a remark in brackets isn't part of the name", NameParts("MAX ULTIMATE", tags = listOf("4K"), note = "Live Event"), Names.channel("4K: MAX ULTIMATE ᵁᴴᴰ ³⁸⁴⁰ᴾ+ (LIVE-EVENT)"))
        assertEquals("other brackets stay", "CITY (EAST)", Names.channel("US| CITY (EAST) HD").title)
        assertEquals(listOf("HD", "RAW"), Names.channel("UK| CITY ONE HD/RAW").tags)
        assertEquals("an ordinary name is left alone", "City: News", Names.channel("City: News").title)
        assertEquals("never empty", "HD", Names.channel("HD").title)
        assertEquals("NL", Names.channel("[NL] CITY ONE").place)
        assertEquals("UK", Names.channel("VIP| UK: CITY ONE").place)
        assertEquals("", Names.channel("").title)
    }

    @Test fun titlesBetweenChannels() {
        val h = Names.channel("##### 4K ᵁᴴᴰ ³⁸⁴⁰ᴾ #####")
        assertTrue(h.isHeading && h.title == "4K Ultra HD")
        assertTrue(Names.isHeading("🔴🔴 LIVE EVENTS 🔴🔴"))
        assertEquals("LIVE EVENTS", Names.channel("🔴🔴 LIVE EVENTS 🔴🔴").title)
        assertFalse(Names.isHeading("CITY ##"))
        assertFalse(Names.isHeading("- CITY -"))
        assertFalse(Names.isHeading(""))
        assertEquals("Channels", Names.channel("##########").title)
    }

    @Test fun categoriesDoNotShout() {
        assertEquals("Sport & News", Names.category("NL| SPORT & NEWS ᴴᴰ").title)
        assertEquals("a category keeps its remark", "Sport (Live Events)", Names.category("UK| SPORT (LIVE EVENTS)").title)
        assertEquals("Everything in it and More", Names.category("EVERYTHING IN IT AND MORE").title)
        assertEquals("Filme und Serien", Names.category("DE| FILME UND SERIEN").title)
        assertEquals("Red Hot Music", Names.category("RED HOT MUSIC").title)
        assertEquals("Latest Releases & New Films", Names.category("EN - LATEST RELEASES & NEW FILMS").title)
        assertEquals("BBC iPlayer", Names.category("UK| BBC iPlayer").title)
    }

    @Test fun films() {
        assertEquals(NameParts("Orbit Run", "EN", year = "2026"), Names.film("EN - Orbit Run (2026)"))
        assertEquals("a film named after a year", "2012", Names.film("2012 (2009)").title)
        assertEquals("(2009)", Names.film("(2009)").title)
    }

    @Test fun flagsAndCountries() {
        Locale.setDefault(Locale.UK)
        assertEquals("GB", Names.flag("UK"))
        assertNull(Names.flag("LATAM"))
        assertEquals("United Kingdom", Names.country("UK"))
        assertEquals("Latin America", Names.country("LATAM"))
        assertEquals("VIP", Names.country("VIP"))
        assertEquals("the sheet of flags is drawn in this order", Names.countries.sorted(), Names.countries)
        assertEquals("the sheet of flags has this many", 113, Names.countries.size)
    }

    @Test fun categoriesAreGatheredByCountry() {
        val many = listOf("UK", "US", "NL").flatMap { p -> listOf("SPORT", "NEWS", "KIDS", "MOVIES").map { "$p| $it" } } + "Local"
        val t = CategoryTree(many)
        assertFalse(t.flat)
        assertEquals(listOf("UK", "US", "NL", ""), t.branches.map { it.place })
        assertEquals("NL| NEWS", t.branches[2].groups[1])
        assertEquals("US", t.branchOf("US| KIDS")?.place)
        assertTrue("a few stay one list", CategoryTree(many.take(6)).flat)
        assertTrue("without countries too", CategoryTree((1..20).map { "Category $it" }).flat)
    }

    /** Other ways providers say where a category is from. */
    @Test fun countriesInFrontOfCategories() {
        Locale.setDefault(Locale.UK)
        fun c(name: String) = Names.category(name).let { it.place to it.title }
        assertEquals("UK" to "Sport", c("🇬🇧 SPORT"))
        assertEquals("UK" to "Sport", c("🇬🇧 UK | SPORT"))
        assertEquals("RU" to "Спорт", c("🇷🇺 Россия | Спорт"))
        assertEquals("GR" to "Movies", c("GREECE | MOVIES"))
        assertEquals("DE" to "News", c("GERMANY - NEWS"))
        assertEquals("UK" to "Kids", c("United Kingdom: Kids"))
        assertEquals("a name without a sign is kept whole", "UK" to "UK Sport", c("UK SPORT"))
        assertEquals("GR" to "Greek Movies", c("GREEK MOVIES"))
        assertEquals("USA" to "USA", c("USA"))
        assertEquals("GR" to "Greece", c("##### GREECE #####"))
        assertEquals("" to "In the Spotlight", c("IN THE SPOTLIGHT"))
        assertEquals("" to "Sport - News", c("SPORT - NEWS"))
        assertEquals("" to "🇬🇧", c("🇬🇧"))
        assertEquals("Greek capitals stay as they are", "GR" to "ΑΘΛΗΤΙΚΑ", c("GR| ΑΘΛΗΤΙΚΑ ᴴᴰ"))
        assertEquals("little pictures go: there is a sign of our own", "" to "Football", c("⚽ FOOTBALL ⚽"))
        assertEquals("UK" to "UK Sport", c("★ UK SPORT ★"))
        assertEquals("" to "+18", c("+18"))
        assertEquals("" to "★★★", c("★★★"))
        assertEquals("NG", Names.flag(Names.pin(Names.category("AFR| NIGERIA"))))
        assertEquals("AR is Arabic", "AR", Names.flag(Names.pin(Names.category("LA - ARGENTINA"))))
        assertEquals("AR", Names.flag(c("🇦🇷 FUTBOL").first))
        assertEquals("AFR", Names.pin(Names.category("AFR| KIDS")))
        assertEquals("only categories: a film may be named after a country", "", Names.film("Australia - The Movie (2008)").place)
    }

    /** What a package is sold as is never left out, wherever the provider puts it. */
    @Test fun vipIsAlwaysSaid() {
        Locale.setDefault(Locale.UK)
        fun c(name: String) = Names.category(name).let { Triple(it.place, it.title, it.land) }
        assertEquals(Triple("VIP", "VIP UK Sport", "UK"), c("VIP| UK: SPORT"))
        assertEquals(Triple("VIP", "VIP UK Sport", "UK"), c("VIP | UK | SPORT"))
        assertEquals(Triple("VIP", "VIP UK Sport", "UK"), c("VIP| UK SPORT ᴴᴰ/ᴿᴬᵂ"))
        assertEquals(Triple("VIP", "VIP UK Sport", "UK"), c("VIP UK SPORT"))
        assertEquals(Triple("VIP", "VIP UK Sport", "UK"), c("VIP - UK SPORT"))
        assertEquals(Triple("VIP", "VIP UK Sport", "UK"), c("⭐ VIP UK SPORT ⭐"))
        assertEquals(Triple("VIP", "VIP Sport", ""), c("VIP| SPORT"))
        assertEquals(Triple("VIP", "VIP Sport", ""), c("[VIP] SPORT"))
        assertEquals(Triple("VIP", "VIP Sport", ""), c("ⱽᴵᴾ| SPORT"))
        assertEquals(Triple("VIP", "VIP", ""), c("VIP"))
        assertEquals(Triple("VIP", "VIP", ""), c("##### VIP #####"))
        assertEquals(Triple("VIP", "VIP UK", "UK"), c("VIP UK"))
        assertEquals(Triple("VIP", "VIP 4K Ultra HD", ""), c("VIP| ᵁᴴᴰ ³⁸⁴⁰ᴾ"))
        assertEquals(Triple("VIP", "VIP PPV Events", ""), c("VIP| PPV EVENTS"))
        assertEquals("after a country it stays with the country", Triple("UK", "Sport VIP", ""), c("UK| SPORT ⱽᴵᴾ"))
        assertEquals(Triple("UK", "Sport VIP", ""), c("UK| SPORT ⱽᴵᴾ ᴴᴰ/ᴿᴬᵂ"))
        assertEquals(Triple("UK", "Sport VIP", ""), c("UK| SPORT ᴿᴬᵂ/ⱽᴵᴾ"))
        assertEquals(Triple("UK", "VIP Sport", ""), c("UK| VIP SPORT"))
        assertEquals(Triple("UK", "VIP Sport", ""), c("UK| VIP| SPORT"))
        assertEquals(Triple("UK", "VIP Sport", ""), c("UK-VIP| SPORT"))
        assertEquals(Triple("UK", "UK VIP Sport", ""), c("UK VIP SPORT"))
        assertEquals(Triple("UK", "UK Sport VIP", ""), c("UK SPORT VIP"))
        assertEquals("UK" to "VIP HD RAW", c("UK| ⱽᴵᴾ ᴴᴰ/ᴿᴬᵂ").let { it.first to it.second })
        assertEquals(Triple("UK", "PPV Boxing", ""), c("PPV| UK: BOXING"))
        assertEquals(Triple("PPV", "Events", ""), c("PPV| EVENTS"))
        assertEquals(Triple("24/7", "Shows", ""), c("24/7| SHOWS"))
        assertEquals("a word like any other", Triple("", "Vipers", ""), c("Vipers"))
        assertEquals("GB", Names.flag(Names.pin(Names.category("VIP| UK SPORT"))))
        assertEquals(listOf("VIP"), Names.channel("VIP| UK: CITY ONE").tags)
        assertEquals("CITY ONE", Names.channel("VIP| UK: CITY ONE").title)
        assertEquals("VIP 4K", Names.channel("UK| CITY ONE ᵁᴴᴰ ⱽᴵᴾ").mark)
        assertEquals("4K", Names.channel("UK| CITY ONE ᵁᴴᴰ").mark)
        assertEquals("VIP", Names.channel("UK| ⱽᴵᴾ").title)
        assertNull(Names.channel("UK| CITY ONE").mark)
    }

    /** Providers dress letters up in every way there is. */
    @Test fun vipInFancyDress() {
        Locale.setDefault(Locale.UK)
        fun c(name: String) = Names.category(name).let { Triple(it.place, it.title, it.land) }
        for (vip in listOf("VIP", "Vip", "V.I.P", "V.I.P.", "V I P", "V-I-P", "ⱽᴵᴾ", "ᵛᶦᵖ", "ᵛⁱᵖ", "ᴠɪᴘ", "🆅🅸🅿", "🆅 🅸 🅿", "🅅🄸🄿", "🅥🅘🅟", "Ⓥ︎ⒾⓅ".replace("\uFE0E", ""), "ⓥⓘⓟ", "ＶＩＰ", "𝐕𝐈𝐏", "𝗩𝗜𝗣",
            "𝗏𝗂𝗉", "𝙑𝙄𝙋", "𝚅𝙸𝙿", "𝕍𝕀ℙ", "𝒱ℐ𝒫", "𝖁𝕴𝕻", "🇻🇮🇵", "🇻 🇮 🇵", "🆅🅸🅿\uFE0F")) {
            assertEquals(vip, Triple("VIP", "VIP UK Sport", "UK"), c("$vip | UK SPORT"))
            assertEquals(vip, Triple("VIP", "VIP UK Sport", "UK"), c("$vip UK SPORT"))
            assertEquals(vip, Triple("VIP", "VIP UK Sport", "UK"), c("★ $vip ★ UK SPORT".replace("★ UK", "UK")))
            assertEquals(vip, Triple("VIP", "VIP", ""), c("★ $vip ★"))
            assertTrue(vip, c("UK | SPORT $vip").let { it.first == "UK" && it.second.uppercase().endsWith("SPORT VIP") })
            assertTrue(vip, Names.isVip("UK | SPORT $vip") && Names.isVip(vip))
            assertTrue("$vip is found by its letters", Finder("vip").matches("UK $vip Sport") || vip.length > 3 && !vip[1].isLetterOrDigit())
        }
        assertEquals(Triple("VIP", "VIP+ UK", "UK"), c("VIP+ UK"))
        assertEquals(Triple("VIP", "VVIP UK Sport", "UK"), c("VVIP UK SPORT"))
        assertEquals("no country has it", Triple("VIP", "Super VIP", ""), c("SUPER VIP"))
        assertEquals(Triple("VIP", "Sport VIP", ""), c("SPORT ⱽᴵᴾ"))
        assertEquals(Triple("VIP", "Gold VIP Cinema", ""), c("GOLD VIP CINEMA"))
        assertTrue(!Names.isVip("Vipers") && !Names.isVip("UK| SPORT") && !Names.isVip("TV I PLAYER"))
        // The rest of a name comes out of its dress too, and flags stay flags.
        assertEquals("UK" to "Sport", c("🇬🇧 𝗦𝗣𝗢𝗥𝗧").let { it.first to it.second })
        assertEquals(listOf("4K"), Names.channel("UK| 𝗖𝗜𝗧𝗬 𝟭 🆄🅷🅳").tags)
        assertEquals("CITY 1", Names.channel("UK| 𝗖𝗜𝗧𝗬 𝟭 🆄🅷🅳").title)
        assertEquals("Sky one", Names.channel("𝗦𝗸𝘆 𝗼𝗻𝗲").title)
        for (s in listOf("🇬🇧", "№ 1 ™", "20℃", "Kış", "ΕΛΛΑΔΑ", "日本", "🎬 ⭐", "العربية", "")) assertEquals(s, Names.letters(s))
        assertEquals("ABCDEFGHIJKLMNOPQRSTUVWXYZ", Names.letters("𝒜ℬ𝒞𝒟ℰℱ𝒢ℋℐ𝒥𝒦ℒℳ𝒩𝒪𝒫𝒬ℛ𝒮𝒯𝒰𝒱𝒲𝒳𝒴𝒵"))
        assertEquals("ABCDEFGHIJKLMNOPQRSTUVWXYZ", Names.letters("𝔸𝔹ℂ𝔻𝔼𝔽𝔾ℍ𝕀𝕁𝕂𝕃𝕄ℕ𝕆ℙℚℝ𝕊𝕋𝕌𝕍𝕎𝕏𝕐ℤ"))
        assertEquals("ABCDEFGHIJKLMNOPQRSTUVWXYZ", Names.letters("𝔄𝔅ℭ𝔇𝔈𝔉𝔊ℌℑ𝔍𝔎𝔏𝔐𝔑𝔒𝔓𝔔ℜ𝔖𝔗𝔘𝔙𝔚𝔛𝔜ℨ"))
        assertEquals("abcdefghijklmnopqrstuvwxyz", Names.letters("𝒶𝒷𝒸𝒹ℯ𝒻ℊ𝒽𝒾𝒿𝓀𝓁𝓂𝓃ℴ𝓅𝓆𝓇𝓈𝓉𝓊𝓋𝓌𝓍𝓎𝓏"))
        assertEquals("0123456789", Names.letters("𝟎𝟏𝟐𝟑𝟒𝟓𝟔𝟕𝟖𝟗"))
    }

    @Test fun vipPackagesStandTogetherInFront() {
        Locale.setDefault(Locale.UK)
        val names = listOf("UK", "US", "NL").flatMap { p -> listOf("SPORT", "NEWS", "KIDS", "MOVIES").map { "$p| $it" } } + listOf("VIP| UK: NEWS", "UK| SPORT ⱽᴵᴾ", "VIP| MOVIES", "UK| SPORT ᵁᴴᴰ")
        val t = CategoryTree(names)
        fun titles(t: CategoryTree, i: Int) = t.branches[i].groups.map { t.title(it, t.branches[i]) }
        assertEquals(listOf("VIP", "UK", "US", "NL"), t.branches.map { it.place })
        assertEquals("VIP", t.branches[0].title)
        assertEquals("below VIP it needn't be said again, and a country's own says whose it is", listOf("UK News", "UK Sport", "Movies"), titles(t, 0))
        assertEquals("anywhere else it is", listOf("VIP UK News", "Sport VIP", "VIP Movies"), t.branches[0].groups.map { Tidy.group(it).title })
        assertEquals("found with its country too, and two of the same name are told apart", listOf("Sport", "News", "Kids", "Movies", "Sport VIP", "Sport 4K"), titles(t, 1))
        assertEquals("nothing is lost", names.toSet(), t.branches.flatMap { it.groups }.toSet())
        assertEquals("VIP", t.branchOf("UK| SPORT ⱽᴵᴾ")?.place)
        assertEquals("one VIP package opens at once", "VIP Movies", CategoryTree(names - "VIP| UK: NEWS" - "UK| SPORT ⱽᴵᴾ").branches[0].title)
        val one = CategoryTree(names - "VIP| UK: NEWS" - "VIP| MOVIES")
        assertEquals("but not when it's a country's as well: the same line can't be there twice", "VIP" to null, one.branches[0].let { it.title to it.only })
        assertEquals(listOf("UK Sport"), titles(one, 0))
        val same = CategoryTree(names + "VIP| UK: SPORT")
        assertEquals("the country's own says VIP when there's another one", listOf("UK News", "UK Sport VIP", "Movies", "UK Sport"), titles(same, 0))
        val twice = CategoryTree(names + "VIP| UK SPORT" + "VIP| UK: SPORT")
        assertEquals("the provider's own names, when nothing else tells them apart", listOf("UK News", "UK| Sport ⱽᴵᴾ", "Movies", "VIP| UK Sport", "VIP| UK: Sport"), titles(twice, 0))
        // Every VIP package of a provider that puts the country first
        val mine = CategoryTree(listOf("UK", "US", "NL").flatMap { p -> listOf("SPORT ᴴᴰ", "NEWS", "KIDS", "SPORT ⱽᴵᴾ", "CINEMA ⱽᴵᴾ ᴴᴰ/ᴿᴬᵂ").map { "$p| $it" } } + "UK| ⱽᴵᴾ")
        assertEquals(listOf("VIP", "UK", "US", "NL"), mine.branches.map { it.place })
        assertEquals(listOf("UK Sport", "UK Cinema", "US Sport", "US Cinema", "NL Sport", "NL Cinema", "United Kingdom"), titles(mine, 0))
        assertEquals(listOf("Sport", "News", "Kids", "Sport VIP", "Cinema VIP", "VIP"), titles(mine, 1))
        val all = CategoryTree(names.filter { "VIP" !in it && "ⱽᴵᴾ" !in it }.map { "VIP| $it" } + "Local")
        assertEquals("where everything is VIP, countries say more", listOf("UK", "US", "NL", ""), all.branches.map { it.place })
        assertEquals("VIP UK Sport", all.title("VIP| UK| SPORT", all.branches[0]).removeSuffix(" 4K"))
        val few = CategoryTree(listOf("VIP| SPORT", "SPORT", "NEWS", "NEWS ᴴᴰ"))
        assertTrue(few.flat)
        assertEquals(listOf("VIP Sport", "Sport", "News", "News HD"), few.groups.map { few.title(it) })
        assertTrue("one country with a few VIP packages stays one list", CategoryTree((1..12).map { "UK| SPORT $it" } + "UK| SPORT ⱽᴵᴾ").flat)
    }

    @Test fun oneCategoryOpensAtOnce() {
        Locale.setDefault(Locale.UK)
        val names = listOf("4K| ᵁᴴᴰ ³⁸⁴⁰ᴾ") + listOf("SPORT", "NEWS", "KIDS", "MOVIES").map { "UK| $it" } + listOf("US| SPORT", "USA - LOCALS", "CY| GENERAL", "MT| MALTA", "XXX| ADULTS", "EVENTS", "UK| MUSIC")
        val t = CategoryTree(names)
        assertFalse(t.flat)
        assertEquals("in the playlist's order", listOf("4K Ultra HD", "United Kingdom", "United States", "Cyprus", "Malta", "XXX Adults", "Events"), t.branches.map { it.title })
        assertEquals(listOf("4K| ᵁᴴᴰ ³⁸⁴⁰ᴾ", null, null, "CY| GENERAL", "MT| MALTA", "XXX| ADULTS", "EVENTS"), t.branches.map { it.only })
        assertEquals("one country, two codes", listOf("US| SPORT", "USA - LOCALS"), t.branches[2].groups)
        assertEquals("nothing is lost", names.toSet(), t.branches.flatMap { it.groups }.toSet())
        val many = CategoryTree(names + names.filter { it.startsWith("UK") }.map { it.replace("UK", "NL") } + (1..12).map { "Extra $it" })
        assertEquals("many without a country go together at the end", "Other", many.branches.last().title)
        assertEquals(14, many.branches.last().groups.size)
    }

    /** Whatever a provider writes, nothing stops the app. */
    @Test fun anyNameAtAll() {
        val r = java.util.Random(5)
        val bits = listOf("UK", "US", "VIP", "V.I.P", "ⱽᴵᴾ", "🆅🅸🅿", "🇬🇧", "🇬", "|", "| ", ": ", " - ", "-", "–", "(", ")", "[", "]", "( )", "()", "[]", "(LIVE EVENT)", "(", "###", "#", "★", "⚽", "\uFE0F", "\u200D", " ", "  ", "\u00A0", "\t", "4K", "ᵁᴴᴰ", "³⁸⁴⁰ᴾ", "HD/RAW", "/", "HD", "HEVC", "24/7", "PPV", "SPORT", "One", "é", "Ä", "日本", "عربي", "(2024)", "[1999]", "(", "S01E02", "+", "&", ".", ",", "'", "\"", "\uD83D", "\uDC00", "0", "12", "GREECE", "EX-YU", "EN", "AR|", "_", "*", "•", "▎", "►")
        repeat(200_000) {
            val n = buildString { repeat(r.nextInt(8)) { append(bits[r.nextInt(bits.size)]) } }
            try {
                Names.channel(n); Names.category(n); Names.isHeading(n); Names.isVip(n); Names.saysWhere(n); Names.letters(n); Names.simple(n)
                Tidy.film(n); Tidy.channel(n); Tidy.group(n); EpgMatcher.normalize(n); Finder(n).rank(n); Finder(n).matches("UK| SPORT"); Names.pin(Names.category(n)); Names.withoutVip(Names.category(n)); Names.country(n)
                M3uParser.parse("#EXTM3U\n#EXTINF:-1 tvg-name=\"$n\" group-title=\"$n\",$n\nhttp://h/live/$n.ts\n$n").let { M3uParser.toLibrary("p", it) }
            } catch (e: Throwable) { throw AssertionError("'$n': $e", e) }
        }
    }
}
