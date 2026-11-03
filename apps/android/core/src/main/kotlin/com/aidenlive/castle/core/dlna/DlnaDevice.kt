package com.aidenlive.castle.core.dlna

import com.aidenlive.castle.core.xml.SafeXml
import com.aidenlive.castle.core.xml.XmlException
import com.aidenlive.castle.core.xml.child
import com.aidenlive.castle.core.xml.childText
import com.aidenlive.castle.core.xml.children
import com.aidenlive.castle.core.xml.descendants
import org.w3c.dom.Element
import java.net.URI

data class UpnpService(
    val serviceType: String,
    val serviceId: String?,
    val controlUrl: String,
    val eventSubUrl: String?,
    val scpdUrl: String?,
)

/** A UPnP MediaRenderer, from the device description XML at the SSDP `LOCATION`. */
data class DlnaDevice(
    val udn: String,
    val friendlyName: String,
    val manufacturer: String?,
    val modelName: String?,
    val modelNumber: String?,
    val deviceType: String,
    val location: String,
    val services: List<UpnpService>,
) {
    val avTransport: UpnpService? get() = services.firstOrNull { it.serviceType.startsWith(AV_TRANSPORT_PREFIX) }
    val renderingControl: UpnpService? get() = services.firstOrNull { it.serviceType.startsWith(RENDERING_CONTROL_PREFIX) }
    val connectionManager: UpnpService? get() = services.firstOrNull { it.serviceType.startsWith(CONNECTION_MANAGER_PREFIX) }
    val host: String? get() = runCatching { URI(location).host }.getOrNull()

    companion object {
        const val AV_TRANSPORT_PREFIX = "urn:schemas-upnp-org:service:AVTransport:"
        const val RENDERING_CONTROL_PREFIX = "urn:schemas-upnp-org:service:RenderingControl:"
        const val CONNECTION_MANAGER_PREFIX = "urn:schemas-upnp-org:service:ConnectionManager:"
        private const val MEDIA_RENDERER_PREFIX = "urn:schemas-upnp-org:device:MediaRenderer:"

        /**
         * Parses the description and returns the first MediaRenderer device found in the tree
         * (TVs often nest it inside a root device). URLs are resolved against `URLBase` when
         * present, otherwise against [location].
         */
        fun parse(xml: String, location: String): DlnaDevice {
            val root = SafeXml.parse(xml).documentElement
            if (root.localName != "root") throw XmlException("Not a UPnP device description")
            val base = root.childText("URLBase") ?: location
            val topDevice = root.child("device") ?: throw XmlException("Description has no device")
            val candidates = listOf(topDevice) + topDevice.descendants("device")
            val renderer = candidates.firstOrNull { it.childText("deviceType")?.startsWith(MEDIA_RENDERER_PREFIX) == true }
                ?: candidates.firstOrNull { d -> serviceList(d, base).any { it.serviceType.startsWith(AV_TRANSPORT_PREFIX) } }
                ?: throw XmlException("Description has no MediaRenderer")
            val udn = renderer.childText("UDN") ?: topDevice.childText("UDN") ?: throw XmlException("Device has no UDN")
            return DlnaDevice(
                udn = udn.removePrefix("uuid:").let { "uuid:$it" },
                friendlyName = renderer.childText("friendlyName") ?: topDevice.childText("friendlyName") ?: "TV",
                manufacturer = renderer.childText("manufacturer"),
                modelName = renderer.childText("modelName"),
                modelNumber = renderer.childText("modelNumber"),
                deviceType = renderer.childText("deviceType") ?: "",
                location = location,
                services = serviceList(renderer, base),
            )
        }

        private fun serviceList(device: Element, base: String): List<UpnpService> =
            device.child("serviceList")?.children("service")?.mapNotNull { s ->
                val type = s.childText("serviceType") ?: return@mapNotNull null
                val control = s.childText("controlURL") ?: return@mapNotNull null
                UpnpService(
                    serviceType = type,
                    serviceId = s.childText("serviceId"),
                    controlUrl = resolve(base, control),
                    eventSubUrl = s.childText("eventSubURL")?.let { resolve(base, it) },
                    scpdUrl = s.childText("SCPDURL")?.let { resolve(base, it) },
                )
            } ?: emptyList()

        fun resolve(base: String, ref: String): String = try {
            // java.net.URI joins "http://h:1" and "x" as "http://h:1x"; give the base a path first.
            val b = URI(base.trim()).let { if (it.rawPath.isNullOrEmpty()) URI("$it/") else it }
            b.resolve(ref.trim()).toString()
        } catch (_: Exception) {
            ref
        }
    }
}
