package com.riggyiptv.app.data

import com.riggyiptv.app.core.JsonValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A message waiting for this TV on the relay (ciphertext only). */
data class RelayMessage(val id: String, val time: Long, val text: String)

/**
 * Reads messages for this TV from the public ntfy.sh relay. Messages are end-to-end encrypted by the
 * phone page; the relay only ever sees ciphertext. ntfy keeps messages for about 12 hours.
 */
class PairingRelay(private val baseUrl: String = "https://ntfy.sh") {
    suspend fun poll(topic: String, since: String): List<RelayMessage> = withContext(Dispatchers.IO) {
        val url = "$baseUrl/$topic/json?poll=1&since=${since.ifBlank { "12h" }}"
        Http.stream(url, readTimeoutMs = 20_000) { input ->
            input.bufferedReader(Charsets.UTF_8).lineSequence()
                .filter { it.isNotBlank() }
                .mapNotNull { line -> runCatching { JsonValue.parse(line) }.getOrNull() }
                .filter { it["event"].str() == "message" && it["message"].str().isNotBlank() }
                .map { RelayMessage(it["id"].str(), it["time"].long(), it["message"].str()) }
                .toList()
        }
    }
}
