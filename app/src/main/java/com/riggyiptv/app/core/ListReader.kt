package com.riggyiptv.app.core

import java.io.InputStream

/**
 * A provider's list, read item by item and by the byte, with only the fields that are asked for. [JsonParser] makes
 * every field of every item, which for a hundred thousand channels and films is half a gigabyte of small things for a TV
 * to make and throw away. The same as JsonList.swift in the iPhone app.
 */
class ListReader(private val input: InputStream, wanted: Collection<String>) {
    private val names = wanted.toTypedArray()
    private val spelled = Array(names.size) { names[it].toByteArray(Charsets.UTF_8) }
    private var b = ByteArray(64 * 1024)
    private var i = 0
    private var n = 0

    /** The last word that was read: where it is, and whether it has anything but plain letters in it. */
    private var from = 0
    private var to = 0
    private var escaped = false
    private var plain = true
    private var scratch = ByteArray(256)
    /** Categories, years and kinds of file come again and again. */
    private val kept = arrayOfNulls<JsonValue.Str>(1024)

    private val fields = HashMap<String, JsonValue>(64)
    private val row = JsonValue.Obj(fields)

    /**
     * Calls [onItem] with each object in the list; what it gets is only good until the next one. A list whose items are
     * numbered, {"0": {…}, "2": {…}}, is one too. Anything else has no items.
     */
    fun read(onItem: (JsonValue) -> Unit) {
        // A mark some panels leave in front.
        if (next() == 0xEF) i += 3
        val open = next()
        if (open == -1) throw JsonException("Empty response")
        val numbered = open == '{'.code
        if (!numbered && open != '['.code) return
        val end = if (numbered) '}'.code else ']'.code
        i++
        if (next() == end) return
        while (true) {
            if (numbered) { expect('"'); token(); expect(':'); i++ }
            if (next() == '{'.code) { fields.clear(); item(); onItem(row) } else skip()
            when (val c = next()) {
                ','.code -> i++
                end -> return
                else -> throw unexpected(c)
            }
        }
    }

    private fun unexpected(c: Int) = JsonException(if (c == -1) "Unexpected end of data" else "Unexpected '${c.toChar()}'")
    /** The next one that isn't a space must be [c]; it's still there afterwards. */
    private fun expect(c: Char) { val x = next(); if (x != c.code) throw unexpected(x) }

    /** Reads on. What hasn't been used yet moves to the front and stays as it is. */
    private fun more(): Boolean {
        if (i > 0) { System.arraycopy(b, i, b, 0, n - i); n -= i; i = 0 }
        if (n == b.size) b = b.copyOf(n * 2)
        val r = input.read(b, n, b.size - n)
        if (r <= 0) return false
        n += r
        return true
    }

    /** The next byte that isn't a space, or -1 at the end. */
    private fun next(): Int {
        while (true) {
            while (i < n) {
                val c = b[i].toInt()
                if (c != 32 && c != 10 && c != 13 && c != 9) return c and 0xFF
                i++
            }
            if (!more()) return -1
        }
    }

    /** From one quote to the other, with everything between them in reach. */
    private fun token() {
        i++
        var k = i
        escaped = false
        plain = true
        while (true) {
            while (k < n) {
                val c = b[k].toInt()
                if (c == QUOTE) { from = i; to = k; i = k + 1; return }
                if (c == SLASH) { escaped = true; k += 2 } else { if (c < 0) plain = false; k++ }
            }
            val ahead = k - i
            if (!more()) throw unexpected(-1)
            k = i + ahead
        }
    }

    private fun item() {
        i++
        if (next() == '}'.code) { i++; return }
        while (true) {
            expect('"')
            token()
            val name = wantedName()
            expect(':')
            i++
            if (name != null) { val v = value(); if (v !== JsonValue.Null) fields[name] = v } else skip()
            when (val c = next()) {
                ','.code -> i++
                '}'.code -> { i++; return }
                else -> throw unexpected(c)
            }
        }
    }

    private fun wantedName(): String? {
        val size = to - from
        outer@ for (w in spelled.indices) {
            val s = spelled[w]
            if (s.size != size) continue
            for (k in 0 until size) if (s[k] != b[from + k]) continue@outer
            return names[w]
        }
        return null
    }

    private fun value(): JsonValue = when (val c = next()) {
        QUOTE -> { token(); word() }
        '{'.code -> {
            val map = LinkedHashMap<String, JsonValue>()
            i++
            if (next() == '}'.code) i++ else while (true) {
                expect('"')
                token()
                val name = text()
                expect(':')
                i++
                map[name] = value()
                when (val d = next()) { ','.code -> i++; '}'.code -> { i++; break }; else -> throw unexpected(d) }
            }
            JsonValue.Obj(map)
        }
        '['.code -> {
            val list = ArrayList<JsonValue>(4)
            i++
            if (next() == ']'.code) i++ else while (true) {
                list += value()
                when (val d = next()) { ','.code -> i++; ']'.code -> { i++; break }; else -> throw unexpected(d) }
            }
            JsonValue.Arr(list)
        }
        -1 -> throw unexpected(-1)
        else -> {
            bare()
            val t = String(b, from, to - from, Charsets.ISO_8859_1)
            when {
                t == "null" -> JsonValue.Null
                t == "true" -> JsonValue.Bool(true)
                t == "false" -> JsonValue.Bool(false)
                t.isNotEmpty() && t.all { it in '0'..'9' || it == '-' || it == '+' || it == '.' || it == 'e' || it == 'E' } -> JsonValue.Num(t)
                else -> throw unexpected(c)
            }
        }
    }

    /** A number or a word without quotes. */
    private fun bare() {
        var k = i
        while (true) {
            while (k < n) {
                val c = b[k].toInt()
                if (c == ','.code || c == '}'.code || c == ']'.code || c in 0..32) { from = i; to = k; i = k; return }
                k++
            }
            val ahead = k - i
            if (!more()) { from = i; to = n; i = n; return }
            k = i + ahead
        }
    }

    private fun skip() {
        when (val c = next()) {
            QUOTE -> pass()
            '{'.code, '['.code -> {
                var depth = 0
                while (true) {
                    if (i >= n && !more()) throw unexpected(-1)
                    when (b[i].toInt()) {
                        QUOTE -> { pass(); continue }
                        '{'.code, '['.code -> depth++
                        '}'.code, ']'.code -> if (--depth == 0) { i++; return }
                    }
                    i++
                }
            }
            -1 -> throw unexpected(-1)
            else -> { bare(); if (from == to) throw unexpected(c) }
        }
    }

    /** Past a word that nobody wants; it needn't be in reach as a whole. */
    private fun pass() {
        i++
        while (true) {
            while (i < n) {
                val c = b[i].toInt()
                if (c == QUOTE) { i++; return }
                if (c == SLASH) i++
                i++
            }
            // The letter after a backslash may be among the ones that are still to come.
            val over = i - n
            i = n
            if (!more()) throw unexpected(-1)
            i += over
        }
    }

    private fun word(): JsonValue {
        val size = to - from
        if (escaped || !plain || size > 14) return JsonValue.Str(text())
        var h = size
        for (k in from until to) h = h * 31 + b[k]
        val slot = (h xor (h ushr 10)) and 1023
        val old = kept[slot]
        if (old != null && old.value.length == size) {
            var k = 0
            while (k < size && old.value[k].code == b[from + k].toInt()) k++
            if (k == size) return old
        }
        return JsonValue.Str(text()).also { kept[slot] = it }
    }

    private fun text(): String {
        if (!escaped) return String(b, from, to - from, if (plain) Charsets.ISO_8859_1 else Charsets.UTF_8)
        var s = scratch
        if (s.size < to - from) { s = ByteArray((to - from) * 2); scratch = s }
        // What's written with a backslash is never shorter than what it stands for.
        var o = 0
        var k = from
        while (k < to) {
            val c = b[k]
            if (c.toInt() != SLASH || k + 1 >= to) { s[o++] = c; k++; continue }
            val e = b[k + 1].toInt()
            k += 2
            when (e.toChar()) {
                'n' -> s[o++] = 10
                't' -> s[o++] = 9
                'r' -> s[o++] = 13
                'b' -> s[o++] = 8
                'f' -> s[o++] = 12
                'u' -> {
                    var u = four(k)
                    if (u < 0) continue
                    k += 4
                    // Two of them make one letter beyond the first 65,536.
                    if (u in 0xD800..0xDBFF && k + 1 < to && b[k].toInt() == SLASH && b[k + 1].toInt() == 'u'.code) {
                        val low = four(k + 2)
                        if (low in 0xDC00..0xDFFF) { u = 0x10000 + ((u - 0xD800) shl 10) + (low - 0xDC00); k += 6 }
                    }
                    if (u in 0xD800..0xDFFF) u = 0xFFFD
                    when {
                        u < 0x80 -> s[o++] = u.toByte()
                        u < 0x800 -> { s[o++] = (0xC0 or (u shr 6)).toByte(); s[o++] = (0x80 or (u and 63)).toByte() }
                        u < 0x10000 -> { s[o++] = (0xE0 or (u shr 12)).toByte(); s[o++] = (0x80 or (u shr 6 and 63)).toByte(); s[o++] = (0x80 or (u and 63)).toByte() }
                        else -> { s[o++] = (0xF0 or (u shr 18)).toByte(); s[o++] = (0x80 or (u shr 12 and 63)).toByte(); s[o++] = (0x80 or (u shr 6 and 63)).toByte(); s[o++] = (0x80 or (u and 63)).toByte() }
                    }
                }
                else -> s[o++] = e.toByte()
            }
        }
        return String(s, 0, o, Charsets.UTF_8)
    }

    private fun four(at: Int): Int {
        if (at + 4 > to) return -1
        var u = 0
        for (k in at until at + 4) { val d = Character.digit(b[k].toInt().toChar(), 16); if (d < 0) return -1; u = u shl 4 or d }
        return u
    }

    private companion object {
        const val QUOTE = '"'.code
        const val SLASH = '\\'.code
    }
}
