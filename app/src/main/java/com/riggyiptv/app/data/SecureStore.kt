package com.riggyiptv.app.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Encrypted key/value storage. Values are AES-256-GCM encrypted with a key that never leaves the
 * Android Keystore, then saved in private SharedPreferences (excluded from backups).
 */
class SecureStore(context: Context) {
    private val prefs = context.getSharedPreferences("riggyiptv_secure_store", Context.MODE_PRIVATE)
    private val alias = "riggyiptv_aes_key_v1"

    /** True when saved data exists but can't be decrypted (for example the Keystore key was reset). */
    @Volatile var unlockFailed: Boolean = false
        private set

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(cipher.iv + encrypted, Base64.NO_WRAP)
    }

    private fun decrypt(value: String): String {
        val bytes = Base64.decode(value, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
        return String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
    }

    @Synchronized
    fun read(name: String): String? {
        val raw = prefs.getString(name, null) ?: return null
        return try {
            decrypt(raw)
        } catch (_: Exception) {
            unlockFailed = true
            null
        }
    }

    /** Throws if the device's Keystore can't encrypt; callers report that to the user. */
    @Synchronized
    fun write(name: String, value: String) {
        prefs.edit().putString(name, encrypt(value)).apply()
    }

    @Synchronized
    fun clearAll() {
        prefs.edit().clear().apply()
        runCatching { KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(alias) }
        unlockFailed = false
    }
}
