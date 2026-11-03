package com.aidenlive.castle.core.receiver

import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ReceiverRegistryTest {
    private fun crp(host: String, id: String, name: String = "Living Room", pairing: PairingState = PairingState.REQUIRED, at: Long = 0) = Sighting(
        Endpoint(Protocol.CRP, "$host:47630", pairing = pairing, details = mapOf(ReceiverRegistry.DETAIL_CRP_ID to id)),
        setOf(Identity.crpId(id), Identity.host(host)), name, "4802X", ReceiverKind.ROKU, at, 60_000,
    )

    private fun ecp(host: String, serial: String, name: String = "TCL Roku TV", at: Long = 0) = Sighting(
        Endpoint(Protocol.ECP, "$host:8060"), setOf(Identity.rokuSerial(serial), Identity.host(host)), name, "7105X", ReceiverKind.ROKU, at, 60_000,
    )

    private fun dlna(host: String, udn: String, name: String, at: Long = 0) = Sighting(
        Endpoint(Protocol.DLNA, "$host:9197"), setOf(Identity.udn(udn), Identity.host(host)), name, "QN55", ReceiverKind.TV, at, 60_000,
    )

    private fun cast(routeId: String, deviceId: String, host: String?, name: String, at: Long = 0) = Sighting(
        Endpoint(Protocol.CAST, routeId, details = host?.let { mapOf(Endpoint.DETAIL_HOST to it) } ?: emptyMap()),
        setOfNotNull(Identity.castId(deviceId), host?.let { Identity.host(it) }), name, "Chromecast", ReceiverKind.CHROMECAST, at, 60_000,
    )

    @Test
    fun mergesEcpAndCrpOnTheSameRokuIntoOneRow() {
        val r = ReceiverRegistry(setOf(Protocol.CRP, Protocol.CAST, Protocol.DLNA, Protocol.ECP))
        r.report(ecp("192.168.1.40", "yj00ab123456"))
        r.report(crp("192.168.1.40", "rk-YJ00AB123456"))
        val list = r.receivers()
        assertEquals(1, list.size)
        val rx = list.single()
        assertEquals("roku:yj00ab123456", rx.id, "Roku serial wins as the stable id")
        assertEquals("Living Room", rx.name, "the Castle channel's name wins")
        assertEquals(listOf(Protocol.CRP, Protocol.ECP), rx.endpoints.map { it.protocol })
        assertEquals(Protocol.CRP, rx.bestEndpoint(setOf(Protocol.CRP, Protocol.ECP))?.protocol)
        assertEquals(Readiness.NEEDS_PAIRING, r.readiness(rx))
    }

    @Test
    fun pairedCrpReceiversAreReady() {
        val r = ReceiverRegistry()
        r.report(crp("10.0.0.2", "rk-1"))
        val rx = r.receivers(pairedCrpIds = setOf("rk-1")).single()
        assertEquals(PairingState.PAIRED, rx.endpoints.single().pairing)
        assertEquals(Readiness.READY, r.readiness(rx))
    }

    @Test
    fun ecpOnlyRokuNeedsTheChannel() {
        val r = ReceiverRegistry()
        r.report(ecp("10.0.0.3", "X1"))
        assertEquals(Readiness.NEEDS_CHANNEL, r.readiness(r.receivers().single()))
    }

    @Test
    fun airplayOnlyIsUnsupportedOnAndroid() {
        val android = setOf(Protocol.CRP, Protocol.CAST, Protocol.DLNA, Protocol.ECP)
        val r = ReceiverRegistry(android)
        r.report(Sighting(Endpoint(Protocol.AIRPLAY, "10.0.0.9:7000"), setOf(Identity.host("10.0.0.9")), "Apple TV", "AppleTV14,1", ReceiverKind.APPLE_TV, 0, 60_000))
        val rx = r.receivers().single()
        assertEquals(Readiness.UNSUPPORTED, r.readiness(rx))
        // Preference order puts AirPlay ahead of DLNA, but not for a platform without it.
        r.report(dlna("10.0.0.9", "uuid:atv", "Apple TV"))
        assertEquals(Protocol.DLNA, r.receivers().single().bestEndpoint(android)?.protocol)
        assertEquals(Protocol.AIRPLAY, r.receivers().single().bestEndpoint(Protocol.entries.toSet())?.protocol)
    }

    @Test
    fun castAndDlnaOnOneTvMergeByHostAndPreferCast() {
        val r = ReceiverRegistry()
        r.report(dlna("192.168.1.52", "uuid:0c3c", "[TV] Samsung"))
        r.report(cast("route-1", "abc123", "192.168.1.52", "Living Room TV"))
        val rx = r.receivers().single()
        assertEquals("cast:abc123", rx.id)
        assertEquals(Protocol.CAST, rx.bestEndpoint(Protocol.entries.toSet())?.protocol)
        assertEquals(ReceiverKind.CHROMECAST, rx.kind)
    }

    @Test
    fun castGroupsWithoutHostStaySeparate() {
        val r = ReceiverRegistry()
        r.report(cast("route-1", "dev-1", "192.168.1.70", "Kitchen speaker"))
        r.report(cast("route-g", "group-1", null, "Downstairs"))
        assertEquals(listOf("Downstairs", "Kitchen speaker"), r.receivers().map { it.name })
    }

    @Test
    fun repeatedSightingsDoNotDuplicate() {
        val r = ReceiverRegistry()
        assertTrue(r.report(crp("10.0.0.2", "rk-1", at = 0)))
        r.report(crp("10.0.0.2", "rk-1", at = 5_000))
        assertEquals(1, r.size)
        assertEquals(1, r.receivers().size)
    }

    @Test
    fun transitiveMergeAcrossThreeMethods() {
        val r = ReceiverRegistry()
        // SSDP saw ECP with serial+host; sweep saw CRP by host; QR gave CRP id only.
        r.report(ecp("10.0.0.4", "S1"))
        r.report(crp("10.0.0.4", "rk-S1"))
        r.report(Sighting(Endpoint(Protocol.CRP, "10.0.0.4:47630", details = mapOf(ReceiverRegistry.DETAIL_CRP_ID to "rk-S1")), setOf(Identity.crpId("rk-S1")), "Den", null, ReceiverKind.ROKU, 10, 60_000))
        assertEquals(1, r.receivers().size)
    }

    @Test
    fun pruneAndByeBye() {
        val r = ReceiverRegistry()
        r.report(crp("10.0.0.2", "rk-1", at = 0))
        r.report(dlna("10.0.0.3", "uuid:d", "TV", at = 50_000))
        assertTrue(r.prune(70_000))
        assertEquals(listOf("TV"), r.receivers().map { it.name })
        assertTrue(r.remove(Protocol.DLNA, "10.0.0.3:9197"))
        assertTrue(r.receivers().isEmpty())
    }

    @Test
    fun sortsByNameCaseInsensitively() {
        val r = ReceiverRegistry()
        r.report(dlna("10.0.0.5", "u1", "bedroom"))
        r.report(dlna("10.0.0.6", "u2", "Attic"))
        r.report(dlna("10.0.0.7", "u3", "Den"))
        assertEquals(listOf("Attic", "bedroom", "Den"), r.receivers().map { it.name })
    }
}
