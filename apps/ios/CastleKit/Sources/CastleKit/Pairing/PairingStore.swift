import Foundation
#if canImport(Security)
import Security
#endif

/// A receiver this sender has paired with. The secret never leaves the device (ADR 0003).
public struct PairedReceiver: Codable, Sendable, Hashable, Identifiable {
    public var receiverId: String
    public var name: String
    public var senderId: String
    /// base64url, no padding, 32 bytes decoded.
    public var secret: String
    /// The last address the receiver answered on. Addresses change with DHCP; discovery updates it.
    public var host: String
    public var port: Int
    public var pairedAt: Date

    public var id: String { receiverId }

    public init(receiverId: String, name: String, senderId: String, secret: String, host: String, port: Int, pairedAt: Date = Date()) {
        self.receiverId = receiverId; self.name = name; self.senderId = senderId; self.secret = secret
        self.host = host; self.port = port; self.pairedAt = pairedAt
    }

    public var credentials: CrpCredentials? {
        CrpCredentials(senderId: senderId, base64urlSecret: secret)
    }
}

/// Where pairing secrets live (architecture: Pairing module, `PairingStore`).
public protocol PairingStore: Sendable {
    func all() async -> [PairedReceiver]
    func receiver(id: String) async -> PairedReceiver?
    func save(_ receiver: PairedReceiver) async throws
    func remove(id: String) async throws
}

public actor InMemoryPairingStore: PairingStore {
    private var items: [String: PairedReceiver]

    public init(_ initial: [PairedReceiver] = []) {
        items = Dictionary(initial.map { ($0.receiverId, $0) }, uniquingKeysWith: { _, new in new })
    }

    public func all() -> [PairedReceiver] { items.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    public func receiver(id: String) -> PairedReceiver? { items[id] }
    public func save(_ receiver: PairedReceiver) { items[receiver.receiverId] = receiver }
    public func remove(id: String) { items[id] = nil }
}

#if canImport(Security)
public struct KeychainError: Error, Sendable, Hashable {
    public let status: Int32
}

/// Pairing records as generic-password items: one per receiver, this-device-only, not synced.
public actor KeychainPairingStore: PairingStore {
    public static let defaultService = "com.aidenlive.castle.crp-pairing"
    private let service: String

    public init(service: String = KeychainPairingStore.defaultService) {
        self.service = service
    }

    private func baseQuery() -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        #if os(macOS)
        q[kSecUseDataProtectionKeychain as String] = true
        #endif
        return q
    }

    public func all() -> [PairedReceiver] {
        var query = baseQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let rows = result as? [[String: Any]] else { return [] }
        let decoder = JSONDecoder()
        return rows.compactMap { row in
            (row[kSecValueData as String] as? Data).flatMap { try? decoder.decode(PairedReceiver.self, from: $0) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func receiver(id: String) -> PairedReceiver? {
        var query = baseQuery()
        query[kSecAttrAccount as String] = id
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(PairedReceiver.self, from: data)
    }

    public func save(_ receiver: PairedReceiver) throws {
        let data = try JSONEncoder().encode(receiver)
        var match = baseQuery()
        match[kSecAttrAccount as String] = receiver.receiverId
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(match as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = match
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecAttrSynchronizable as String] = false
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    public func remove(id: String) throws {
        var query = baseQuery()
        query[kSecAttrAccount as String] = id
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
#endif
