import Foundation
import Observation
import CastleKit

/// The PIN flow for a Castle receiver (spec F2): launch the channel over ECP if needed, `pair/start`,
/// four digits, `pair/confirm`, secret into the Keychain.
@MainActor @Observable
final class PairingFlow: Identifiable {
    enum Step: Equatable {
        case launching
        case starting
        case enterPin
        case confirming
        case paired
        case failed(Failure)
    }

    enum Failure: Equatable {
        /// Roku "Control by mobile apps" is Limited or off.
        case limitedMode
        case notInstalled
        case didNotStart
        case locked
        case unreachable
        case other(String)
    }

    let id = UUID()
    private(set) var receiver: Receiver
    private(set) var step: Step = .starting
    var pin = ""
    /// The sentence under the PIN cells, if any.
    private(set) var pinMessage: String?
    private(set) var pinExpired = false
    /// Increments on a wrong PIN; the view shakes on change.
    private(set) var mismatchCount = 0
    private(set) var expiresAt: Date?

    @ObservationIgnored private let sender: SenderIdentity
    @ObservationIgnored private let store: any PairingStore
    @ObservationIgnored private let registry: ReceiverRegistry
    @ObservationIgnored private var client: CrpClient?
    @ObservationIgnored private var pairingId: String?
    @ObservationIgnored var onPaired: ((Receiver) -> Void)?

    init(receiver: Receiver, sender: SenderIdentity, store: any PairingStore, registry: ReceiverRegistry) {
        self.receiver = receiver; self.sender = sender; self.store = store; self.registry = registry
    }

    func begin() async {
        pin = ""
        pinMessage = nil
        pinExpired = false
        if let crp = receiver.endpoint(.crp) {
            client = CrpClient(host: crp.host, port: crp.port ?? CrpClient.defaultPort)
            await startPin()
        } else if let ecp = receiver.endpoint(.ecp) {
            await launchChannel(host: ecp.host)
        } else {
            step = .failed(.other(String(localized: "This device can't pair with Castle.")))
        }
    }

    /// "Open Castle on your TV instead": the user starts the channel by hand; check for it.
    func retryAfterManualOpen() async {
        guard let host = receiver.endpoints.first(where: { !$0.host.isEmpty })?.host else { return }
        step = .launching
        let c = CrpClient(host: host)
        for _ in 0..<5 {
            if let info = try? await c.info(timeout: 2) {
                await adopt(info: info, host: host, port: CrpClient.defaultPort)
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
        step = .failed(.didNotStart)
    }

    func requestNewPin() async {
        pin = ""
        pinMessage = nil
        pinExpired = false
        await startPin()
    }

    /// Called when four digits are in.
    func submit() async {
        guard pin.count == 4, let client, let pairingId else { return }
        step = .confirming
        do {
            let response = try await client.pairConfirm(.pin(pin, pairingId: pairingId, sender: sender))
            await finish(response: response, host: client.host, port: client.port)
        } catch let e as CrpClientError {
            switch e.code {
            case .pinMismatch:
                mismatchCount += 1
                pinMessage = String(localized: "That PIN doesn't match the one on the TV.")
                step = .enterPin
            case .pairingExpired, .notFound:
                pinExpired = true
                pinMessage = String(localized: "That PIN has expired.")
                step = .enterPin
            case .pairingLocked:
                step = .failed(.locked)
            default:
                step = .failed(e.code == nil && e.httpStatus == nil ? .unreachable : .other(CastSession.describe(e)))
            }
        } catch {
            step = .failed(.other(CastSession.describe(error)))
        }
    }

    // MARK: -

    private func startPin() async {
        guard let client else { return }
        step = .starting
        do {
            let response = try await client.pairStart(sender)
            pairingId = response.pairingId
            expiresAt = Date().addingTimeInterval(TimeInterval(response.expiresInMs) / 1000)
            step = .enterPin
        } catch let e as CrpClientError {
            if case .unreachable = e { step = .failed(.unreachable) } else { step = .failed(.other(CastSession.describe(e))) }
        } catch {
            step = .failed(.other(CastSession.describe(error)))
        }
    }

    private func launchChannel(host: String) async {
        step = .launching
        let launcher = RokuEcpLauncher(channelId: BuildConfig.rokuChannelId)
        switch await launcher.launchAndWait(host: host) {
        case let .ready(info):
            await adopt(info: info, host: host, port: CrpClient.defaultPort)
        case .outcome(.limitedMode):
            step = .failed(.limitedMode)
        case .outcome(.notInstalled):
            step = .failed(.notInstalled)
        case .outcome:
            step = .failed(.didNotStart)
        case .didNotStart:
            step = .failed(.didNotStart)
        }
    }

    /// A CRP receiver answered at `host`: record it and pair (or finish, if it needs no pairing).
    private func adopt(info: CrpInfo, host: String, port: Int) async {
        let paired = await store.receiver(id: info.receiver.id) != nil
        receiver = await registry.record(DiscoveryService.crpSighting(info, host: host, port: port, paired: paired))
        client = CrpClient(host: host, port: port)
        if !info.pairing.required || paired {
            step = .paired
            onPaired?(receiver)
        } else {
            await startPin()
        }
    }

    private func finish(response: PairConfirmResponse, host: String, port: Int) async {
        let record = PairedReceiver(receiverId: response.receiverId, name: receiver.name, senderId: response.senderId,
                                    secret: response.secret, host: host, port: port)
        do {
            try await store.save(record)
        } catch {
            step = .failed(.other(String(localized: "Castle couldn't save the pairing on this phone.")))
            return
        }
        await registry.update(receiverId: receiver.id, .crp) { $0.pairing = .paired }
        receiver = await registry.receiver(id: receiver.id) ?? receiver
        step = .paired
        onPaired?(receiver)
    }
}

/// QR pairing: `castle://pair?…` opened by the camera (spec F2). Skips `pair/start`.
enum QRPairing {
    @MainActor
    static func pair(_ link: PairingLink, sender: SenderIdentity, store: any PairingStore, registry: ReceiverRegistry) async throws -> Receiver {
        let client = CrpClient(host: link.host, port: link.port)
        let info = try await client.info()
        guard info.receiver.id == link.receiverId else {
            throw AdapterError.receiver(String(localized: "A different TV answered at that address. Scan the code again."))
        }
        let response = try await client.pairConfirm(.code(link.code, sender: sender))
        try await store.save(PairedReceiver(receiverId: response.receiverId, name: info.receiver.name, senderId: response.senderId,
                                            secret: response.secret, host: link.host, port: link.port))
        return await registry.record(DiscoveryService.crpSighting(info, host: link.host, port: link.port, paired: true))
    }
}
