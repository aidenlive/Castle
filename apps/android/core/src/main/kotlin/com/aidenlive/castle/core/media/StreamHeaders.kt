package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.MediaItem
import java.net.URI

/**
 * The request headers a stream seen in Find video carries over to the TV (ADR 0011): only
 * `Referer`, `Origin`, `User-Agent` and `Cookie` (CRP `MediaItem.headers` allowlist).
 */
object StreamHeaders {
    const val MAX_VALUE = 4096

    private val canonical = MediaItem.ALLOWED_HEADERS.associateBy { it.lowercase() }

    /** [headers] reduced to the allowlist, with canonical names and safe values. */
    fun allowed(headers: Map<String, String>): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        for ((k, v) in headers) {
            val name = canonical[k.trim().lowercase()] ?: continue
            val value = v.trim()
            if (value.isEmpty() || value.length > MAX_VALUE || value.any { it == '\r' || it == '\n' || it == '\u0000' }) continue
            out.putIfAbsent(name, value)
        }
        return out
    }

    /**
     * Headers for a stream request seen in the in-app browser.
     *
     * - [request]: the headers the page sent (WebView rarely includes Cookie here).
     * - [pageUrl]: the page the person is on; becomes `Referer` when the request has none.
     * - [userAgent]: the browser's own; sent when the request has none.
     * - [cookies]: the browser's cookies for the stream's URL (`CookieManager.getCookie`).
     * - `Origin` is kept from the request; for HLS/DASH fetched cross-site (players fetch
     *   manifests with XHR, which sends Origin) it is derived from the page.
     */
    fun capture(
        streamUrl: String,
        format: Format?,
        request: Map<String, String>,
        pageUrl: String?,
        userAgent: String?,
        cookies: String?,
    ): Map<String, String> {
        val h = LinkedHashMap(allowed(request))
        val page = pageUrl?.substringBefore('#')?.takeIf { UrlResolver.isHttpUrl(it) }
        if ("Referer" !in h && page != null) h["Referer"] = page
        if ("Origin" !in h && page != null && (format == Format.HLS || format == Format.DASH)) {
            val po = originOf(page)
            if (po != null && po != originOf(streamUrl)) h["Origin"] = po
        }
        if ("User-Agent" !in h && !userAgent.isNullOrBlank()) h["User-Agent"] = userAgent
        if ("Cookie" !in h && !cookies.isNullOrBlank()) h["Cookie"] = cookies
        val a = allowed(h)
        val out = LinkedHashMap<String, String>()
        for (k in ORDER) a[k]?.let { out[k] = it }
        return out
    }

    private val ORDER = listOf("Referer", "Origin", "User-Agent", "Cookie")

    /** `scheme://host[:port]`, the form browsers send as Origin. */
    fun originOf(url: String): String? = try {
        val u = URI(url)
        val scheme = u.scheme?.lowercase() ?: return null
        val host = u.host?.lowercase() ?: return null
        val port = u.port.takeIf { it > 0 && !(scheme == "http" && it == 80) && !(scheme == "https" && it == 443) }
        "$scheme://$host" + (port?.let { ":$it" } ?: "")
    } catch (_: Exception) {
        null
    }

    /**
     * Whether a stream needs its headers: the app fetches the first bytes once without them
     * and once with them. Only a refusal without and success with means "needs headers".
     */
    fun needsHeaders(statusWithout: Int?, statusWith: Int?): Boolean {
        val okWith = statusWith != null && statusWith in 200..299
        val okWithout = statusWithout != null && statusWithout in 200..299
        return okWith && !okWithout
    }
}
