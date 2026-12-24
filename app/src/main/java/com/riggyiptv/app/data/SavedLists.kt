package com.riggyiptv.app.data

import android.content.Context
import android.util.Base64
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.security.SecureRandom
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import javax.crypto.Cipher
import javax.crypto.CipherInputStream
import javax.crypto.CipherOutputStream
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * The provider's lists as they were last received, so the app opens at once the next time.
 *
 * Playlist addresses contain the login, so the files are encrypted. The Android Keystore is far too slow
 * for lists of tens of megabytes on a TV stick; it protects a random key kept in [SecureStore], and that
 * key encrypts the files. They live in the cache folder: losing one only means a slower start.
 */
class SavedLists(context: Context, private val store: SecureStore) {
    private val dir = File(context.cacheDir, "catalogue")

    private val key: SecretKeySpec by lazy {
        val saved = store.read(KEY)?.let { runCatching { Base64.decode(it, Base64.NO_WRAP) }.getOrNull() }?.takeIf { it.size == 16 }
        val bytes = saved ?: ByteArray(16).also { SecureRandom().nextBytes(it); store.write(KEY, Base64.encodeToString(it, Base64.NO_WRAP)) }
        SecretKeySpec(bytes, "AES")
    }

    private fun file(playlistId: String, name: String) = File(dir, "$playlistId-$name")

    private fun cipher(mode: Int, iv: ByteArray) = Cipher.getInstance("AES/CTR/NoPadding").apply { init(mode, key, IvParameterSpec(iv)) }

    /** Milliseconds since the list was saved, or null when there isn't one. */
    fun age(playlistId: String, name: String): Long? =
        file(playlistId, name).lastModified().takeIf { it > 0 }?.let { (System.currentTimeMillis() - it).coerceAtLeast(0) }

    fun open(playlistId: String, name: String): InputStream? = runCatching {
        val raw = BufferedInputStream(file(playlistId, name).inputStream(), 64 * 1024)
        val iv = ByteArray(16)
        var n = 0
        while (n < 16) { val r = raw.read(iv, n, 16 - n); if (r < 0) error("short file"); n += r }
        GZIPInputStream(CipherInputStream(raw, cipher(Cipher.DECRYPT_MODE, iv)), 64 * 1024)
    }.getOrNull()

    fun delete(playlistId: String) { dir.listFiles()?.filter { it.name.startsWith("$playlistId-") }?.forEach { it.delete() } }
    fun deleteAll() { dir.deleteRecursively() }

    /** A copy of a list being received. Trouble with saving (a full device, say) never disturbs the loading. */
    inner class Copy(private val playlistId: String, private val name: String) {
        private val part = File(dir, "$playlistId-$name.${System.nanoTime()}.part")
        private var out: OutputStream? = runCatching {
            dir.mkdirs()
            val iv = ByteArray(16).also { SecureRandom().nextBytes(it) }
            val c = cipher(Cipher.ENCRYPT_MODE, iv)
            val raw = BufferedOutputStream(part.outputStream(), 64 * 1024)
            raw.write(iv)
            GZIPOutputStream(CipherOutputStream(raw, c), 64 * 1024)
        }.getOrNull()

        fun write(b: ByteArray, off: Int, n: Int) {
            try { out?.write(b, off, n) } catch (_: Exception) { drop() }
        }

        /** Keeps the copy in place of the previous one. */
        fun keep() {
            val o = out ?: return
            out = null
            val ok = runCatching { o.close() }.isSuccess
            if (!ok || !part.renameTo(file(playlistId, name))) part.delete()
        }

        fun drop() {
            runCatching { out?.close() }
            out = null
            part.delete()
        }
    }

    /** Passes [input] on while writing everything read to [copy]. */
    class Tee(private val input: InputStream, private val copy: SavedLists.Copy) : InputStream() {
        private val one = ByteArray(1)
        override fun read(): Int = if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xFF
        override fun read(b: ByteArray, off: Int, len: Int): Int = input.read(b, off, len).also { if (it > 0) copy.write(b, off, it) }
        override fun available() = input.available()
        override fun close() = input.close()
    }

    private companion object { const val KEY = "lists-key" }
}
