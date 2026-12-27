package com.riggyiptv.app.core

import java.security.MessageDigest
import java.security.SecureRandom

/** Four figures that keep children from bringing back what's been hidden. Only their mark is kept, never the figures. */
object Pin {
    const val LONG = 4
    private fun mark(salt: String, code: String) = MessageDigest.getInstance("SHA-256").digest("$salt:$code".toByteArray()).joinToString("") { "%02x".format(java.util.Locale.US, it.toInt() and 255) }

    fun seal(code: String): String {
        val salt = ByteArray(12).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(java.util.Locale.US, it.toInt() and 255) }
        return "$salt:${mark(salt, code)}"
    }

    fun fits(code: String, sealed: String): Boolean = sealed.contains(':') && mark(sealed.substringBefore(':'), code) == sealed.substringAfter(':')
}
