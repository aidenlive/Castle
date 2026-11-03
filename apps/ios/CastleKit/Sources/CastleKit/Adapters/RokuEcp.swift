import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What `GET http://<roku>:8060/query/device-info` says about a Roku.
public struct RokuDeviceInfo: Sendable, Hashable {
    public var serialNumber: String
    public var deviceId: String?
    public var udn: String?
    public var vendorName: String?
    public var modelName: String?
    public var modelNumber: String?
    /// The name the owner gave it (`user-device-name`), else `friendly-device-name`.
    public var name: String
    public var isTV: Bool
    public var supportsAirPlay: Bool
    public var softwareVersion: String?
    /// `ecp-setting-mode` on firmware that reports it: `enabled`, `limited`, `disabled`, …
    public var ecpSettingMode: String?

    public static func parse(_ data: Data) -> RokuDeviceInfo? {
        guard let root = XmlNode.parse(data), root.name == "device-info" else { return nil }
        guard let serial = root.value("serial-number"), !serial.isEmpty else { return nil }
        let name = [root.value("user-device-name"), root.value("friendly-device-name"), root.value("default-device-name"), root.value("model-name")]
            .compactMap { $0 }.first { !$0.isEmpty } ?? "Roku"
        return RokuDeviceInfo(
            serialNumber: serial,
            deviceId: root.value("device-id"),
            udn: root.value("udn"),
            vendorName: root.value("vendor-name"),
            modelName: root.value("model-name"),
            modelNumber: root.value("model-number"),
            name: name,
            isTV: root.value("is-tv") == "true",
            supportsAirPlay: root.value("supports-airplay") == "true",
            softwareVersion: root.value("software-version"),
            ecpSettingMode: root.value("ecp-setting-mode")
        )
    }

    public var reportsLimitedMode: Bool { ecpSettingMode?.lowercased() == "limited" }
}

/// The result of asking a Roku to start the Castle channel (crp-v1.md #8, ADR 0006).
public enum RokuLaunchOutcome: Sendable, Hashable {
    case launched
    /// "Control by mobile apps" is Limited or off and launch was refused.
    case limitedMode
    /// The Castle channel is not installed.
    case notInstalled
    case refused(httpStatus: Int)
}

/// Uses ECP for exactly two things: device-info and one launch of the Castle channel. No keypresses.
public struct RokuEcpLauncher: Sendable {
    public static let port = 8060
    public static let deepLinkContentId = "castle.receiver"
    public static let mediaType = "shortFormVideo"

    /// `dev` for a side-loaded build, the store channel id for the published one.
    public var channelId: String
    private let transport: any HTTPTransport

    public init(channelId: String = "dev", transport: any HTTPTransport = URLSessionTransport.shared) {
        self.channelId = channelId; self.transport = transport
    }

    public func deviceInfo(host: String, timeout: TimeInterval = 3) async throws -> RokuDeviceInfo {
        guard let url = URL(string: "\(URL.httpBase(host: host, port: Self.port)!.absoluteString)/query/device-info") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "GET"
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200, let info = RokuDeviceInfo.parse(data) else { throw URLError(.cannotParseResponse) }
        return info
    }

    public func launchURL(host: String) -> URL? {
        var c = URLComponents()
        c.scheme = "http"
        c.host = host
        c.port = Self.port
        c.path = "/launch/\(channelId)"
        c.queryItems = [URLQueryItem(name: "contentId", value: Self.deepLinkContentId), URLQueryItem(name: "mediaType", value: Self.mediaType)]
        return c.url
    }

    public func launchCastle(host: String) async throws -> RokuLaunchOutcome {
        guard let url = launchURL(host: host) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.httpBody = Data()
        let (data, response) = try await transport.send(request)
        return Self.outcome(httpStatus: response.statusCode, body: data)
    }

    /// Classifies a launch answer. Limited mode answers 403 and/or says so in the body.
    public static func outcome(httpStatus: Int, body: Data) -> RokuLaunchOutcome {
        let text = String(decoding: body.prefix(2048), as: UTF8.self).lowercased()
        if text.contains("limited mode") || text.contains("not allowed") { return .limitedMode }
        switch httpStatus {
        case 200..<300: return .launched
        case 403: return .limitedMode
        case 404: return .notInstalled
        default: return .refused(httpStatus: httpStatus)
        }
    }

    public enum WaitResult: Sendable, Hashable {
        case ready(CrpInfo)
        case outcome(RokuLaunchOutcome)
        /// Launched, but no CRP receiver answered within the wait.
        case didNotStart
    }

    /// Launches the channel, then polls CRP `info` for up to `wait` (crp-v1.md #8: 15 s).
    public func launchAndWait(host: String, crpPort: Int = CrpClient.defaultPort, wait: Duration = .seconds(15)) async -> WaitResult {
        do {
            let outcome = try await launchCastle(host: host)
            guard outcome == .launched else { return .outcome(outcome) }
        } catch {
            return .outcome(.refused(httpStatus: 0))
        }
        let client = CrpClient(host: host, port: crpPort, transport: transport)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: wait)
        while clock.now < deadline {
            if Task.isCancelled { return .didNotStart }
            if let info = try? await client.info(timeout: 1) { return .ready(info) }
            try? await Task.sleep(for: .milliseconds(700))
        }
        return .didNotStart
    }
}
