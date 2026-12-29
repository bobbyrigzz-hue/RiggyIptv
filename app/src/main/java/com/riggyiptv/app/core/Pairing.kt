package com.riggyiptv.app.core

import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.interfaces.ECPrivateKey
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import java.security.spec.PKCS8EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * "Add from phone": each TV has its own identity. The QR code / link carries a private relay topic
 * and the TV's public key (in the URL fragment, which browsers never send to servers). The phone page
 * encrypts the playlist for that key (ECDH P-256 + HKDF-SHA256 + AES-256-GCM) and posts the ciphertext
 * to the relay; only this TV can decrypt it.
 */
data class PairingIdentity(
    /** Secret relay topic (also the "address" of this TV). */
    val topic: String,
    /** Short code shown to people, e.g. RIG-7K2Q-9XMD. */
    val deviceCode: String,
    val privateKeyPkcs8: ByteArray,
    /** Uncompressed P-256 point: 0x04 || X || Y (65 bytes). */
    val publicKeyRaw: ByteArray
) {
    override fun equals(other: Any?) = other is PairingIdentity && other.topic == topic
    override fun hashCode() = topic.hashCode()
}

data class RemotePlaylist(
    val type: String,
    val name: String,
    val server: String = "",
    val username: String = "",
    val password: String = "",
    val url: String = "",
    val epgUrl: String = "",
    /** The ids of what's a favourite on the phone, when it comes from the app there. */
    val favourites: Map<ContentKind, List<String>> = emptyMap(),
    /** The channels among them were put in this order there. */
    val ownOrder: Boolean = false
)

object Pairing {
    const val INFO = "riggyiptv-pairing-v1"
    private const val ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ" // no 0/O/1/I
    private val random = SecureRandom()

    fun generate(): PairingIdentity {
        val gen = KeyPairGenerator.getInstance("EC")
        gen.initialize(ECGenParameterSpec("secp256r1"), random)
        val kp = gen.generateKeyPair()
        val topicBytes = ByteArray(16).also { random.nextBytes(it) }
        val topic = "rgy" + topicBytes.joinToString("") { "%02x".format(it) }
        return PairingIdentity(topic, deviceCodeFor(topic), kp.private.encoded, rawPublicKey(kp.public as ECPublicKey))
    }

    fun deviceCodeFor(topic: String): String {
        val h = MessageDigest.getInstance("SHA-256").digest(topic.toByteArray())
        val chars = (0 until 8).map { ALPHABET[(h[it].toInt() and 0xFF) % ALPHABET.length] }.joinToString("")
        return "RIG-${chars.substring(0, 4)}-${chars.substring(4)}"
    }

    fun rawPublicKey(key: ECPublicKey): ByteArray {
        fun fixed(b: BigInteger): ByteArray {
            val bytes = b.toByteArray().dropWhile { it == 0.toByte() }.toByteArray()
            return ByteArray(32 - bytes.size) + bytes
        }
        return byteArrayOf(4) + fixed(key.w.affineX) + fixed(key.w.affineY)
    }

    /** Link for the QR code. Everything after '#' stays on the phone. */
    fun link(pageUrl: String, id: PairingIdentity): String =
        "$pageUrl#t=${id.topic}&k=${Base64Url.encode(id.publicKeyRaw)}&d=${id.deviceCode}"

    private fun privateKey(id: PairingIdentity): ECPrivateKey =
        KeyFactory.getInstance("EC").generatePrivate(PKCS8EncodedKeySpec(id.privateKeyPkcs8)) as ECPrivateKey

    private fun publicKeyFromRaw(raw: ByteArray, like: ECPrivateKey): ECPublicKey {
        if (raw.size != 65 || raw[0] != 4.toByte()) throw UserFacingException("The phone sent an invalid key.")
        val x = BigInteger(1, raw.copyOfRange(1, 33))
        val y = BigInteger(1, raw.copyOfRange(33, 65))
        return KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(ECPoint(x, y), like.params)) as ECPublicKey
    }

    fun hkdf(ikm: ByteArray, info: ByteArray, length: Int = 32): ByteArray {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(ByteArray(32), "HmacSHA256"))
        val prk = mac.doFinal(ikm)
        mac.init(SecretKeySpec(prk, "HmacSHA256"))
        val out = java.io.ByteArrayOutputStream()
        var t = ByteArray(0)
        var counter = 1
        while (out.size() < length) {
            mac.update(t); mac.update(info); mac.update(counter.toByte())
            t = mac.doFinal()
            out.write(t)
            counter++
        }
        return out.toByteArray().copyOf(length)
    }

    /** Decrypts a relay message {"v":1,"epk":..,"iv":..,"ct":..} into the playlist JSON text. */
    fun decrypt(id: PairingIdentity, message: String): String {
        val m = JsonValue.parse(message)
        if (m["v"].int(0) != 1) throw UserFacingException("Unsupported message version.")
        val epk = Base64Text.decode(m["epk"].str()) ?: throw UserFacingException("Invalid message.")
        val iv = Base64Text.decode(m["iv"].str()) ?: throw UserFacingException("Invalid message.")
        val ct = Base64Text.decode(m["ct"].str()) ?: throw UserFacingException("Invalid message.")
        val priv = privateKey(id)
        val agreement = KeyAgreement.getInstance("ECDH")
        agreement.init(priv)
        agreement.doPhase(publicKeyFromRaw(epk, priv), true)
        val key = hkdf(agreement.generateSecret(), INFO.toByteArray())
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(ct), Charsets.UTF_8)
    }

    /** Same scheme as the phone page; used by tests. */
    fun encryptFor(publicKeyRaw: ByteArray, plaintext: String): String {
        val gen = KeyPairGenerator.getInstance("EC")
        gen.initialize(ECGenParameterSpec("secp256r1"), random)
        val eph = gen.generateKeyPair()
        val tv = KeyFactory.getInstance("EC").generatePublic(
            ECPublicKeySpec(
                ECPoint(BigInteger(1, publicKeyRaw.copyOfRange(1, 33)), BigInteger(1, publicKeyRaw.copyOfRange(33, 65))),
                (eph.public as ECPublicKey).params
            )
        )
        val agreement = KeyAgreement.getInstance("ECDH")
        agreement.init(eph.private)
        agreement.doPhase(tv, true)
        val key = hkdf(agreement.generateSecret(), INFO.toByteArray())
        val iv = ByteArray(12).also { random.nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
        val ct = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        return jsonOf(
            "v" to 1, "epk" to Base64Url.encode(rawPublicKey(eph.public as ECPublicKey)),
            "iv" to Base64Url.encode(iv), "ct" to Base64Url.encode(ct)
        ).toJson()
    }

    fun parsePlaylist(json: String): RemotePlaylist {
        val o = JsonValue.parse(json)
        val type = o["type"].str().lowercase()
        if (type != "xtream" && type != "m3u") throw UserFacingException("The phone sent an unknown playlist type.")
        val r = RemotePlaylist(
            type = type,
            name = o["name"].str().trim().take(60),
            server = o["server"].str().trim(),
            username = o["username"].str().trim(),
            password = o["password"].str(),
            url = o["url"].str().trim(),
            epgUrl = o["epg"].str().trim(),
            favourites = listOf("live" to ContentKind.LIVE, "movie" to ContentKind.MOVIE, "series" to ContentKind.SERIES)
                .associate { (name, kind) -> kind to o["fav"][name].str().split(',').map { it.trim() }.filter { it.isNotEmpty() }.distinct().take(2_000) }.filterValues { it.isNotEmpty() },
            ownOrder = o["order"].bool(false)
        )
        if (type == "xtream" && (r.server.isBlank() || r.username.isBlank() || r.password.isBlank())) {
            throw UserFacingException("The phone sent an Xtream playlist without a server, username or password.")
        }
        if (type == "m3u" && !XtreamUrls.hasScheme(r.url)) throw UserFacingException("The phone sent an invalid playlist link.")
        return r
    }

    fun identityToJson(id: PairingIdentity, since: String): String = jsonOf(
        "topic" to id.topic, "code" to id.deviceCode,
        "priv" to Base64Url.encode(id.privateKeyPkcs8), "pub" to Base64Url.encode(id.publicKeyRaw), "since" to since
    ).toJson()

    fun identityFromJson(text: String): Pair<PairingIdentity, String>? {
        val o = runCatching { JsonValue.parse(text) }.getOrNull() ?: return null
        val priv = Base64Text.decode(o["priv"].str()) ?: return null
        val pub = Base64Text.decode(o["pub"].str()) ?: return null
        val topic = o["topic"].str().ifBlank { return null }
        return PairingIdentity(topic, o["code"].str().ifBlank { deviceCodeFor(topic) }, priv, pub) to o["since"].str()
    }
}

/** URL-safe base64 without padding (java.util.Base64 needs Android 8, too new for older Fire TVs). */
object Base64Url {
    private const val CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    fun encode(data: ByteArray): String {
        val sb = StringBuilder((data.size + 2) / 3 * 4)
        var i = 0
        while (i < data.size) {
            val b0 = data[i].toInt() and 0xFF
            val b1 = if (i + 1 < data.size) data[i + 1].toInt() and 0xFF else -1
            val b2 = if (i + 2 < data.size) data[i + 2].toInt() and 0xFF else -1
            sb.append(CHARS[b0 shr 2])
            sb.append(CHARS[((b0 and 3) shl 4) or (if (b1 >= 0) b1 shr 4 else 0)])
            if (b1 >= 0) sb.append(CHARS[((b1 and 15) shl 2) or (if (b2 >= 0) b2 shr 6 else 0)])
            if (b2 >= 0) sb.append(CHARS[b2 and 63])
            i += 3
        }
        return sb.toString()
    }
}
