package com.aidenlive.castle.core.roku

import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpTransport
import com.aidenlive.castle.core.net.UrlConnectionTransport
import com.aidenlive.castle.core.xml.SafeXml
import com.aidenlive.castle.core.xml.XmlException
import com.aidenlive.castle.core.xml.childText
import com.aidenlive.castle.core.xml.children
import java.io.IOException
import java.net.URLEncoder

/**
 * The parts of `GET /query/device-info` Castle uses: identity, name and model.
 * ADR 0006: ECP is used only to find a Roku, name it, and launch the Castle channel.
 */
data class RokuDeviceInfo(
    val serialNumber: String,
    val deviceId: String?,
    val friendlyName: String?,
    val userDeviceName: String?,
    val modelName: String?,
    val modelNumber: String?,
    val vendorName: String?,
    val isTv: Boolean,
    val softwareVersion: String?,
    val powerMode: String?,
) {
    /** The name to show a person, in the order Roku itself prefers. */
    val displayName: String
        get() = userDeviceName ?: friendlyName ?: listOfNotNull(vendorName, modelName).joinToString(" ").ifBlank { "Roku" }

    companion object {
        fun parse(xml: String): RokuDeviceInfo {
            val root = SafeXml.parse(xml).documentElement
            if (root.localName != "device-info" && root.nodeName != "device-info") throw XmlException("Not a Roku device-info document")
            val serial = root.childText("serial-number") ?: throw XmlException("device-info has no serial-number")
            return RokuDeviceInfo(
                serialNumber = serial,
                deviceId = root.childText("device-id"),
                friendlyName = root.childText("friendly-device-name"),
                userDeviceName = root.childText("user-device-name"),
                modelName = root.childText("model-name"),
                modelNumber = root.childText("model-number"),
                vendorName = root.childText("vendor-name"),
                isTv = root.childText("is-tv").equals("true", ignoreCase = true),
                softwareVersion = root.childText("software-version"),
                powerMode = root.childText("power-mode"),
            )
        }
    }
}

data class RokuApp(val id: String, val name: String, val version: String?)

object RokuApps {
    /** `GET /query/apps`: `<apps><app id="12" type="appl" version="1.0">Netflix</app>…</apps>`. */
    fun parse(xml: String): List<RokuApp> {
        val root = SafeXml.parse(xml).documentElement
        return root.children("app").mapNotNull { e ->
            val id = e.getAttribute("id").takeIf { it.isNotBlank() } ?: return@mapNotNull null
            RokuApp(id, e.textContent.trim(), e.getAttribute("version").takeIf { it.isNotBlank() })
        }
    }
}

sealed interface LaunchResult {
    data object Launched : LaunchResult

    /** Roku OS 14.1+ "Limited" network access refused the launch (feasibility R2). */
    data object LimitedMode : LaunchResult

    /** The channel is not installed on this Roku (or the id is wrong). */
    data object NotInstalled : LaunchResult

    data class Refused(val httpStatus: Int, val body: String) : LaunchResult

    data class Unreachable(val message: String) : LaunchResult
}

class RokuEcp(private val transport: HttpTransport = UrlConnectionTransport) {
    fun queryDeviceInfo(host: String, port: Int = PORT, timeoutMs: Int = 2_000): RokuDeviceInfo {
        val res = transport.execute(HttpRequest("GET", "http://$host:$port/query/device-info", connectTimeoutMs = timeoutMs, readTimeoutMs = timeoutMs))
        if (res.status != 200) throw IOException("device-info answered ${res.status}")
        return RokuDeviceInfo.parse(res.text)
    }

    /** `GET /query/apps`. Null when the Roku refuses the query (some network-access modes do). */
    fun queryApps(host: String, port: Int = PORT): List<RokuApp>? = try {
        val res = transport.execute(HttpRequest("GET", "http://$host:$port/query/apps"))
        if (res.status == 200) RokuApps.parse(res.text) else null
    } catch (_: IOException) {
        null
    } catch (_: XmlException) {
        null
    }

    /** `POST /launch/<channelId>?contentId=castle.receiver&mediaType=shortFormVideo` (crp-v1.md #8). */
    fun launch(
        host: String,
        channelId: String,
        contentId: String = CASTLE_CONTENT_ID,
        mediaType: String = "shortFormVideo",
        port: Int = PORT,
    ): LaunchResult {
        require(contentId.length < 255) { "contentId must be under 255 characters" }
        val url = "http://$host:$port/launch/${enc(channelId)}?contentId=${enc(contentId)}&mediaType=${enc(mediaType)}"
        return try {
            val res = transport.execute(HttpRequest("POST", url, body = ByteArray(0), connectTimeoutMs = 2_000, readTimeoutMs = 8_000))
            classifyLaunch(res.status, res.text)
        } catch (e: IOException) {
            LaunchResult.Unreachable(e.message ?: "No answer from the Roku")
        }
    }

    companion object {
        const val PORT = 8060
        const val CASTLE_CONTENT_ID = "castle.receiver"
        private val LIMITED = Regex("limited\\s+mode", RegexOption.IGNORE_CASE)

        fun classifyLaunch(status: Int, body: String): LaunchResult = when {
            LIMITED.containsMatchIn(body) -> LaunchResult.LimitedMode
            status == 403 -> LaunchResult.LimitedMode
            status == 404 -> LaunchResult.NotInstalled
            status in 200..299 -> LaunchResult.Launched
            else -> LaunchResult.Refused(status, body.take(500))
        }

        private fun enc(s: String) = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
    }
}
