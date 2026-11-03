package com.aidenlive.castle.core.ssdp

/** SSDP (UPnP 1.1 discovery) message building and parsing. Sockets live in the app. */
object Ssdp {
    const val MULTICAST_ADDRESS = "239.255.255.250"
    const val PORT = 1900

    const val ST_CRP = "urn:castle-cast:service:receiver:1"
    const val ST_ROKU_ECP = "roku:ecp"
    const val ST_MEDIA_RENDERER = "urn:schemas-upnp-org:device:MediaRenderer:1"

    /** The targets Castle searches for on Android, in one scan. */
    val CASTLE_TARGETS = listOf(ST_CRP, ST_ROKU_ECP, ST_MEDIA_RENDERER)

    /**
     * An `M-SEARCH` request. [host] is the multicast group for a normal search, or
     * `<ip>:1900` for a unicast search (crp-v1.md #2). [mx] is only sent for multicast.
     */
    fun mSearch(st: String, mx: Int = 2, host: String = "$MULTICAST_ADDRESS:$PORT", userAgent: String = "Android UPnP/1.1 Castle/0.1.0"): String {
        val unicast = !host.startsWith(MULTICAST_ADDRESS)
        val lines = mutableListOf(
            "M-SEARCH * HTTP/1.1",
            "HOST: $host",
            "MAN: \"ssdp:discover\"",
        )
        if (!unicast) lines += "MX: ${mx.coerceIn(1, 5)}"
        lines += "ST: $st"
        lines += "USER-AGENT: $userAgent"
        return lines.joinToString("\r\n", postfix = "\r\n\r\n")
    }

    fun parse(text: String): SsdpMessage? {
        val lines = text.split("\r\n", "\n")
        val first = lines.firstOrNull()?.trim() ?: return null
        val kind = when {
            first.startsWith("HTTP/1.", ignoreCase = true) -> {
                val code = first.split(' ').getOrNull(1)?.toIntOrNull() ?: return null
                if (code != 200) return null
                SsdpMessage.Kind.RESPONSE
            }
            first.startsWith("NOTIFY ", ignoreCase = true) -> SsdpMessage.Kind.NOTIFY
            first.startsWith("M-SEARCH ", ignoreCase = true) -> SsdpMessage.Kind.SEARCH
            else -> return null
        }
        val headers = LinkedHashMap<String, String>()
        for (line in lines.drop(1)) {
            if (line.isBlank()) break
            val idx = line.indexOf(':')
            if (idx <= 0) continue
            val name = line.substring(0, idx).trim().uppercase()
            if (name.isEmpty()) continue
            headers.putIfAbsent(name, line.substring(idx + 1).trim())
        }
        return SsdpMessage(kind, headers)
    }
}

data class SsdpMessage(val kind: Kind, val headers: Map<String, String>) {
    enum class Kind { RESPONSE, NOTIFY, SEARCH }

    fun header(name: String): String? = headers[name.uppercase()]

    /** `ST` for responses, `NT` for notifications. */
    val target: String? get() = header("ST") ?: header("NT")
    val usn: String? get() = header("USN")
    val location: String? get() = header("LOCATION")
    val server: String? get() = header("SERVER")
    val isByeBye: Boolean get() = kind == Kind.NOTIFY && header("NTS").equals("ssdp:byebye", ignoreCase = true)

    /** From `CACHE-CONTROL: max-age=N`; defaults to 1800 s as UPnP recommends. */
    val maxAgeSeconds: Int
        get() = header("CACHE-CONTROL")
            ?.let { Regex("max-age\\s*=\\s*(\\d+)", RegexOption.IGNORE_CASE).find(it)?.groupValues?.get(1)?.toIntOrNull() }
            ?: 1800

    /** The `uuid:` part of the USN without the prefix, before any `::`. For Roku: `roku:ecp:<serial>`. */
    val uuid: String?
        get() = usn?.substringBefore("::")?.trim()?.takeIf { it.startsWith("uuid:", ignoreCase = true) }?.substring(5)

    /** Roku's serial number, from `USN: uuid:roku:ecp:<serial>`. */
    val rokuSerial: String?
        get() = uuid?.takeIf { it.startsWith("roku:ecp:", ignoreCase = true) }?.substring(9)?.takeIf { it.isNotBlank() }

    /** The friendly name a Castle receiver puts in `X-CRP-NAME`. */
    val crpName: String? get() = header("X-CRP-NAME")

    /** Host part of LOCATION, used to merge with other discovery methods. */
    val locationHost: String?
        get() = location?.let { runCatching { java.net.URI(it).host }.getOrNull() }

    val classification: Classification
        get() {
            val t = target ?: return Classification.OTHER
            return when {
                t.equals(Ssdp.ST_CRP, ignoreCase = true) -> Classification.CRP
                t.equals(Ssdp.ST_ROKU_ECP, ignoreCase = true) -> Classification.ROKU_ECP
                t.startsWith("urn:schemas-upnp-org:device:MediaRenderer:", ignoreCase = true) -> Classification.DLNA_RENDERER
                else -> Classification.OTHER
            }
        }

    enum class Classification { CRP, ROKU_ECP, DLNA_RENDERER, OTHER }
}
