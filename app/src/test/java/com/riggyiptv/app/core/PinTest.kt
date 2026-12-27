package com.riggyiptv.app.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PinTest {
    @Test fun onlyTheSameFiguresFit() {
        val a = Pin.seal("0420")
        assertTrue(Pin.fits("0420", a)); assertFalse(Pin.fits("420", a)); assertFalse(Pin.fits("0421", a)); assertFalse(Pin.fits("", a))
        assertFalse(a.contains("0420:")); assertNotEquals(a, Pin.seal("0420"))
        assertFalse(Pin.fits("0420", "")); assertFalse(Pin.fits("", ""))
    }
}
