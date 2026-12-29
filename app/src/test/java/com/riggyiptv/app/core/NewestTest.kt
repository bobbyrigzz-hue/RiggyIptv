package com.riggyiptv.app.core

import com.riggyiptv.app.data.Newest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class NewestTest {
    @Test fun whereThePageLeads() {
        assertEquals(Newest.Version("2.2.7", 250), Newest.parse("https://github.com/bobbyrigzz-hue/RiggyIptv/releases/tag/v2.2.7-build250"))
        assertEquals(Newest.Version("3.0", 1301), Newest.parse("/releases/tag/v3.0-build1301"))
        for (s in listOf("", "https://github.com/bobbyrigzz-hue/RiggyIptv/releases", "https://github.com/x/releases/tag/lg-1.0.1", "https://github.com/x/releases/tag/v2.2.7", "https://github.com/login?return_to=v2.2.7-build250x"))
            assertNull(s, Newest.parse(s))
    }

    @Test fun whereTheFileIs() {
        assertEquals("https://github.com/bobbyrigzz-hue/RiggyIptv/releases/download/v2.4.0-build328/RiggyIPTV.apk", Newest.file(Newest.Version("2.4.0", 328)))
    }
}
