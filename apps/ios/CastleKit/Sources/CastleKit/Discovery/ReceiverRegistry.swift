import Foundation

/// One discovery result: "this protocol reaches this device, here".
public struct Sighting: Sendable, Hashable {
    /// The protocol's stable identity for the device: `crp:<id>`, `cast:<id>`, `upnp:<UDN>`, `roku:<serial>`.
    public var identity: String
    /// Other keys that name the same physical device, such as `host:<ip>`. One device found by two
    /// protocols (Castle channel and ECP on one Roku) shares the host alias, so the two merge.
    public var aliases: Set<String>
    public var name: String
    public var model: String?
    public var kind: ReceiverKind
    public var endpoint: Endpoint
    public var seenAt: Date

    public init(identity: String, aliases: Set<String> = [], name: String, model: String? = nil, kind: ReceiverKind,
                endpoint: Endpoint, seenAt: Date = Date()) {
        self.identity = identity; self.aliases = aliases; self.name = name; self.model = model
        self.kind = kind; self.endpoint = endpoint; self.seenAt = seenAt
    }

    /// The conventional host alias.
    public static func hostAlias(_ host: String) -> String { "host:\(host.lowercased())" }

    var allKeys: Set<String> { aliases.union([identity]) }
}

/// Merges sightings from every discovery method into one `Receiver` per physical device (ADR 0007).
///
/// Identity rules:
/// - Sightings that share any key (identity or alias) are the same device.
/// - A receiver keeps the id it was first given, so list rows stay put while more protocols are found.
/// - A second sighting for the same protocol replaces that endpoint (new address, new capabilities).
/// - The name comes from the most-preferred protocol that has one (the CRP name is the one the user set
///   on the TV for Castle); the kind from the most specific report.
public actor ReceiverRegistry {
    private struct Entry {
        var receiver: Receiver
        var keys: Set<String>
        /// Name and kind as reported per protocol, to recompute after merges and removals.
        var reports: [EndpointProtocol: (name: String, model: String?, kind: ReceiverKind)]
    }

    private var entries: [String: Entry] = [:]
    private var keyIndex: [String: String] = [:]
    private var observers: [UUID: AsyncStream<[Receiver]>.Continuation] = [:]

    public init() {}

    /// Current receivers, sorted by name.
    public func snapshot() -> [Receiver] {
        entries.values.map(\.receiver).sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func receiver(id: String) -> Receiver? { entries[id]?.receiver }

    /// The receiver that a key (identity or alias) belongs to.
    public func receiver(forKey key: String) -> Receiver? {
        keyIndex[key].flatMap { entries[$0]?.receiver }
    }

    /// A stream of snapshots: the current one first, then one per change.
    public func updates() -> AsyncStream<[Receiver]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [Receiver].self, bufferingPolicy: .bufferingNewest(1))
        let token = UUID()
        observers[token] = continuation
        continuation.yield(snapshot())
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(token) }
        }
        return stream
    }

    private func removeObserver(_ token: UUID) { observers[token] = nil }

    @discardableResult
    public func record(_ sighting: Sighting) -> Receiver {
        let keys = sighting.allKeys
        let matches = Set(keys.compactMap { keyIndex[$0] }).sorted { lhs, rhs in
            // Keep the oldest receiver's id when merging.
            (entries[lhs]?.receiver.lastSeen ?? .distantFuture, lhs) < (entries[rhs]?.receiver.lastSeen ?? .distantFuture, rhs)
        }

        var entry: Entry
        if let primary = matches.first, var existing = entries[primary] {
            // Fold any other matching receivers into the primary one.
            for other in matches.dropFirst() {
                guard let o = entries.removeValue(forKey: other) else { continue }
                existing.keys.formUnion(o.keys)
                for ep in o.receiver.endpoints where existing.receiver.endpoint(ep.endpointProtocol) == nil {
                    existing.receiver.endpoints.append(ep)
                }
                existing.reports.merge(o.reports) { current, _ in current }
                existing.receiver.lastSeen = max(existing.receiver.lastSeen, o.receiver.lastSeen)
            }
            entry = existing
        } else {
            entry = Entry(
                receiver: Receiver(id: sighting.identity, name: sighting.name, model: sighting.model, kind: sighting.kind,
                                   endpoints: [], lastSeen: sighting.seenAt),
                keys: [], reports: [:])
        }

        entry.keys.formUnion(keys)
        let p = sighting.endpoint.endpointProtocol
        entry.receiver.endpoints.removeAll { $0.endpointProtocol == p }
        entry.receiver.endpoints.append(sighting.endpoint)
        entry.receiver.endpoints.sort { $0.endpointProtocol < $1.endpointProtocol }
        entry.reports[p] = (sighting.name, sighting.model, sighting.kind)
        entry.receiver.lastSeen = max(entry.receiver.lastSeen, sighting.seenAt)
        Self.applyReports(&entry)

        entries[entry.receiver.id] = entry
        for key in entry.keys { keyIndex[key] = entry.receiver.id }
        publish()
        return entry.receiver
    }

    /// Drops one protocol's endpoint (e.g. a Bonjour service went away). Removes the receiver when no endpoints remain.
    public func remove(_ p: EndpointProtocol, fromKey key: String) {
        guard let id = keyIndex[key], var entry = entries[id] else { return }
        entry.receiver.endpoints.removeAll { $0.endpointProtocol == p }
        entry.reports[p] = nil
        if entry.receiver.endpoints.isEmpty {
            entries[id] = nil
            for k in entry.keys where keyIndex[k] == id { keyIndex[k] = nil }
        } else {
            Self.applyReports(&entry)
            entries[id] = entry
        }
        publish()
    }

    /// Updates an endpoint in place (e.g. after pairing changes its state).
    public func update(receiverId: String, _ p: EndpointProtocol, _ change: @Sendable (inout Endpoint) -> Void) {
        guard var entry = entries[receiverId], let i = entry.receiver.endpoints.firstIndex(where: { $0.endpointProtocol == p }) else { return }
        change(&entry.receiver.endpoints[i])
        entries[receiverId] = entry
        publish()
    }

    /// Forgets receivers not seen since `date`.
    public func expire(notSeenSince date: Date) {
        let stale = entries.values.filter { $0.receiver.lastSeen < date }
        guard !stale.isEmpty else { return }
        for entry in stale {
            entries[entry.receiver.id] = nil
            for k in entry.keys where keyIndex[k] == entry.receiver.id { keyIndex[k] = nil }
        }
        publish()
    }

    public func removeAll() {
        entries = [:]; keyIndex = [:]
        publish()
    }

    private static func applyReports(_ entry: inout Entry) {
        let ordered = entry.reports.sorted { $0.key < $1.key }
        if let named = ordered.first(where: { !$0.value.name.isEmpty }) {
            entry.receiver.name = named.value.name
        }
        if let model = ordered.compactMap({ $0.value.model }).first {
            entry.receiver.model = model
        }
        if let kind = ordered.map(\.value.kind).max(by: { $0.specificity < $1.specificity }) {
            entry.receiver.kind = kind
        }
    }

    private func publish() {
        let snap = snapshot()
        for c in observers.values { c.yield(snap) }
    }
}
