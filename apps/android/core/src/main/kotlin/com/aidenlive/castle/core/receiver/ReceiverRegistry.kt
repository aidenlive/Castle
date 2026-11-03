package com.aidenlive.castle.core.receiver

/** A stable identity claim. Two sightings that share any identity are the same device. */
data class Identity(val type: Type, val value: String) {
    /** In the order used to pick a receiver's id (architecture.md). */
    enum class Type(val prefix: String) { ROKU_SERIAL("roku"), CAST_ID("cast"), UPNP_UDN("upnp"), CRP_ID("crp"), HOST("host") }

    val key: String get() = "${type.prefix}:${value.lowercase()}"

    companion object {
        fun rokuSerial(s: String) = Identity(Type.ROKU_SERIAL, s.trim().uppercase())
        fun castId(s: String) = Identity(Type.CAST_ID, s.trim())
        fun udn(s: String) = Identity(Type.UPNP_UDN, s.trim().removePrefix("uuid:"))
        fun crpId(s: String) = Identity(Type.CRP_ID, s.trim())
        fun host(s: String) = Identity(Type.HOST, s.trim())
    }
}

/** One discovery method saw one endpoint. */
data class Sighting(
    val endpoint: Endpoint,
    val identities: Set<Identity>,
    val name: String?,
    val model: String?,
    val kind: ReceiverKind,
    val seenAtMs: Long,
    /** How long this sighting stays valid without being seen again. */
    val ttlMs: Long,
) {
    init {
        require(identities.isNotEmpty()) { "A sighting needs at least one identity" }
    }

    internal val endpointKey: String get() = "${endpoint.protocol}|${endpoint.address.lowercase()}"
}

/**
 * Merges sightings from every discovery method into one [Receiver] per physical device
 * (ADR 0007). Not thread-safe: the app confines it to one coroutine.
 */
class ReceiverRegistry(private val supported: Set<Protocol> = Protocol.entries.toSet()) {
    private val sightings = LinkedHashMap<String, Sighting>()

    /** Adds or refreshes a sighting. Returns true when the merged list may have changed. */
    fun report(s: Sighting): Boolean {
        val prev = sightings[s.endpointKey]
        // The same endpoint is the same device: keep every identity any method has claimed for it,
        // so a later, sparser sighting (a QR code with only the CRP id) cannot split a merged row.
        val merged = if (prev == null) s else s.copy(identities = prev.identities + s.identities, name = s.name ?: prev.name, model = s.model ?: prev.model)
        sightings[s.endpointKey] = merged
        return prev == null || prev.copy(seenAtMs = merged.seenAtMs) != merged
    }

    /** SSDP byebye, or an endpoint found to be gone. */
    fun remove(protocol: Protocol, address: String): Boolean = sightings.remove("$protocol|${address.lowercase()}") != null

    /** Drops every sighting whose identities include this one (e.g. a Cast route removed). */
    fun removeIdentity(identity: Identity): Boolean {
        val keys = sightings.filterValues { s -> s.identities.any { it.key == identity.key } }.keys
        keys.forEach { sightings.remove(it) }
        return keys.isNotEmpty()
    }

    /** Expires sightings older than their TTL. Returns true if any were removed. */
    fun prune(nowMs: Long): Boolean {
        val stale = sightings.filterValues { nowMs - it.seenAtMs > it.ttlMs }.keys
        stale.forEach { sightings.remove(it) }
        return stale.isNotEmpty()
    }

    fun clear() = sightings.clear()

    val size: Int get() = sightings.size

    /**
     * The merged list, sorted by name. [pairedCrpIds] marks CRP endpoints whose receiver
     * this sender already holds a secret for.
     */
    fun receivers(pairedCrpIds: Set<String> = emptySet()): List<Receiver> {
        val all = sightings.values.toList()
        // Union-find over identity keys.
        val parent = IntArray(all.size) { it }
        fun find(i: Int): Int {
            var x = i
            while (parent[x] != x) { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        val firstByKey = HashMap<String, Int>()
        all.forEachIndexed { i, s ->
            for (id in s.identities) {
                val j = firstByKey.putIfAbsent(id.key, i)
                if (j != null) parent[find(i)] = find(j)
            }
        }
        return all.indices.groupBy { find(it) }.values
            .map { idx -> merge(idx.map { all[it] }, pairedCrpIds) }
            .sortedWith(compareBy<Receiver, String>(String.CASE_INSENSITIVE_ORDER) { it.name }.thenBy { it.id })
    }

    private fun merge(group: List<Sighting>, paired: Set<String>): Receiver {
        val identities = group.flatMap { it.identities }
        val idIdentity = identities.minWith(compareBy<Identity> { it.type.ordinal }.thenBy { it.value })
        // One endpoint per protocol: the most recently seen.
        val endpoints = group.groupBy { it.endpoint.protocol }
            .map { (_, list) -> list.maxBy { it.seenAtMs }.endpoint }
            .map { e ->
                val crpId = e.details[DETAIL_CRP_ID]
                if (e.protocol == Protocol.CRP && crpId != null && crpId in paired) e.copy(pairing = PairingState.PAIRED) else e
            }
            .sortedBy { it.protocol.preference }
        val byPreference = group.sortedBy { it.endpoint.protocol.preference }
        val name = byPreference.firstNotNullOfOrNull { it.name?.takeIf { n -> n.isNotBlank() } } ?: "Unnamed device"
        val model = byPreference.firstNotNullOfOrNull { it.model?.takeIf { m -> m.isNotBlank() } }
        val kind = when {
            group.any { it.kind == ReceiverKind.ROKU } -> ReceiverKind.ROKU
            group.any { it.kind == ReceiverKind.APPLE_TV } -> ReceiverKind.APPLE_TV
            group.any { it.kind == ReceiverKind.CHROMECAST } -> ReceiverKind.CHROMECAST
            group.any { it.kind == ReceiverKind.TV } -> ReceiverKind.TV
            else -> ReceiverKind.OTHER
        }
        return Receiver(id = idIdentity.key, name = name, model = model, kind = kind, endpoints = endpoints)
    }

    fun readiness(r: Receiver) = r.readiness(supported)

    companion object {
        /** Endpoint detail carrying the CRP receiver id, so pairing state can be applied. */
        const val DETAIL_CRP_ID = "crpId"
    }
}
