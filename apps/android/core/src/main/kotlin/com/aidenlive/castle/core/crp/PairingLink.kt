package com.aidenlive.castle.core.crp

/**
 * `castle://pair?r=<receiverId>&h=<host>&p=<port>&c=<code>&n=<name>` (crp-v1.md #3.2).
 * Values are RFC 3986 percent-encoded; `+` is a literal plus, not a space.
 */
data class PairingLink(val receiverId: String, val host: String, val port: Int, val code: String, val name: String?) {
    fun toUri(): String {
        val parts = listOf("r" to receiverId, "h" to host, "p" to port.toString(), "c" to code) + (name?.let { listOf("n" to it) } ?: emptyList())
        return "castle://pair?" + parts.joinToString("&") { (k, v) -> "$k=${encode(v)}" }
    }

    companion object {
        private val HOST = Regex("^[A-Za-z0-9.:\\-\\[\\]]{1,253}$")

        /** Returns null when the link is not a well-formed Castle pairing link. */
        fun parse(uri: String): PairingLink? {
            val trimmed = uri.trim()
            if (!trimmed.startsWith("castle://pair", ignoreCase = true)) return null
            val q = trimmed.substringAfter('?', "")
            if (q.isEmpty()) return null
            val params = HashMap<String, String>()
            for (pair in q.split('&')) {
                if (pair.isEmpty()) continue
                val k = pair.substringBefore('=')
                val v = decode(pair.substringAfter('=', "")) ?: return null
                params.putIfAbsent(k, v)
            }
            val r = params["r"] ?: return null
            val h = params["h"] ?: return null
            val p = params["p"]?.toIntOrNull() ?: return null
            val c = params["c"] ?: return null
            if (codePoints(r) !in 1..64 || !Patterns.ID.matches(r)) return null
            if (!HOST.matches(h)) return null
            if (p !in 1..65535) return null
            if (!Patterns.CODE.matches(c)) return null
            val n = params["n"]?.takeIf { it.isNotBlank() }
            return PairingLink(r, h, p, c, n)
        }

        /** Strict RFC 3986 percent-decoding into UTF-8. Returns null on a malformed escape. */
        fun decode(s: String): String? {
            val out = java.io.ByteArrayOutputStream()
            var i = 0
            while (i < s.length) {
                val c = s[i]
                if (c == '%') {
                    if (i + 2 >= s.length) return null
                    val hex = s.substring(i + 1, i + 3)
                    if (!hex.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) return null
                    val h = hex.toInt(16)
                    out.write(h)
                    i += 3
                } else {
                    out.write(c.toString().toByteArray(Charsets.UTF_8))
                    i++
                }
            }
            val bytes = out.toByteArray()
            val decoder = Charsets.UTF_8.newDecoder()
            return try {
                decoder.decode(java.nio.ByteBuffer.wrap(bytes)).toString()
            } catch (_: java.nio.charset.CharacterCodingException) {
                null
            }
        }

        /** RFC 3986 unreserved characters pass through; everything else is %XX. */
        fun encode(s: String): String {
            val sb = StringBuilder()
            for (b in s.toByteArray(Charsets.UTF_8)) {
                val c = (b.toInt() and 0xff)
                val ch = c.toChar()
                if (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch == '-' || ch == '.' || ch == '_' || ch == '~') sb.append(ch)
                else sb.append('%').append("0123456789ABCDEF"[c ushr 4]).append("0123456789ABCDEF"[c and 15])
            }
            return sb.toString()
        }
    }
}
