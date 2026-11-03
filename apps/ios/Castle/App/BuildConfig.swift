import Foundation
import UIKit
import CastleKit

/// Build-time switches (project.yml) and values from Info.plist.
enum BuildConfig {
    /// `CASTLE_MULTICAST=YES` builds sign with Castle-Multicast.entitlements and enable SSDP multicast
    /// (ADR 0007). Without it, iOS discovery is Bonjour, the AirPlay picker, unicast SSDP, the /24 sweep,
    /// QR and manual address.
    static let multicastEnabled: Bool = {
        #if CASTLE_MULTICAST
        return true
        #else
        return false
        #endif
    }()

    /// The Google Cast application id (`CASTLE_CAST_APP_ID`, default the Default Media Receiver, ADR 0009).
    static let castAppId: String = info("CastleCastAppID") ?? "CC1AD845"

    /// The Castle Roku channel id for ECP launch: `dev` for side-loaded builds (`CASTLE_ROKU_CHANNEL_ID`).
    static let rokuChannelId: String = info("CastleRokuChannelID") ?? "dev"

    static let appGroup = ShareInbox.appGroup

    static let version: String = {
        let v = info("CFBundleShortVersionString") ?? "0.0.0"
        let b = info("CFBundleVersion") ?? "0"
        return "\(v) (\(b))"
    }()

    private static func info(_ key: String) -> String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: key) as? String, !s.isEmpty, !s.hasPrefix("$(") else { return nil }
        return s
    }
}

/// This phone as a CRP sender. `senderId` is stable per install; it is not secret.
enum SenderProfile {
    private static let key = "castle.senderId"

    @MainActor
    static func current() -> SenderIdentity {
        let defaults = UserDefaults.standard
        let id: String
        if let saved = defaults.string(forKey: key) {
            id = saved
        } else {
            id = "ios-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12))
            defaults.set(id, forKey: key)
        }
        let device = UIDevice.current
        // Since iOS 16 this is the model name ("iPhone") unless the user-assigned-name entitlement is granted.
        let name = String(device.name.prefix(100))
        let platform: CrpPlatform = device.userInterfaceIdiom == .pad ? .ipados : .ios
        return SenderIdentity(senderId: id, senderName: name.isEmpty ? "iPhone" : name, platform: platform)
    }
}

/// Resumes a non-throwing continuation once, from any thread.
final class OnceContinuation<T: Sendable>: @unchecked Sendable {
    private var continuation: CheckedContinuation<T, Never>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<T, Never>) { self.continuation = continuation }

    func resume(_ value: T) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(returning: value)
    }
}
