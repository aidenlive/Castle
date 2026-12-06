package com.aidenlive.castle.core.links

import java.net.IDN
import java.util.Locale

/**
 * "Same link" for recent links and favourites (ADR 0014,
 * `packages/contracts/fixtures/links/`): scheme and host lower-cased, default port and
 * `#fragment` removed, tracking parameters removed, a bare `/` path removed. Only `http`
 * and `https` links are kept; anything else normalises to null.
 *
 * Follows the WHATWG URL parser for what the fixtures and the JS reference exercise (special
 * schemes, backslashes as slashes, user info dropped, dot segments resolved, illegal
 * characters percent-encoded). Kept query parameters keep their original text and order.
 */
object LinkNormalizer {
    private const val MAX_LENGTH = 2048

    private val SCHEME = Regex("^([a-zA-Z][a-zA-Z0-9+.-]*):")
    private val TRACKING = Regex("^(utm_.*|fbclid|gclid|dclid|msclkid|mc_eid|igshid|si)$", RegexOption.IGNORE_CASE)

    /** Code points a host may not contain (WHATWG forbidden host code points, minus `[` `]` for IPv6). */
    private const val FORBIDDEN_HOST = " \t\n\r#%/:<>?@\\^|\u0000"

    /** The normalised link, or null when [input] is not an http(s) link. */
    fun normalize(input: String?): String? {
        if (input == null) return null
        // The URL parser strips leading/trailing C0 controls and spaces, and drops tabs and newlines inside.
        val s = input.trim { it <= ' ' }.filterNot { it == '\t' || it == '\n' || it == '\r' }
        if (s.isEmpty() || s.length > MAX_LENGTH * 2) return null
        val m = SCHEME.find(s) ?: return null
        val scheme = m.groupValues[1].lowercase(Locale.ROOT)
        if (scheme != "http" && scheme != "https") return null

        var rest = s.substring(m.range.last + 1)
        // Special schemes: any run of slashes or backslashes introduces the authority.
        rest = rest.trimStart('/', '\\')
        val authorityEnd = rest.indexOfFirst { it == '/' || it == '\\' || it == '?' || it == '#' }.let { if (it < 0) rest.length else it }
        val authority = rest.substring(0, authorityEnd)
        var tail = rest.substring(authorityEnd)

        val hostPort = authority.substringAfterLast('@')
        val (rawHost, rawPort) = splitHostPort(hostPort) ?: return null
        val host = normalizeHost(rawHost) ?: return null
        val port = when {
            rawPort.isEmpty() -> null
            rawPort.all { it in '0'..'9' } -> rawPort.trimStart('0').ifEmpty { "0" }.toIntOrNull()?.takeIf { it <= 65535 } ?: return null
            else -> return null
        }
        val defaultPort = if (scheme == "http") 80 else 443
        val portText = if (port == null || port == defaultPort) "" else ":$port"

        val hash = tail.indexOf('#')
        if (hash >= 0) tail = tail.substring(0, hash)
        val q = tail.indexOf('?')
        val rawPath = if (q >= 0) tail.substring(0, q) else tail
        val rawQuery = if (q >= 0) tail.substring(q + 1) else null

        val path = normalizePath(rawPath)
        val query = rawQuery?.let { filterQuery(it) }

        val out = StringBuilder()
        out.append(scheme).append("://").append(host).append(portText)
        if (path != "/") out.append(path)
        if (!query.isNullOrEmpty()) out.append('?').append(query)
        return out.toString().takeIf { it.length <= MAX_LENGTH }
    }

    /** The host shown for a link with no title: lower-cased, without `www.` and without the port. */
    fun host(url: String): String {
        val n = normalize(url) ?: url
        val afterScheme = n.substringAfter("://", n)
        val end = afterScheme.indexOfFirst { it == '/' || it == '?' || it == '#' }.let { if (it < 0) afterScheme.length else it }
        val hostPort = afterScheme.substring(0, end)
        val host = if (hostPort.startsWith("[")) hostPort.substringBefore(']') + "]" else hostPort.substringBefore(':')
        return host.removePrefix("www.")
    }

    private fun splitHostPort(hostPort: String): Pair<String, String>? {
        if (hostPort.startsWith("[")) {
            val close = hostPort.indexOf(']')
            if (close < 0) return null
            val after = hostPort.substring(close + 1)
            if (after.isNotEmpty() && !after.startsWith(":")) return null
            return hostPort.substring(0, close + 1) to after.removePrefix(":")
        }
        val colon = hostPort.lastIndexOf(':')
        return if (colon < 0) hostPort to "" else hostPort.substring(0, colon) to hostPort.substring(colon + 1)
    }

    private fun normalizeHost(raw: String): String? {
        if (raw.isEmpty()) return null
        if (raw.startsWith("[")) {
            val inner = raw.substring(1, raw.length - 1)
            if (inner.isEmpty() || !inner.all { it.isLetterOrDigit() && it.code < 128 || it == ':' || it == '.' }) return null
            return "[" + inner.lowercase(Locale.ROOT) + "]"
        }
        if (raw.any { it in FORBIDDEN_HOST || it < ' ' || it == '[' || it == ']' }) return null
        val ascii = if (raw.all { it.code < 128 }) raw else try {
            IDN.toASCII(raw, IDN.ALLOW_UNASSIGNED)
        } catch (_: IllegalArgumentException) {
            return null
        }
        val lower = ascii.lowercase(Locale.ROOT)
        if (lower.isEmpty() || lower.trim('.').isEmpty()) return null
        return lower
    }

    /** Backslashes become slashes, dot segments are resolved, illegal characters percent-encoded. */
    private fun normalizePath(raw: String): String {
        if (raw.isEmpty()) return "/"
        val segments = raw.replace('\\', '/').split('/').drop(1) // raw starts with '/'
        val out = ArrayList<String>()
        segments.forEachIndexed { i, seg ->
            val last = i == segments.lastIndex
            when (seg.lowercase(Locale.ROOT)) {
                ".", "%2e" -> if (last) out.add("")
                "..", ".%2e", "%2e.", "%2e%2e" -> {
                    if (out.isNotEmpty()) out.removeAt(out.lastIndex)
                    if (last) out.add("")
                }
                else -> out.add(encode(seg, PATH_ENCODE))
            }
        }
        return "/" + out.joinToString("/")
    }

    /**
     * Drops tracking parameters (and empty pieces) and keeps every other piece exactly as
     * written, in order; only characters a URL can't carry are percent-encoded.
     */
    private fun filterQuery(raw: String): String = raw.split('&')
        .filter { it.isNotEmpty() && !TRACKING.matches(formDecode(it.substringBefore('='))) }
        .joinToString("&") { encode(it, QUERY_ENCODE) }

    private const val PATH_ENCODE = " \"#<>?`{}"
    private const val QUERY_ENCODE = " \"#<>'"

    private fun encode(s: String, set: String): String {
        if (s.all { it.code in 0x21..0x7E && it !in set }) return s
        val sb = StringBuilder()
        var i = 0
        while (i < s.length) {
            val cp = s.codePointAt(i)
            val n = Character.charCount(cp)
            if (cp in 0x21..0x7E && cp.toChar() !in set) {
                sb.append(cp.toChar())
            } else {
                for (b in String(Character.toChars(cp)).toByteArray(Charsets.UTF_8)) {
                    sb.append('%').append(HEX[(b.toInt() shr 4) and 0xF]).append(HEX[b.toInt() and 0xF])
                }
            }
            i += n
        }
        return sb.toString()
    }

    private const val HEX = "0123456789ABCDEF"

    /** application/x-www-form-urlencoded decoding of a parameter name ('+' is a space). */
    private fun formDecode(s: String): String {
        if ('%' !in s && '+' !in s) return s
        val bytes = java.io.ByteArrayOutputStream()
        var i = 0
        while (i < s.length) {
            val c = s[i]
            when {
                c == '+' -> { bytes.write(' '.code); i++ }
                c == '%' && i + 2 < s.length && isHex(s[i + 1]) && isHex(s[i + 2]) -> {
                    bytes.write(s.substring(i + 1, i + 3).toInt(16)); i += 3
                }
                else -> {
                    val b = c.toString().toByteArray(Charsets.UTF_8)
                    bytes.write(b, 0, b.size); i++
                }
            }
        }
        return String(bytes.toByteArray(), Charsets.UTF_8)
    }

    private fun isHex(c: Char) = c in '0'..'9' || c in 'a'..'f' || c in 'A'..'F'
}
