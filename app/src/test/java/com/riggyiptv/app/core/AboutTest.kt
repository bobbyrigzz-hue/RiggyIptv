package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

class AboutTest {
    private fun of(s: String) = About.of(JsonValue.parse(s))

    @Test fun whatAProviderTells() {
        val a = of("""{"plot":" One night. ","genre":"Sci-Fi, Thriller / Drama, Crime","cast":"Ava Morgan, Daniel Reyes,, Priya Shah","director":"Lena Hart","duration_secs":7440,"releasedate":"2025-03-14","mpaa_rating":"PG-13","backdrop_path":["https://image.tmdb.org/t/p/original/a.jpg","https://x/b.jpg"]}""")
        assertEquals(About("One night.", listOf("Sci-Fi", "Thriller", "Drama"), listOf("Ava Morgan", "Daniel Reyes", "Priya Shah"), "Lena Hart", "2h 4m", "PG-13", "2025", "https://image.tmdb.org/t/p/original/a.jpg"), a)
    }

    @Test fun nothingIsNothing() {
        assertEquals(About(), of("{}"))
        assertEquals(About(), of("[]"))
        assertEquals(About(), of("""{"plot":null,"genre":"N/A","cast":"","backdrop_path":[],"duration":"00:00:00","duration_secs":0,"releasedate":"","mpaa_rating":"NR","age":""}"""))
        assertEquals(About(), of("""{"backdrop_path":[""],"duration":"0","episode_run_time":"0","age":"0","genre":"null"}"""))
    }

    @Test fun twoVersionsOfAFilm() {
        val a = About("A night.", listOf("Drama"), listOf("Ava"), "Lena", "2h", "12", "2025", "http://p/wide.jpg", "dQw4w9WgXcQ")
        assertEquals(a, About().or(a)); assertEquals(a, a.or(About())); assertEquals(a, a.or(null))
        assertEquals(a.copy(runtime = "2h 1m", backdrop = "http://p/other.jpg"), About(runtime = "2h 1m", backdrop = "http://p/other.jpg").or(a))
    }

    @Test fun trailers() {
        for ((said, id) in listOf(
            "dQw4w9WgXcQ" to "dQw4w9WgXcQ", " https://www.youtube.com/watch?v=a-B_9Xyz123&t=5 " to "a-B_9Xyz123", "https://youtu.be/a-B_9Xyz123?si=x" to "a-B_9Xyz123",
            "https://www.youtube.com/embed/a-B_9Xyz123" to "a-B_9Xyz123", "http://m.youtube.com/watch?app=x&v=a-B_9Xyz123" to "a-B_9Xyz123",
            "" to "", "null" to "", "N/A" to "", "https://vimeo.com/123456789" to "", "tooshort" to "", "this is far too long to be one" to ""
        )) assertEquals(said, id, of("""{"youtube_trailer":"$said"}""").trailer)
        assertEquals("dQw4w9WgXcQ", of("""{"youtube_trailer":null,"trailer":"dQw4w9WgXcQ"}""").trailer)
    }

    @Test fun oneBackdropOrOnlyItsName() {
        assertEquals("http://p/b.jpg", of("""{"backdrop_path":"http://p/b.jpg"}""").backdrop)
        assertEquals("https://image.tmdb.org/t/p/w1280/abc.jpg", of("""{"backdrop_path":["","/abc.jpg"]}""").backdrop)
        assertEquals("", of("""{"backdrop_path":"/images/some/place.jpg"}""").backdrop)
        assertEquals("", of("""{"backdrop_path":{"x":1}}""").backdrop)
    }

    @Test fun howLongItIs() {
        for ((said, shown) in listOf("02:04:11" to "2h 4m", "01:00:00" to "1h", "00:48:00" to "48 min", "1:45" to "1h 45m", "48:30" to "48 min", "124" to "2h 4m", "124 min" to "2h 4m", "90 mins." to "1h 30m", "5400" to "1h 30m", "abc" to "", "1h 20m" to "1h 20m"))
            assertEquals(said, shown, of("""{"duration":"$said"}""").runtime)
        assertEquals("22 min", of("""{"episode_run_time":"22"}""").runtime)
        assertEquals("1h 1m", of("""{"duration_secs":"3661","duration":"99"}""").runtime)
    }

    @Test fun otherNamesForTheSame() {
        val a = of("""{"description":"D","actors":"A, B, C, D, E, F, G","releaseDate":"Released 14/03/1999","age":"16"}""")
        assertEquals("D", a.plot); assertEquals(5, a.cast.size); assertEquals("1999", a.year); assertEquals("16", a.age)
    }

    @Test fun aPictureAsLargeAsItIsShown() {
        val o = "https://image.tmdb.org/t/p/original/abc.jpg"
        assertEquals("https://image.tmdb.org/t/p/w342/abc.jpg", PosterSize.fit(o, 280))
        assertEquals("https://image.tmdb.org/t/p/w342/abc.jpg", PosterSize.fit("https://image.tmdb.org/t/p/w600_and_h900_bestv2/abc.jpg", 300))
        assertEquals("https://image.tmdb.org/t/p/w185/abc.jpg", PosterSize.fit(o, 190))
        assertEquals("https://image.tmdb.org/t/p/w1280/abc.jpg", PosterSize.fit(o, 1920))
        assertEquals("http://image.tmdb.org/t/p/w500/abc.jpg", PosterSize.fit("http://image.tmdb.org/t/p/w185/abc.jpg", 480))
        for (u in listOf("http://p/images/original/abc.jpg", "", "https://image.tmdb.org/t/p/")) assertSame(u, PosterSize.fit(u, 280).let { if (it == u) u else it })
        assertEquals(o, PosterSize.fit(o, 0))
    }
}
