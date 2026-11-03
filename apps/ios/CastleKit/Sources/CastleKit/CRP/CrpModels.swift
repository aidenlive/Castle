import Foundation

// CRP v1 message types. They mirror packages/contracts/schema/crp-v1.schema.json exactly:
// unknown object fields are ignored (Codable's default), enum values are strict (an unknown raw value
// fails decoding). Constraints the type system cannot express (lengths, patterns, ranges, oneOf) are
// checked by `validate()`; decode through `CrpCodec` to get both.

// MARK: - Enums

public enum CrpPlatform: String, Codable, Sendable, CaseIterable {
    case android, ios, ipados, roku, web, desktop, other
}

public enum MediaKind: String, Codable, Sendable, CaseIterable {
    case video, audio, image
}

public enum MediaFormat: String, Codable, Sendable, CaseIterable {
    case hls, dash, progressive
}

public enum MediaContainer: String, Codable, Sendable, CaseIterable {
    case mp4, mov, mkv, webm, ts, mp3, aac, flac, wav, jpeg, png, gif, heic
}

public enum TextTrackFormat: String, Codable, Sendable, CaseIterable {
    case webvtt, srt, ttml
}

public enum PlaybackState: String, Codable, Sendable, CaseIterable {
    case idle, loading, buffering, playing, paused, ended, error
}

public enum RepeatMode: String, Codable, Sendable, CaseIterable {
    case off, one, all
}

public enum MediaOrigin: String, Codable, Sendable, CaseIterable {
    case local, web, network
}

public enum PairingMethod: String, Codable, Sendable, CaseIterable {
    case pin, code
}

public enum QueuePosition: String, Codable, Sendable, CaseIterable {
    case end, next
}

/// `ErrorCode` in the schema: the `code` of a non-2xx response body.
public enum CrpErrorCode: String, Codable, Sendable, CaseIterable {
    case badRequest = "bad_request"
    case unsupportedCommand = "unsupported_command"
    case unauthorized
    case pinMismatch = "pin_mismatch"
    case notFound = "not_found"
    case conflict
    case pairingExpired = "pairing_expired"
    case payloadTooLarge = "payload_too_large"
    case unsupportedMedia = "unsupported_media"
    case pairingLocked = "pairing_locked"
    case rateLimited = "rate_limited"
    case `internal`
}

/// `PlaybackErrorCode` in the schema: `status.error.code`.
public enum PlaybackErrorCode: String, Codable, Sendable, CaseIterable {
    case network
    case http403 = "http_403"
    case http404 = "http_404"
    case timeout
    case unsupportedFormat = "unsupported_format"
    case decode, drm, unknown
}

// MARK: - Media

public struct TextTrack: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var url: String
    public var language: String
    public var label: String?
    public var format: TextTrackFormat

    public init(id: String, url: String, language: String, label: String? = nil, format: TextTrackFormat) {
        self.id = id; self.url = url; self.language = language; self.label = label; self.format = format
    }
}

/// The unit of the queue. Also Castle's internal media model (architecture: "MediaItem exactly the CRP MediaItem").
public struct MediaItem: Codable, Sendable, Hashable, Identifiable {
    public static let allowedHeaderNames: Set<String> = ["Referer", "User-Agent", "Origin", "Cookie"]

    public var id: String
    /// Kept as the exact string so what is sent (and signed) is what the caller gave.
    public var url: String
    public var kind: MediaKind
    public var format: MediaFormat
    public var container: MediaContainer?
    public var mimeType: String?
    public var title: String
    public var subtitle: String?
    public var artworkUrl: String?
    public var durationMs: Int?
    public var live: Bool?
    public var imageDurationMs: Int?
    public var headers: [String: String]?
    public var textTracks: [TextTrack]?
    public var origin: MediaOrigin?

    public init(
        id: String, url: String, kind: MediaKind, format: MediaFormat, container: MediaContainer? = nil,
        mimeType: String? = nil, title: String, subtitle: String? = nil, artworkUrl: String? = nil,
        durationMs: Int? = nil, live: Bool? = nil, imageDurationMs: Int? = nil,
        headers: [String: String]? = nil, textTracks: [TextTrack]? = nil, origin: MediaOrigin? = nil
    ) {
        self.id = id; self.url = url; self.kind = kind; self.format = format; self.container = container
        self.mimeType = mimeType; self.title = title; self.subtitle = subtitle; self.artworkUrl = artworkUrl
        self.durationMs = durationMs; self.live = live; self.imageDurationMs = imageDurationMs
        self.headers = headers; self.textTracks = textTracks; self.origin = origin
    }

    public var urlValue: URL? { URL(string: url) }
    public var isLive: Bool { live ?? false }
}

// MARK: - Info

public struct Capabilities: Codable, Sendable, Hashable {
    public var kinds: [MediaKind]
    public var formats: [MediaFormat]
    public var containers: [MediaContainer]
    public var videoCodecs: [String]?
    public var audioCodecs: [String]?
    public var textTrackFormats: [TextTrackFormat]?
    public var maxVideoHeight: Int?
    public var queue: Bool
    public var seek: Bool
    public var volume: Bool
    public var requestHeaders: Bool?

    public init(
        kinds: [MediaKind], formats: [MediaFormat], containers: [MediaContainer],
        videoCodecs: [String]? = nil, audioCodecs: [String]? = nil, textTrackFormats: [TextTrackFormat]? = nil,
        maxVideoHeight: Int? = nil, queue: Bool, seek: Bool, volume: Bool, requestHeaders: Bool? = nil
    ) {
        self.kinds = kinds; self.formats = formats; self.containers = containers
        self.videoCodecs = videoCodecs; self.audioCodecs = audioCodecs; self.textTrackFormats = textTrackFormats
        self.maxVideoHeight = maxVideoHeight; self.queue = queue; self.seek = seek; self.volume = volume
        self.requestHeaders = requestHeaders
    }
}

public struct CrpReceiverIdentity: Codable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var platform: CrpPlatform
    public var model: String?
    public var appVersion: String

    public init(id: String, name: String, platform: CrpPlatform, model: String? = nil, appVersion: String) {
        self.id = id; self.name = name; self.platform = platform; self.model = model; self.appVersion = appVersion
    }
}

public struct CrpPairingInfo: Codable, Sendable, Hashable {
    public var required: Bool
    public var methods: [PairingMethod]

    public init(required: Bool, methods: [PairingMethod]) {
        self.required = required; self.methods = methods
    }
}

/// `Info` in the schema: the answer to `GET /crp/v1/info`.
public struct CrpInfo: Codable, Sendable, Hashable {
    public var protocolName: String
    public var versions: [Int]
    public var receiver: CrpReceiverIdentity
    public var capabilities: Capabilities
    public var pairing: CrpPairingInfo
    public var serverTime: Int
    /// Changes every time the receiver starts (optional; senders tolerate its absence).
    public var bootId: String?

    enum CodingKeys: String, CodingKey {
        case protocolName = "protocol"
        case versions, receiver, capabilities, pairing, serverTime, bootId
    }

    public init(versions: [Int] = [1], receiver: CrpReceiverIdentity, capabilities: Capabilities, pairing: CrpPairingInfo,
                serverTime: Int, bootId: String? = nil) {
        self.protocolName = "crp"; self.versions = versions; self.receiver = receiver
        self.capabilities = capabilities; self.pairing = pairing; self.serverTime = serverTime; self.bootId = bootId
    }
}

// MARK: - Pairing

public struct SenderIdentity: Codable, Sendable, Hashable {
    public var senderId: String
    public var senderName: String
    public var platform: CrpPlatform

    public init(senderId: String, senderName: String, platform: CrpPlatform) {
        self.senderId = senderId; self.senderName = senderName; self.platform = platform
    }
}

public typealias PairStartRequest = SenderIdentity

public struct PairStartResponse: Codable, Sendable, Hashable {
    public var pairingId: String
    public var expiresInMs: Int
    public var pinLength: Int

    public init(pairingId: String, expiresInMs: Int, pinLength: Int = 4) {
        self.pairingId = pairingId; self.expiresInMs = expiresInMs; self.pinLength = pinLength
    }
}

/// Either `{pairingId, pin}` (PIN flow) or `{code}` (QR flow), plus the sender identity.
public struct PairConfirmRequest: Codable, Sendable, Hashable {
    public var senderId: String
    public var senderName: String
    public var platform: CrpPlatform
    public var pairingId: String?
    public var pin: String?
    public var code: String?

    public init(sender: SenderIdentity, pairingId: String? = nil, pin: String? = nil, code: String? = nil) {
        self.senderId = sender.senderId; self.senderName = sender.senderName; self.platform = sender.platform
        self.pairingId = pairingId; self.pin = pin; self.code = code
    }

    public static func pin(_ pin: String, pairingId: String, sender: SenderIdentity) -> PairConfirmRequest {
        PairConfirmRequest(sender: sender, pairingId: pairingId, pin: pin)
    }

    public static func code(_ code: String, sender: SenderIdentity) -> PairConfirmRequest {
        PairConfirmRequest(sender: sender, code: code)
    }
}

public struct PairConfirmResponse: Codable, Sendable, Hashable {
    public var receiverId: String
    public var senderId: String
    /// 32 bytes, base64url without padding.
    public var secret: String

    public init(receiverId: String, senderId: String, secret: String) {
        self.receiverId = receiverId; self.senderId = senderId; self.secret = secret
    }
}

// MARK: - Status

public struct PlaybackError: Codable, Sendable, Hashable {
    public var code: PlaybackErrorCode
    public var message: String
    public var itemId: String?

    public init(code: PlaybackErrorCode, message: String, itemId: String? = nil) {
        self.code = code; self.message = message; self.itemId = itemId
    }
}

public struct Status: Codable, Sendable, Hashable {
    public var seq: Int
    public var state: PlaybackState
    public var positionMs: Int
    public var durationMs: Int?
    public var bufferedMs: Int?
    public var live: Bool?
    public var index: Int?
    public var itemId: String?
    public var queue: [MediaItem]
    public var repeatMode: RepeatMode
    public var textTrackId: String?
    public var audioTrackId: String?
    public var volume: Double?
    public var controller: String?
    public var error: PlaybackError?
    public var updatedAt: Int
    /// Changes every time the receiver starts; `seq` restarts from 0 then (optional).
    public var bootId: String?

    enum CodingKeys: String, CodingKey {
        case seq, state, positionMs, durationMs, bufferedMs, live, index, itemId, queue
        case repeatMode = "repeat"
        case textTrackId, audioTrackId, volume, controller, error, updatedAt, bootId
    }

    public init(
        seq: Int, state: PlaybackState, positionMs: Int, durationMs: Int? = nil, bufferedMs: Int? = nil,
        live: Bool? = nil, index: Int? = nil, itemId: String? = nil, queue: [MediaItem] = [],
        repeatMode: RepeatMode = .off, textTrackId: String? = nil, audioTrackId: String? = nil,
        volume: Double? = nil, controller: String? = nil, error: PlaybackError? = nil, updatedAt: Int, bootId: String? = nil
    ) {
        self.seq = seq; self.state = state; self.positionMs = positionMs; self.durationMs = durationMs
        self.bufferedMs = bufferedMs; self.live = live; self.index = index; self.itemId = itemId
        self.queue = queue; self.repeatMode = repeatMode; self.textTrackId = textTrackId
        self.audioTrackId = audioTrackId; self.volume = volume; self.controller = controller
        self.error = error; self.updatedAt = updatedAt; self.bootId = bootId
    }

    public static func idle(seq: Int = 0, at time: Int = 0) -> Status {
        Status(seq: seq, state: .idle, positionMs: 0, updatedAt: time)
    }

    /// The queue item that is current, if any.
    public var currentItem: MediaItem? {
        if let itemId, let match = queue.first(where: { $0.id == itemId }) { return match }
        if let index, queue.indices.contains(index) { return queue[index] }
        return nil
    }
}

// MARK: - Commands

public enum SeekTarget: Sendable, Hashable {
    case absolute(positionMs: Int)
    case relative(deltaMs: Int)
}

public enum CommandType: String, Codable, Sendable, CaseIterable {
    case load, play, pause, stop, seek, next, previous, jump, queueAdd, queueRemove, queueMove
    case setRepeat, setTextTrack, setAudioTrack, setVolume
}

/// The `type`-specific part of a `Command`.
public enum CommandAction: Sendable, Hashable {
    case load(items: [MediaItem], startIndex: Int? = nil, startPositionMs: Int? = nil, autoplay: Bool? = nil)
    case play
    case pause
    case stop
    case seek(SeekTarget)
    case next
    case previous
    case jump(itemId: String)
    case queueAdd(items: [MediaItem], position: QueuePosition? = nil)
    case queueRemove(itemIds: [String])
    case queueMove(itemId: String, toIndex: Int)
    case setRepeat(RepeatMode)
    case setTextTrack(trackId: String?)
    case setAudioTrack(trackId: String)
    case setVolume(level: Double)

    public var type: CommandType {
        switch self {
        case .load: .load
        case .play: .play
        case .pause: .pause
        case .stop: .stop
        case .seek: .seek
        case .next: .next
        case .previous: .previous
        case .jump: .jump
        case .queueAdd: .queueAdd
        case .queueRemove: .queueRemove
        case .queueMove: .queueMove
        case .setRepeat: .setRepeat
        case .setTextTrack: .setTextTrack
        case .setAudioTrack: .setAudioTrack
        case .setVolume: .setVolume
        }
    }
}

public struct Command: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var action: CommandAction

    public init(id: String = Command.newId(), _ action: CommandAction) {
        self.id = id; self.action = action
    }

    /// A fresh command id matching the `Id` pattern (`ios-` + 32 hex characters).
    public static func newId() -> String {
        "ios-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    enum CodingKeys: String, CodingKey {
        case id, type, items, startIndex, startPositionMs, autoplay, positionMs, deltaMs
        case itemId, position, itemIds, toIndex, mode, trackId, level
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        let type = try c.decode(CommandType.self, forKey: .type)
        switch type {
        case .load:
            action = .load(
                items: try c.decode([MediaItem].self, forKey: .items),
                startIndex: try c.decodeIfPresent(Int.self, forKey: .startIndex),
                startPositionMs: try c.decodeIfPresent(Int.self, forKey: .startPositionMs),
                autoplay: try c.decodeIfPresent(Bool.self, forKey: .autoplay)
            )
        case .play: action = .play
        case .pause: action = .pause
        case .stop: action = .stop
        case .seek:
            let position = try c.decodeIfPresent(Int.self, forKey: .positionMs)
            let delta = try c.decodeIfPresent(Int.self, forKey: .deltaMs)
            switch (position, delta) {
            case let (p?, nil): action = .seek(.absolute(positionMs: p))
            case let (nil, d?): action = .seek(.relative(deltaMs: d))
            default:
                throw DecodingError.dataCorruptedError(
                    forKey: .positionMs, in: c, debugDescription: "seek needs exactly one of positionMs or deltaMs")
            }
        case .next: action = .next
        case .previous: action = .previous
        case .jump: action = .jump(itemId: try c.decode(String.self, forKey: .itemId))
        case .queueAdd:
            action = .queueAdd(
                items: try c.decode([MediaItem].self, forKey: .items),
                position: try c.decodeIfPresent(QueuePosition.self, forKey: .position))
        case .queueRemove: action = .queueRemove(itemIds: try c.decode([String].self, forKey: .itemIds))
        case .queueMove:
            action = .queueMove(itemId: try c.decode(String.self, forKey: .itemId), toIndex: try c.decode(Int.self, forKey: .toIndex))
        case .setRepeat: action = .setRepeat(try c.decode(RepeatMode.self, forKey: .mode))
        case .setTextTrack:
            // Required key whose value may be null.
            guard c.contains(.trackId) else {
                throw DecodingError.keyNotFound(CodingKeys.trackId, .init(codingPath: c.codingPath, debugDescription: "setTextTrack needs trackId (may be null)"))
            }
            let isNull = try c.decodeNil(forKey: .trackId)
            var trackId: String? = nil
            if !isNull { trackId = try c.decode(String.self, forKey: .trackId) }
            action = .setTextTrack(trackId: trackId)
        case .setAudioTrack: action = .setAudioTrack(trackId: try c.decode(String.self, forKey: .trackId))
        case .setVolume: action = .setVolume(level: try c.decode(Double.self, forKey: .level))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(action.type, forKey: .type)
        switch action {
        case let .load(items, startIndex, startPositionMs, autoplay):
            try c.encode(items, forKey: .items)
            try c.encodeIfPresent(startIndex, forKey: .startIndex)
            try c.encodeIfPresent(startPositionMs, forKey: .startPositionMs)
            try c.encodeIfPresent(autoplay, forKey: .autoplay)
        case .play, .pause, .stop, .next, .previous:
            break
        case let .seek(target):
            switch target {
            case let .absolute(positionMs): try c.encode(positionMs, forKey: .positionMs)
            case let .relative(deltaMs): try c.encode(deltaMs, forKey: .deltaMs)
            }
        case let .jump(itemId): try c.encode(itemId, forKey: .itemId)
        case let .queueAdd(items, position):
            try c.encode(items, forKey: .items)
            try c.encodeIfPresent(position, forKey: .position)
        case let .queueRemove(itemIds): try c.encode(itemIds, forKey: .itemIds)
        case let .queueMove(itemId, toIndex):
            try c.encode(itemId, forKey: .itemId)
            try c.encode(toIndex, forKey: .toIndex)
        case let .setRepeat(mode): try c.encode(mode, forKey: .mode)
        case let .setTextTrack(trackId):
            if let trackId { try c.encode(trackId, forKey: .trackId) } else { try c.encodeNil(forKey: .trackId) }
        case let .setAudioTrack(trackId): try c.encode(trackId, forKey: .trackId)
        case let .setVolume(level): try c.encode(level, forKey: .level)
        }
    }
}

public struct CommandResult: Codable, Sendable, Hashable {
    public var id: String
    public var ok: Bool
    public var status: Status

    public init(id: String, status: Status) {
        self.id = id; self.ok = true; self.status = status
    }
}

// MARK: - Errors

public struct CrpErrorBody: Codable, Sendable, Hashable {
    public struct Detail: Codable, Sendable, Hashable {
        public var code: CrpErrorCode
        public var message: String
        public var field: String?

        public init(code: CrpErrorCode, message: String, field: String? = nil) {
            self.code = code; self.message = message; self.field = field
        }
    }

    public var error: Detail

    public init(error: Detail) { self.error = error }
}
