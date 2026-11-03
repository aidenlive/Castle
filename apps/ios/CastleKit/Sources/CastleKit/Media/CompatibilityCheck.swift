import Foundation

/// What Castle learned about a file by inspecting it (codec, size), beyond what the MediaItem says.
public struct MediaHints: Sendable, Hashable {
    /// Lower-case codec names as receivers report them: `h264`, `hevc`, `vp9`, `av1`; `aac`, `ac3`, `eac3`, `mp3`, `flac`, `opus`, `alac`.
    public var videoCodec: String?
    public var audioCodec: String?
    public var videoHeight: Int?
    public var bitDepth: Int?
    /// The source is protected by DRM (FairPlay, Widevine, PlayReady). Castle never casts it (feasibility R7).
    public var isProtected: Bool

    public init(videoCodec: String? = nil, audioCodec: String? = nil, videoHeight: Int? = nil, bitDepth: Int? = nil, isProtected: Bool = false) {
        self.videoCodec = videoCodec; self.audioCodec = audioCodec; self.videoHeight = videoHeight
        self.bitDepth = bitDepth; self.isProtected = isProtected
    }
}

/// Why an item cannot go to a receiver. Each case has a sentence a person can act on (spec principle 2).
public enum IncompatibilityReason: Sendable, Hashable {
    case kind(MediaKind)
    case format(MediaFormat)
    case container(MediaContainer)
    case videoCodec(String, bitDepth: Int?)
    case audioCodec(String)
    case resolution(height: Int, max: Int)
    case requestHeaders
    case protected
    case liveNotSupported

    /// English text; the app maps reasons to its String Catalog and uses this as the source string.
    public var message: String {
        switch self {
        case let .kind(kind):
            switch kind {
            case .video: "This TV can't play videos from Castle."
            case .audio: "This TV can't play music from Castle."
            case .image: "This TV can't show photos from Castle."
            }
        case let .format(format): "This TV can't play \(Self.displayName(format)) streams."
        case let .container(container): "This TV can't play \(Self.displayName(container)) files."
        case let .videoCodec(codec, bitDepth):
            "This TV can't play \(Self.displayName(codec: codec))\(Self.bitDepthSuffix(bitDepth))."
        case let .audioCodec(codec): "This TV can't play \(Self.displayName(codec: codec)) audio."
        case let .resolution(height, max): "This video is \(height)p and this TV shows at most \(max)p."
        case .requestHeaders: "This video needs sign-in details this TV can't send."
        case .protected: "This item is copy-protected. Castle doesn't cast protected media."
        case .liveNotSupported: "This TV can't play live streams from Castle."
        }
    }

    static func bitDepthSuffix(_ bitDepth: Int?) -> String {
        guard let bitDepth, bitDepth > 8 else { return "" }
        return " \(bitDepth)-bit"
    }

    public static func displayName(_ f: MediaFormat) -> String {
        switch f {
        case .hls: "HLS"
        case .dash: "DASH"
        case .progressive: "direct"
        }
    }

    public static func displayName(_ c: MediaContainer) -> String {
        switch c {
        case .mp4: "MP4"
        case .mov: "MOV"
        case .mkv: "MKV"
        case .webm: "WebM"
        case .ts: "MPEG-TS"
        case .mp3: "MP3"
        case .aac: "AAC"
        case .flac: "FLAC"
        case .wav: "WAV"
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .gif: "GIF"
        case .heic: "HEIC"
        }
    }

    public static func displayName(codec: String) -> String {
        switch codec.lowercased() {
        case "h264", "avc", "avc1": "H.264"
        case "hevc", "h265", "hvc1", "hev1": "HEVC"
        case "vp8": "VP8"
        case "vp9": "VP9"
        case "av1": "AV1"
        case "aac": "AAC"
        case "ac3": "Dolby Digital"
        case "eac3": "Dolby Digital Plus"
        case "mp3": "MP3"
        case "flac": "FLAC"
        case "opus": "Opus"
        case "alac": "Apple Lossless"
        default: codec.uppercased()
        }
    }
}

public enum CompatibilityVerdict: Sendable, Hashable {
    case playable(MediaItem)
    case refused(MediaItem, IncompatibilityReason)

    public var item: MediaItem {
        switch self {
        case let .playable(i), let .refused(i, _): i
        }
    }

    public var reason: IncompatibilityReason? {
        if case let .refused(_, r) = self { return r }
        return nil
    }
}

/// Checks items against a receiver's capabilities before sending (spec F3, feasibility R8).
/// An incompatible item is marked with its reason and left out, never silently dropped.
public enum CompatibilityCheck {
    public static func check(_ item: MediaItem, against caps: Capabilities, hints: MediaHints? = nil) -> CompatibilityVerdict {
        if let reason = reason(item, caps, hints) { return .refused(item, reason) }
        return .playable(adjusted(item, for: caps))
    }

    /// Splits a selection, keeping selection order in both lists.
    public static func partition(_ items: [(MediaItem, MediaHints?)], against caps: Capabilities) -> (playable: [MediaItem], refused: [(MediaItem, IncompatibilityReason)]) {
        var ok: [MediaItem] = []
        var refused: [(MediaItem, IncompatibilityReason)] = []
        for (item, hints) in items {
            switch check(item, against: caps, hints: hints) {
            case let .playable(i): ok.append(i)
            case let .refused(i, r): refused.append((i, r))
            }
        }
        return (ok, refused)
    }

    static func reason(_ item: MediaItem, _ caps: Capabilities, _ hints: MediaHints?) -> IncompatibilityReason? {
        if hints?.isProtected == true { return .protected }
        guard caps.kinds.contains(item.kind) else { return .kind(item.kind) }
        guard caps.formats.contains(item.format) else { return .format(item.format) }
        if item.format == .progressive, let container = item.container, !caps.containers.contains(container) {
            return .container(container)
        }
        if let headers = item.headers, !headers.isEmpty, caps.requestHeaders != true { return .requestHeaders }
        if let hints {
            if let codec = hints.videoCodec?.lowercased(), let supported = caps.videoCodecs, !supported.isEmpty,
               !supported.contains(where: { codecMatches($0, codec) }) {
                return .videoCodec(codec, bitDepth: hints.bitDepth)
            }
            if let codec = hints.audioCodec?.lowercased(), let supported = caps.audioCodecs, !supported.isEmpty,
               !supported.contains(where: { codecMatches($0, codec) }) {
                return .audioCodec(codec)
            }
            if let h = hints.videoHeight, let maxH = caps.maxVideoHeight, maxH > 0, h > maxH, item.kind == .video {
                return .resolution(height: h, max: maxH)
            }
        }
        return nil
    }

    /// Codec names compared by family, so `avc1` matches `h264`.
    static func codecMatches(_ a: String, _ b: String) -> Bool {
        family(a) == family(b)
    }

    static func family(_ codec: String) -> String {
        switch codec.lowercased() {
        case "h264", "avc", "avc1", "avc3": "h264"
        case "hevc", "h265", "hvc1", "hev1": "hevc"
        case "vp09", "vp9": "vp9"
        case "av01", "av1": "av1"
        case "mp4a", "aac": "aac"
        case "ac-3", "ac3": "ac3"
        case "ec-3", "eac3": "eac3"
        case "mp3", ".mp3": "mp3"
        default: codec.lowercased()
        }
    }

    /// Removes text tracks the receiver cannot render (they are optional, so this is not a refusal).
    public static func adjusted(_ item: MediaItem, for caps: Capabilities) -> MediaItem {
        guard let tracks = item.textTracks, !tracks.isEmpty else { return item }
        var copy = item
        let supported = caps.textTrackFormats ?? []
        let kept = tracks.filter { supported.contains($0.format) }
        copy.textTracks = kept.isEmpty ? nil : kept
        return copy
    }
}
