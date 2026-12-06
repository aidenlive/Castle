package com.aidenlive.castle.core.links

import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonBool
import com.aidenlive.castle.core.json.JsonNumber
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.json.JsonSyntaxException
import com.aidenlive.castle.core.json.JsonValue

/** A link opened through Castle. [url] is normalised ([LinkNormalizer]). */
data class RecentLink(val url: String, val title: String, val visits: Int, val lastVisitedAt: Long)

/**
 * A saved link. [title] is what the list shows (the person may rename it); [pageTitle] is the
 * title it was saved with, restored when the name is cleared.
 */
data class FavoriteLink(val url: String, val title: String, val pageTitle: String, val addedAt: Long)

/**
 * Recent links and favourites (ADR 0014), as an immutable value: every operation returns a
 * new library. The rules are `packages/contracts/fixtures/links/` (`LinkFixturesTest` runs
 * every case). Invalid input (a non-web link, an unknown URL) is ignored, never an error.
 */
data class LinkLibrary(
    /** Newest first, at most [MAX_RECENTS]. */
    val recents: List<RecentLink> = emptyList(),
    /** In the person's order, at most [MAX_FAVORITES]. */
    val favorites: List<FavoriteLink> = emptyList(),
    /** "Remember recent links": off records nothing new and keeps what is there. */
    val remember: Boolean = true,
) {
    fun isFavorite(url: String): Boolean = favoriteFor(url) != null

    fun favoriteFor(url: String): FavoriteLink? {
        val n = LinkNormalizer.normalize(url) ?: return null
        return favorites.firstOrNull { it.url == n }
    }

    fun recentFor(url: String): RecentLink? {
        val n = LinkNormalizer.normalize(url) ?: return null
        return recents.firstOrNull { it.url == n }
    }

    /** Records a visit: to the top, one more visit, the title replaced only by a non-empty one. */
    fun visit(url: String, title: String?, at: Long): LinkLibrary {
        if (!remember) return this
        val n = LinkNormalizer.normalize(url) ?: return this
        val t = cleanTitle(title)
        val i = recents.indexOfFirst { it.url == n }
        val old = if (i >= 0) recents[i] else RecentLink(n, t ?: LinkNormalizer.host(n), 0, at)
        val updated = old.copy(title = t ?: old.title, visits = old.visits + 1, lastVisitedAt = at)
        val rest = if (i >= 0) recents.filterIndexed { j, _ -> j != i } else recents
        return copy(recents = (listOf(updated) + rest).take(MAX_RECENTS))
    }

    /**
     * The page's title arrived after the visit was recorded (Find video's WebView, a page read
     * later): replaces a recent's title with a non-empty one without counting a visit. Not a
     * contract operation; an app-side refinement of [visit]'s title rule.
     */
    fun retitle(url: String, title: String?): LinkLibrary {
        val t = cleanTitle(title) ?: return this
        val n = LinkNormalizer.normalize(url) ?: return this
        val i = recents.indexOfFirst { it.url == n }
        if (i < 0 || recents[i].title == t) return this
        return copy(recents = recents.toMutableList().also { it[i] = it[i].copy(title = t) })
    }

    fun setRemember(on: Boolean): LinkLibrary = if (on == remember) this else copy(remember = on)

    fun removeRecent(url: String): LinkLibrary {
        val n = LinkNormalizer.normalize(url) ?: return this
        return if (recents.none { it.url == n }) this else copy(recents = recents.filter { it.url != n })
    }

    fun clearRecents(): LinkLibrary = if (recents.isEmpty()) this else copy(recents = emptyList())

    /** Saves at the end: the title given, else the recent's, else the host. No change if already saved or full. */
    fun favorite(url: String, title: String?, at: Long): LinkLibrary {
        val n = LinkNormalizer.normalize(url) ?: return this
        if (favorites.any { it.url == n } || favorites.size >= MAX_FAVORITES) return this
        val page = cleanTitle(title) ?: recents.firstOrNull { it.url == n }?.title ?: LinkNormalizer.host(n)
        return copy(favorites = favorites + FavoriteLink(n, page, page, at))
    }

    fun unfavorite(url: String): LinkLibrary {
        val n = LinkNormalizer.normalize(url) ?: return this
        return if (favorites.none { it.url == n }) this else copy(favorites = favorites.filter { it.url != n })
    }

    /** Trimmed, at most [MAX_NAME] characters; empty restores the title it was saved with. */
    fun rename(url: String, name: String): LinkLibrary {
        val n = LinkNormalizer.normalize(url) ?: return this
        val i = favorites.indexOfFirst { it.url == n }
        if (i < 0) return this
        val f = favorites[i]
        val t = name.trim().take(MAX_NAME)
        return copy(favorites = favorites.toMutableList().also { it[i] = f.copy(title = t.ifEmpty { f.pageTitle }) })
    }

    /** Moves a favourite to index [to], clamped to the list. */
    fun move(url: String, to: Int): LinkLibrary {
        val n = LinkNormalizer.normalize(url) ?: return this
        val i = favorites.indexOfFirst { it.url == n }
        if (i < 0) return this
        val list = favorites.toMutableList()
        val f = list.removeAt(i)
        list.add(to.coerceIn(0, list.size), f)
        return copy(favorites = list)
    }

    /** The `links.json` v1 document. */
    fun toJson(): JsonObject = JsonObject.of(
        "version" to JsonNumber.of(VERSION),
        "remember" to JsonBool(remember),
        "recents" to JsonArray(
            recents.map {
                JsonObject.of(
                    "url" to JsonString(it.url), "title" to JsonString(it.title),
                    "visits" to JsonNumber.of(it.visits), "lastVisitedAt" to JsonNumber.of(it.lastVisitedAt),
                )
            },
        ),
        "favorites" to JsonArray(
            favorites.map {
                JsonObject.of(
                    "url" to JsonString(it.url), "title" to JsonString(it.title),
                    "pageTitle" to JsonString(it.pageTitle), "addedAt" to JsonNumber.of(it.addedAt),
                )
            },
        ),
    )

    fun encode(): String = CrpJson.write(toJson())

    class FormatException(message: String) : Exception(message)

    companion object {
        const val VERSION = 1
        const val MAX_RECENTS = 100
        const val MAX_FAVORITES = 500
        const val MAX_NAME = 200
        private const val MAX_TITLE = 200

        private fun cleanTitle(title: String?): String? = title?.trim()?.takeIf { it.isNotEmpty() }?.take(MAX_TITLE)

        /**
         * Reads a `links.json` document. Throws [FormatException] for anything that is not a
         * v1 library (corrupt JSON, another version, the wrong shape). Within a valid file, an
         * entry whose link no longer normalises is skipped, duplicates keep their first copy,
         * and the caps apply.
         */
        fun decode(text: String): LinkLibrary {
            val root = try {
                CrpJson.parse(text)
            } catch (e: JsonSyntaxException) {
                throw FormatException("Not JSON: ${e.message}")
            }
            return fromJson(root)
        }

        fun decode(bytes: ByteArray): LinkLibrary {
            val root = try {
                CrpJson.parse(bytes)
            } catch (e: JsonSyntaxException) {
                throw FormatException("Not JSON: ${e.message}")
            }
            return fromJson(root)
        }

        fun fromJson(root: JsonValue): LinkLibrary {
            val o = root as? JsonObject ?: throw FormatException("Not an object")
            val version = (o["version"] as? JsonNumber)?.longOrNull() ?: throw FormatException("No version")
            if (version != VERSION.toLong()) throw FormatException("Unknown version $version")
            val remember = when (val r = o["remember"]) {
                null -> true
                is JsonBool -> r.value
                else -> throw FormatException("remember is not a boolean")
            }
            val recentItems = (o["recents"] ?: JsonArray(emptyList())) as? JsonArray ?: throw FormatException("recents is not an array")
            val favoriteItems = (o["favorites"] ?: JsonArray(emptyList())) as? JsonArray ?: throw FormatException("favorites is not an array")

            val seenRecents = HashSet<String>()
            val recents = recentItems.items.mapNotNull { v ->
                val e = v as? JsonObject ?: throw FormatException("recent is not an object")
                val url = LinkNormalizer.normalize(e.str("url")) ?: return@mapNotNull null
                if (!seenRecents.add(url)) return@mapNotNull null
                RecentLink(
                    url = url,
                    title = cleanTitle(e.str("title")) ?: LinkNormalizer.host(url),
                    visits = (e.num("visits") ?: 1L).coerceIn(1L, Int.MAX_VALUE.toLong()).toInt(),
                    lastVisitedAt = e.num("lastVisitedAt") ?: 0L,
                )
            }.take(MAX_RECENTS)

            val seenFavorites = HashSet<String>()
            val favorites = favoriteItems.items.mapNotNull { v ->
                val e = v as? JsonObject ?: throw FormatException("favourite is not an object")
                val url = LinkNormalizer.normalize(e.str("url")) ?: return@mapNotNull null
                if (!seenFavorites.add(url)) return@mapNotNull null
                val page = cleanTitle(e.str("pageTitle")) ?: cleanTitle(e.str("title")) ?: LinkNormalizer.host(url)
                FavoriteLink(
                    url = url,
                    title = e.str("title")?.trim()?.take(MAX_NAME)?.ifEmpty { null } ?: page,
                    pageTitle = page,
                    addedAt = e.num("addedAt") ?: 0L,
                )
            }.take(MAX_FAVORITES)
            return LinkLibrary(recents, favorites, remember)
        }

        private fun JsonObject.str(k: String): String? = (this[k] as? JsonString)?.value
        private fun JsonObject.num(k: String): Long? = (this[k] as? JsonNumber)?.longOrNull()
    }
}
