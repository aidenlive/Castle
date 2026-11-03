import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// UPnP AV / DLNA renderer support: device description, AVTransport and RenderingControl SOAP,
// DIDL-Lite metadata, and status polling (protocols.md, "UPnP AV / DLNA").

public struct DlnaService: Sendable, Hashable {
    public var serviceType: String
    public var serviceId: String?
    public var controlURL: URL
    public var eventSubURL: URL?
    public var scpdURL: URL?
}

public struct DlnaDevice: Sendable, Hashable {
    public var udn: String
    public var deviceType: String
    public var friendlyName: String
    public var manufacturer: String?
    public var modelName: String?
    public var modelNumber: String?
    public var location: URL
    public var services: [DlnaService]

    public static let avTransportType = "urn:schemas-upnp-org:service:AVTransport:1"
    public static let renderingControlType = "urn:schemas-upnp-org:service:RenderingControl:1"
    public static let connectionManagerType = "urn:schemas-upnp-org:service:ConnectionManager:1"

    public func service(_ typePrefix: String) -> DlnaService? {
        // Match by type without the version so AVTransport:2 also works.
        let stem = typePrefix.split(separator: ":").dropLast().joined(separator: ":")
        return services.first { $0.serviceType == typePrefix } ?? services.first { $0.serviceType.hasPrefix(stem + ":") }
    }

    public var avTransport: DlnaService? { service(Self.avTransportType) }
    public var renderingControl: DlnaService? { service(Self.renderingControlType) }
    public var connectionManager: DlnaService? { service(Self.connectionManagerType) }
    public var isMediaRenderer: Bool { deviceType.hasPrefix("urn:schemas-upnp-org:device:MediaRenderer:") || avTransport != nil }

    /// Parses a device description fetched from an SSDP `LOCATION`. Picks the MediaRenderer device when
    /// the root embeds several, and resolves relative URLs against `URLBase` or the location.
    public static func parse(_ data: Data, location: URL) -> DlnaDevice? {
        guard let root = XmlNode.parse(data), root.name == "root" else { return nil }
        let base = root.value("URLBase").flatMap { URL(string: $0) } ?? location
        let devices = root.all("device")
        guard let device = devices.first(where: { ($0.value("deviceType") ?? "").contains(":MediaRenderer:") }) ?? devices.first else { return nil }
        guard let udnRaw = device.value("UDN"), !udnRaw.isEmpty else { return nil }

        var services: [DlnaService] = []
        // Services of the chosen device and of its embedded devices.
        for s in device.all("service") {
            guard let type = s.value("serviceType"), let control = s.value("controlURL"),
                  let controlURL = resolve(control, base: base) else { continue }
            services.append(DlnaService(
                serviceType: type, serviceId: s.value("serviceId"), controlURL: controlURL,
                eventSubURL: s.value("eventSubURL").flatMap { resolve($0, base: base) },
                scpdURL: s.value("SCPDURL").flatMap { resolve($0, base: base) }))
        }
        let udn = udnRaw.lowercased().hasPrefix("uuid:") ? String(udnRaw.dropFirst(5)) : udnRaw
        return DlnaDevice(
            udn: udn, deviceType: device.value("deviceType") ?? "", friendlyName: device.value("friendlyName") ?? "TV",
            manufacturer: device.value("manufacturer"), modelName: device.value("modelName"),
            modelNumber: device.value("modelNumber"), location: location, services: services)
    }

    static func resolve(_ s: String, base: URL) -> URL? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let abs = URL(string: trimmed), abs.scheme != nil { return abs }
        let path = trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
        return URL(string: path, relativeTo: base)?.absoluteURL
    }
}

/// Per-model renderer behaviour. Entries are added from hardware testing (docs/guides/hardware-testing.md);
/// the defaults are what the UPnP AV specs require.
public struct DlnaQuirks: Sendable, Hashable {
    /// Append DLNA.ORG_OP / FLAGS to `protocolInfo` (some renderers refuse items without them).
    public var dlnaProtocolInfoFlags: Bool = true
    /// Send `Play` after `SetAVTransportURI` (most renderers need it; a few autoplay).
    public var playAfterSetURI: Bool = true
    /// The renderer honours `Seek` with `REL_TIME`.
    public var supportsSeek: Bool = true
    public var supportsHLS: Bool = false

    public init() {}

    public static func lookup(manufacturer: String?, model: String?) -> DlnaQuirks {
        // No model-specific entries yet: they need recorded exchanges from real renderers, and none
        // have been captured. Add them here keyed by manufacturer and model prefix.
        DlnaQuirks()
    }
}

public enum Dlna {
    // MARK: Time

    /// `H+:MM:SS[.F+]` → ms. `NOT_IMPLEMENTED` and empty strings → nil.
    public static func parseTime(_ s: String?) -> Int? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty, s.uppercased() != "NOT_IMPLEMENTED" else { return nil }
        let parts = s.split(separator: ":")
        guard parts.count == 3, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        let secParts = parts[2].split(separator: ".", maxSplits: 1)
        guard let sec = Int(secParts[0]) else { return nil }
        var ms = 0
        if secParts.count == 2 {
            let frac = String(secParts[1].prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            ms = Int(frac) ?? 0
        }
        return ((h * 60 + m) * 60 + sec) * 1000 + ms
    }

    /// ms → `H:MM:SS` for `Seek` targets.
    public static func formatTime(_ ms: Int) -> String {
        let total = max(0, ms) / 1000
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return "\(h):" + (m < 10 ? "0" : "") + "\(m):" + (s < 10 ? "0" : "") + "\(s)"
    }

    // MARK: Mime and protocolInfo

    public static func mimeType(for item: MediaItem) -> String {
        if let mime = item.mimeType, !mime.isEmpty { return mime }
        switch item.format {
        case .hls: return "application/vnd.apple.mpegurl"
        case .dash: return "application/dash+xml"
        case .progressive: return item.container.map { MediaTypes.mimeType(for: $0, kind: item.kind) } ?? "application/octet-stream"
        }
    }

    public static func protocolInfo(for item: MediaItem, quirks: DlnaQuirks) -> String {
        let mime = mimeType(for: item)
        guard quirks.dlnaProtocolInfoFlags else { return "http-get:*:\(mime):*" }
        // OP=01: byte seek supported (our media server honours Range). FLAGS: streaming transfer mode,
        // background transfer, DLNA v1.5 (the common value senders use).
        let op = item.kind == .image ? "" : "DLNA.ORG_OP=01;"
        let flags = item.kind == .image ? "00800000000000000000000000000000" : "01700000000000000000000000000000"
        return "http-get:*:\(mime):\(op)DLNA.ORG_CI=0;DLNA.ORG_FLAGS=\(flags)"
    }

    public static func didlLite(for item: MediaItem, quirks: DlnaQuirks = DlnaQuirks()) -> String {
        let upnpClass: String
        switch item.kind {
        case .video: upnpClass = "object.item.videoItem"
        case .audio: upnpClass = "object.item.audioItem.musicTrack"
        case .image: upnpClass = "object.item.imageItem.photo"
        }
        var res = "<res protocolInfo=\"\(XmlEscape.escape(protocolInfo(for: item, quirks: quirks)))\""
        if let d = item.durationMs { res += " duration=\"\(formatTime(d)).000\"" }
        res += ">\(XmlEscape.escape(item.url))</res>"
        var extra = ""
        if let subtitle = item.subtitle { extra += "<upnp:artist>\(XmlEscape.escape(subtitle))</upnp:artist>" }
        if let art = item.artworkUrl { extra += "<upnp:albumArtURI>\(XmlEscape.escape(art))</upnp:albumArtURI>" }
        return "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
            + "xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\" xmlns:dlna=\"urn:schemas-dlna-org:metadata-1-0/\">"
            + "<item id=\"\(XmlEscape.escape(item.id))\" parentID=\"0\" restricted=\"1\">"
            + "<dc:title>\(XmlEscape.escape(item.title))</dc:title>\(extra)<upnp:class>\(upnpClass)</upnp:class>\(res)"
            + "</item></DIDL-Lite>"
    }

    /// The containers and formats a `GetProtocolInfo` Sink list accepts.
    public static func capabilities(fromSink sink: String, quirks: DlnaQuirks) -> Capabilities {
        var containers: [MediaContainer] = []
        var kinds: Set<MediaKind> = []
        var formats: Set<MediaFormat> = []
        for entry in sink.split(separator: ",") {
            let fields = entry.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
            guard fields.count >= 3, fields[0].trimmingCharacters(in: .whitespaces) == "http-get" else { continue }
            let mime = fields[2].lowercased()
            if let c = MediaTypes.classify(contentType: mime) {
                kinds.insert(c.kind)
                formats.insert(c.format)
                if let container = c.container, !containers.contains(container) { containers.append(container) }
            }
        }
        if !quirks.supportsHLS { formats.remove(.hls) }
        return Capabilities(
            kinds: MediaKind.allCases.filter { kinds.contains($0) },
            formats: MediaFormat.allCases.filter { formats.contains($0) },
            containers: containers,
            queue: false, seek: quirks.supportsSeek, volume: true, requestHeaders: false)
    }

    /// When a renderer will not answer GetProtocolInfo: the formats nearly every DLNA TV plays.
    public static let fallbackCapabilities = Capabilities(
        kinds: [.video, .audio, .image], formats: [.progressive], containers: [.mp4, .mp3, .jpeg, .png],
        queue: false, seek: true, volume: true, requestHeaders: false)

    // MARK: SOAP

    public struct SoapRequest: Sendable, Hashable {
        public var url: URL
        public var soapAction: String
        public var body: String

        public var urlRequest: URLRequest {
            var r = URLRequest(url: url, timeoutInterval: 6)
            r.httpMethod = "POST"
            r.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
            r.setValue("\"\(soapAction)\"", forHTTPHeaderField: "SOAPACTION")
            r.httpBody = Data(body.utf8)
            return r
        }
    }

    /// One SOAP action. `arguments` are sent in order and XML-escaped.
    public static func soap(service: DlnaService, action: String, arguments: [(String, String)]) -> SoapRequest {
        let args = arguments.map { "<\($0.0)>\(XmlEscape.escape($0.1))</\($0.0)>" }.joined()
        let body = "<?xml version=\"1.0\" encoding=\"utf-8\"?>"
            + "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
            + "<s:Body><u:\(action) xmlns:u=\"\(service.serviceType)\">\(args)</u:\(action)></s:Body></s:Envelope>"
        return SoapRequest(url: service.controlURL, soapAction: "\(service.serviceType)#\(action)", body: body)
    }

    public static func setAVTransportURI(_ s: DlnaService, item: MediaItem, quirks: DlnaQuirks) -> SoapRequest {
        soap(service: s, action: "SetAVTransportURI", arguments: [
            ("InstanceID", "0"), ("CurrentURI", item.url), ("CurrentURIMetaData", didlLite(for: item, quirks: quirks)),
        ])
    }

    public static func play(_ s: DlnaService) -> SoapRequest { soap(service: s, action: "Play", arguments: [("InstanceID", "0"), ("Speed", "1")]) }
    public static func pause(_ s: DlnaService) -> SoapRequest { soap(service: s, action: "Pause", arguments: [("InstanceID", "0")]) }
    public static func stop(_ s: DlnaService) -> SoapRequest { soap(service: s, action: "Stop", arguments: [("InstanceID", "0")]) }
    public static func seek(_ s: DlnaService, toMs ms: Int) -> SoapRequest {
        soap(service: s, action: "Seek", arguments: [("InstanceID", "0"), ("Unit", "REL_TIME"), ("Target", formatTime(ms))])
    }
    public static func getTransportInfo(_ s: DlnaService) -> SoapRequest { soap(service: s, action: "GetTransportInfo", arguments: [("InstanceID", "0")]) }
    public static func getPositionInfo(_ s: DlnaService) -> SoapRequest { soap(service: s, action: "GetPositionInfo", arguments: [("InstanceID", "0")]) }
    public static func setVolume(_ s: DlnaService, percent: Int) -> SoapRequest {
        soap(service: s, action: "SetVolume", arguments: [("InstanceID", "0"), ("Channel", "Master"), ("DesiredVolume", String(min(100, max(0, percent))))])
    }
    public static func getProtocolInfo(_ s: DlnaService) -> SoapRequest { soap(service: s, action: "GetProtocolInfo", arguments: []) }

    public struct SoapFault: Error, Sendable, Hashable {
        public var code: Int?
        public var description: String
    }

    /// The output arguments of a SOAP response (`<u:ActionResponse>` children), or the UPnP fault.
    public static func parseResponse(_ data: Data, httpStatus: Int) -> Result<[String: String], SoapFault> {
        guard let root = XmlNode.parse(data) else {
            return .failure(SoapFault(code: nil, description: "HTTP \(httpStatus), unreadable body"))
        }
        if let fault = root.first("Fault") {
            let err = fault.first("UPnPError")
            return .failure(SoapFault(code: err?.value("errorCode").flatMap(Int.init),
                                      description: err?.value("errorDescription") ?? fault.value("faultstring") ?? "SOAP fault"))
        }
        guard (200..<300).contains(httpStatus), let body = root.first("Body"), let response = body.children.first else {
            return .failure(SoapFault(code: nil, description: "HTTP \(httpStatus)"))
        }
        var out: [String: String] = [:]
        for c in response.children { out[c.name] = c.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return .success(out)
    }

    /// AVTransport `CurrentTransportState` → CRP state.
    public static func state(transportState: String?, hasMedia: Bool) -> PlaybackState {
        switch transportState?.uppercased() {
        case "PLAYING": .playing
        case "PAUSED_PLAYBACK", "PAUSED_RECORDING": .paused
        case "TRANSITIONING": .buffering
        case "STOPPED": hasMedia ? .ended : .idle
        case "NO_MEDIA_PRESENT": .idle
        default: .idle
        }
    }
}
