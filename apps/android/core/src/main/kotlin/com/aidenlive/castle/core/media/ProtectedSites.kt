package com.aidenlive.castle.core.media

import java.net.URI

/**
 * Sites whose video is only reachable through their own DRM'd or token-locked player
 * (ADR 0011). The host decides before any page is read: Castle never tries to pull media
 * out of these, it names the site and offers to open it.
 */
object ProtectedSites {
    data class Site(val name: String)

    private class Rule(val domain: String, val site: Site, val pathPrefixes: List<String> = emptyList())

    private val YOUTUBE = Site("YouTube")
    private val PRIME = Site("Prime Video")

    private val rules = listOf(
        Rule("youtube.com", YOUTUBE),
        Rule("youtu.be", YOUTUBE),
        Rule("youtube-nocookie.com", YOUTUBE),
        Rule("vimeo.com", Site("Vimeo")),
        Rule("netflix.com", Site("Netflix")),
        Rule("disneyplus.com", Site("Disney+")),
        Rule("max.com", Site("Max")),
        Rule("hulu.com", Site("Hulu")),
        Rule("primevideo.com", PRIME),
        Rule("amazon.com", PRIME, listOf("/video", "/gp/video")),
        Rule("tv.apple.com", Site("Apple TV")),
        Rule("peacocktv.com", Site("Peacock")),
        Rule("paramountplus.com", Site("Paramount+")),
    )

    /** The protected site [url] belongs to, or null. Matches whole host labels only. */
    fun match(url: String): Site? {
        val u = try { URI(url.trim()) } catch (_: Exception) { return null }
        val host = u.host?.lowercase()?.trimEnd('.') ?: return null
        val path = u.rawPath.orEmpty()
        for (r in rules) {
            if (host != r.domain && !host.endsWith("." + r.domain)) continue
            if (r.pathPrefixes.isNotEmpty() && r.pathPrefixes.none { path == it || path.startsWith("$it/") }) continue
            return r.site
        }
        return null
    }

    /** The ADR's sentence, naming the site. */
    fun message(site: Site): String =
        "${site.name} plays only in its own app. Open it there and use its AirPlay or Chromecast button."
}
