package com.aidenlive.castle.core.discovery

import java.net.Inet4Address

data class SweepTarget(val host: String, val port: Int)

/**
 * Unicast sweep of the sender's /24 (crp-v1.md #2, ADR 0007): every host except the sender
 * itself, on the CRP port and the Roku ECP port. 32 probes at a time, 600 ms timeout each.
 */
object SubnetSweep {
    const val CONCURRENCY = 32
    const val TIMEOUT_MS = 600
    const val PORT_CRP = 47630
    const val PORT_ECP = 8060
    val DEFAULT_PORTS = listOf(PORT_CRP, PORT_ECP)

    /**
     * Targets ordered by distance from the sender's own address, so nearby hosts (often the
     * router's DHCP neighbours) are tried first. Each host is listed once per port.
     * Returns an empty list for addresses Castle should never sweep (loopback, link-local,
     * multicast, or not RFC 1918 / CGNAT private space).
     */
    fun targets(self: Inet4Address, ports: List<Int> = DEFAULT_PORTS): List<SweepTarget> {
        val b = self.address.map { it.toInt() and 0xff }
        if (!isSweepable(b)) return emptyList()
        val own = b[3]
        val prefix = "${b[0]}.${b[1]}.${b[2]}."
        val hosts = (1..254).filter { it != own }.sortedWith(compareBy({ kotlin.math.abs(it - own) }, { it }))
        return hosts.flatMap { h -> ports.map { p -> SweepTarget(prefix + h, p) } }
    }

    fun batches(targets: List<SweepTarget>, size: Int = CONCURRENCY): List<List<SweepTarget>> = targets.chunked(size)

    private fun isSweepable(b: List<Int>): Boolean = when {
        b[0] == 10 -> true
        b[0] == 172 && b[1] in 16..31 -> true
        b[0] == 192 && b[1] == 168 -> true
        b[0] == 100 && b[1] in 64..127 -> true
        else -> false
    }
}
