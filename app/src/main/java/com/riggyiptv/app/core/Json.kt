package com.riggyiptv.app.core

import java.io.Reader
import java.io.StringReader

class JsonException(message: String) : Exception(message)

/**
 * The number that is written there, or nothing. Kotlin's own toDoubleOrNull runs a very long expression over the text
 * first: for the ratings of ninety thousand films that took a TV longer than reading them, and most of its memory.
 */
fun numberOf(text: String): Double? {
    var a = 0
    var b = text.length
    while (a < b && text[a] <= ' ') a++
    while (b > a && text[b - 1] <= ' ') b--
    if (a == b || b - a > 64) return null
    var any = false
    for (i in a until b) when (text[i]) { in '0'..'9' -> any = true; '.', '-', '+', 'e', 'E' -> Unit; else -> return null }
    if (!any) return null
    return try { java.lang.Double.parseDouble(if (a == 0 && b == text.length) text else text.substring(a, b)) } catch (_: NumberFormatException) { null }
}

/**
 * Small JSON tree. Accessors are deliberately lenient because Xtream Codes panels are
 * inconsistent: numbers arrive as strings, empty objects arrive as [] and fields go missing.
 */
sealed class JsonValue {
    object Null : JsonValue()
    data class Bool(val value: Boolean) : JsonValue()
    data class Num(val raw: String) : JsonValue()
    data class Str(val value: String) : JsonValue()
    class Arr(val items: List<JsonValue>) : JsonValue()
    class Obj(val fields: Map<String, JsonValue>) : JsonValue()

    operator fun get(key: String): JsonValue = (this as? Obj)?.fields?.get(key) ?: Null
    operator fun get(index: Int): JsonValue = (this as? Arr)?.items?.getOrNull(index) ?: Null

    /** Text form of a scalar value; [default] for null, objects and arrays. */
    fun str(default: String = ""): String = when (this) {
        is Str -> value
        is Num -> raw
        is Bool -> value.toString()
        else -> default
    }

    fun long(default: Long = 0L): Long = when (this) {
        is Num -> raw.toLongOrNull() ?: numberOf(raw)?.toLong() ?: default
        is Str -> value.trim().let { it.toLongOrNull() ?: numberOf(it)?.toLong() } ?: default
        is Bool -> if (value) 1L else 0L
        else -> default
    }

    fun int(default: Int = 0): Int = long(default.toLong()).toInt()

    fun double(default: Double = 0.0): Double = when (this) {
        is Num -> numberOf(raw) ?: default
        is Str -> numberOf(value) ?: default
        else -> default
    }

    fun bool(default: Boolean = false): Boolean = when (this) {
        is Bool -> value
        is Num -> raw != "0"
        is Str -> value == "1" || value.equals("true", ignoreCase = true)
        else -> default
    }

    val isNull: Boolean get() = this is Null

    /** Array items, or object values (some panels send numbered objects instead of arrays). */
    fun list(): List<JsonValue> = when (this) {
        is Arr -> items
        is Obj -> fields.values.toList()
        else -> emptyList()
    }

    fun entries(): Map<String, JsonValue> = (this as? Obj)?.fields ?: emptyMap()

    fun toJson(): String = StringBuilder().also { write(it) }.toString()

    private fun write(sb: StringBuilder) {
        when (this) {
            is Null -> sb.append("null")
            is Bool -> sb.append(value)
            is Num -> sb.append(raw)
            is Str -> writeString(sb, value)
            is Arr -> {
                sb.append('[')
                items.forEachIndexed { i, v -> if (i > 0) sb.append(','); v.write(sb) }
                sb.append(']')
            }
            is Obj -> {
                sb.append('{')
                var first = true
                for ((k, v) in fields) {
                    if (!first) sb.append(',')
                    first = false
                    writeString(sb, k); sb.append(':'); v.write(sb)
                }
                sb.append('}')
            }
        }
    }

    companion object {
        fun parse(text: String): JsonValue = JsonParser(StringReader(text)).readDocument()

        private fun writeString(sb: StringBuilder, s: String) {
            sb.append('"')
            for (c in s) {
                when (c) {
                    '"' -> sb.append("\\\"")
                    '\\' -> sb.append("\\\\")
                    '\n' -> sb.append("\\n")
                    '\r' -> sb.append("\\r")
                    '\t' -> sb.append("\\t")
                    '\b' -> sb.append("\\b")
                    '\u000C' -> sb.append("\\f")
                    else -> if (c < ' ') sb.append(String.format("\\u%04x", c.code)) else sb.append(c)
                }
            }
            sb.append('"')
        }
    }
}

/** Builds a JSON object from Kotlin values (String, Number, Boolean, null, JsonValue, List, Map). */
fun jsonOf(vararg pairs: Pair<String, Any?>): JsonValue.Obj =
    JsonValue.Obj(LinkedHashMap<String, JsonValue>().apply { pairs.forEach { (k, v) -> put(k, toJsonValue(v)) } })

fun toJsonValue(v: Any?): JsonValue = when (v) {
    null -> JsonValue.Null
    is JsonValue -> v
    is String -> JsonValue.Str(v)
    is Boolean -> JsonValue.Bool(v)
    is Int, is Long, is Short, is Byte -> JsonValue.Num(v.toString())
    is Number -> JsonValue.Num(v.toDouble().let { if (it.isFinite()) it.toString() else "0" })
    is Enum<*> -> JsonValue.Str(v.name)
    is Collection<*> -> JsonValue.Arr(v.map { toJsonValue(it) })
    is Map<*, *> -> JsonValue.Obj(LinkedHashMap<String, JsonValue>().apply { v.forEach { (k, x) -> put(k.toString(), toJsonValue(x)) } })
    else -> JsonValue.Str(v.toString())
}

/**
 * Streaming JSON reader. [streamArray] reads a top-level array one element at a time so that
 * very large Xtream catalogues never have to be held in memory as a single tree.
 */
class JsonParser(private val reader: Reader) {
    private val buf = CharArray(16 * 1024)
    private var pos = 0
    private var limit = 0

    private fun fill(): Boolean {
        if (pos < limit) return true
        val n = reader.read(buf, 0, buf.size)
        pos = 0
        limit = if (n > 0) n else 0
        return limit > 0
    }

    private fun peek(): Int = if (fill()) buf[pos].code else -1

    private fun next(): Char {
        if (!fill()) throw JsonException("Unexpected end of data")
        return buf[pos++]
    }

    private fun skipWs(): Int {
        while (true) {
            val c = peek()
            if (c == ' '.code || c == '\n'.code || c == '\r'.code || c == '\t'.code || c == 0xFEFF) pos++ else return c
        }
    }

    private fun expect(ch: Char) {
        val c = skipWs()
        if (c != ch.code) throw JsonException("Expected '$ch' but found ${describe(c)}")
        pos++
    }

    private fun describe(c: Int) = if (c == -1) "end of data" else "'${c.toChar()}'"

    /** Parses a complete document. Throws [JsonException] on empty or malformed input. */
    fun readDocument(): JsonValue {
        if (skipWs() == -1) throw JsonException("Empty response")
        val v = readValue()
        if (skipWs() != -1) throw JsonException("Unexpected data after JSON value")
        return v
    }

    /**
     * If the document is an array, calls [onItem] for each element and returns null.
     * Otherwise returns the parsed (non-array) document so the caller can inspect it.
     */
    fun streamArray(onItem: (JsonValue) -> Unit): JsonValue? {
        val c = skipWs()
        if (c == -1) throw JsonException("Empty response")
        if (c != '['.code) return readValue()
        pos++
        if (skipWs() == ']'.code) { pos++; return null }
        while (true) {
            onItem(readValue())
            when (val d = skipWs()) {
                ','.code -> pos++
                ']'.code -> { pos++; return null }
                else -> throw JsonException("Expected ',' or ']' but found ${describe(d)}")
            }
        }
    }

    fun readValue(): JsonValue {
        val c = skipWs()
        return when {
            c == -1 -> throw JsonException("Unexpected end of data")
            c == '{'.code -> readObject()
            c == '['.code -> readArray()
            c == '"'.code -> { pos++; JsonValue.Str(readStringBody()) }
            c == 't'.code -> { word("true"); JsonValue.Bool(true) }
            c == 'f'.code -> { word("false"); JsonValue.Bool(false) }
            c == 'n'.code -> { word("null"); JsonValue.Null }
            c == '-'.code || c in '0'.code..'9'.code -> JsonValue.Num(readNumber())
            else -> throw JsonException("Unexpected character ${describe(c)}")
        }
    }

    private fun word(w: String) {
        for (ch in w) if (next() != ch) throw JsonException("Invalid literal, expected $w")
    }

    private fun readNumber(): String {
        val sb = StringBuilder()
        while (true) {
            val c = peek()
            if (c == -1) break
            val ch = c.toChar()
            if (ch in '0'..'9' || ch == '-' || ch == '+' || ch == '.' || ch == 'e' || ch == 'E') { sb.append(ch); pos++ } else break
        }
        return sb.toString()
    }

    private fun readStringBody(): String {
        val sb = StringBuilder()
        while (true) {
            val ch = next()
            when (ch) {
                '"' -> return sb.toString()
                '\\' -> when (val e = next()) {
                    '"' -> sb.append('"')
                    '\\' -> sb.append('\\')
                    '/' -> sb.append('/')
                    'b' -> sb.append('\b')
                    'f' -> sb.append('\u000C')
                    'n' -> sb.append('\n')
                    'r' -> sb.append('\r')
                    't' -> sb.append('\t')
                    'u' -> {
                        val hex = CharArray(4) { next() }
                        val code = String(hex).toIntOrNull(16) ?: throw JsonException("Invalid unicode escape")
                        sb.append(code.toChar())
                    }
                    else -> sb.append(e)
                }
                else -> sb.append(ch)
            }
        }
    }

    private fun readObject(): JsonValue {
        expect('{')
        val map = LinkedHashMap<String, JsonValue>()
        if (skipWs() == '}'.code) { pos++; return JsonValue.Obj(map) }
        while (true) {
            expect('"')
            val key = readStringBody()
            expect(':')
            map[key] = readValue()
            when (val d = skipWs()) {
                ','.code -> pos++
                '}'.code -> { pos++; return JsonValue.Obj(map) }
                else -> throw JsonException("Expected ',' or '}' but found ${describe(d)}")
            }
        }
    }

    private fun readArray(): JsonValue {
        expect('[')
        val list = ArrayList<JsonValue>()
        if (skipWs() == ']'.code) { pos++; return JsonValue.Arr(list) }
        while (true) {
            list.add(readValue())
            when (val d = skipWs()) {
                ','.code -> pos++
                ']'.code -> { pos++; return JsonValue.Arr(list) }
                else -> throw JsonException("Expected ',' or ']' but found ${describe(d)}")
            }
        }
    }
}
