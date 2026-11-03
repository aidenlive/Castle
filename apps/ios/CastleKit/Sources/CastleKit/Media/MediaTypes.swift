import Foundation

/// What a URL, file name or content type says about media: kind, CRP format, container.
public struct MediaClassification: Sendable, Hashable {
    public var kind: MediaKind
    public var format: MediaFormat
    public var container: MediaContainer?
    public var mimeType: String

    public init(kind: MediaKind, format: MediaFormat, container: MediaContainer?, mimeType: String) {
        self.kind = kind; self.format = format; self.container = container; self.mimeType = mimeType
    }
}

public enum MediaTypes {
    /// By lower-cased file extension.
    static let byExtension: [String: MediaClassification] = [
        "mp4": .init(kind: .video, format: .progressive, container: .mp4, mimeType: "video/mp4"),
        "m4v": .init(kind: .video, format: .progressive, container: .mp4, mimeType: "video/x-m4v"),
        "mov": .init(kind: .video, format: .progressive, container: .mov, mimeType: "video/quicktime"),
        "qt": .init(kind: .video, format: .progressive, container: .mov, mimeType: "video/quicktime"),
        "mkv": .init(kind: .video, format: .progressive, container: .mkv, mimeType: "video/x-matroska"),
        "webm": .init(kind: .video, format: .progressive, container: .webm, mimeType: "video/webm"),
        "ts": .init(kind: .video, format: .progressive, container: .ts, mimeType: "video/mp2t"),
        "m2ts": .init(kind: .video, format: .progressive, container: .ts, mimeType: "video/mp2t"),
        "mts": .init(kind: .video, format: .progressive, container: .ts, mimeType: "video/mp2t"),
        "mp3": .init(kind: .audio, format: .progressive, container: .mp3, mimeType: "audio/mpeg"),
        "aac": .init(kind: .audio, format: .progressive, container: .aac, mimeType: "audio/aac"),
        "m4a": .init(kind: .audio, format: .progressive, container: .mp4, mimeType: "audio/mp4"),
        "flac": .init(kind: .audio, format: .progressive, container: .flac, mimeType: "audio/flac"),
        "wav": .init(kind: .audio, format: .progressive, container: .wav, mimeType: "audio/wav"),
        "jpg": .init(kind: .image, format: .progressive, container: .jpeg, mimeType: "image/jpeg"),
        "jpeg": .init(kind: .image, format: .progressive, container: .jpeg, mimeType: "image/jpeg"),
        "png": .init(kind: .image, format: .progressive, container: .png, mimeType: "image/png"),
        "gif": .init(kind: .image, format: .progressive, container: .gif, mimeType: "image/gif"),
        "heic": .init(kind: .image, format: .progressive, container: .heic, mimeType: "image/heic"),
        "heif": .init(kind: .image, format: .progressive, container: .heic, mimeType: "image/heif"),
        "m3u8": .init(kind: .video, format: .hls, container: nil, mimeType: "application/vnd.apple.mpegurl"),
        "mpd": .init(kind: .video, format: .dash, container: nil, mimeType: "application/dash+xml"),
    ]

    /// By lower-cased content type without parameters.
    static let byContentType: [String: MediaClassification] = {
        var map: [String: MediaClassification] = [:]
        for (_, c) in byExtension { map[c.mimeType] = c }
        let extra: [(String, String)] = [
            ("application/x-mpegurl", "m3u8"), ("audio/mpegurl", "m3u8"), ("audio/x-mpegurl", "m3u8"),
            ("audio/mp3", "mp3"), ("audio/x-m4a", "m4a"), ("audio/x-flac", "flac"), ("audio/x-wav", "wav"),
            ("audio/wave", "wav"), ("audio/vnd.wave", "wav"), ("audio/aacp", "aac"), ("image/jpg", "jpg"),
            ("video/mpeg2", "ts"), ("video/vnd.dlna.mpeg-tts", "ts"), ("video/mkv", "mkv"),
        ]
        for (mime, ext) in extra {
            if var c = byExtension[ext] { c.mimeType = mime; map[mime] = c }
        }
        return map
    }()

    public static func classify(pathExtension ext: String) -> MediaClassification? {
        byExtension[ext.lowercased()]
    }

    public static func classify(url: URL) -> MediaClassification? {
        classify(pathExtension: url.pathExtension)
    }

    public static func classify(fileName: String) -> MediaClassification? {
        classify(pathExtension: (fileName as NSString).pathExtension)
    }

    public static func classify(contentType: String) -> MediaClassification? {
        let bare = contentType.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        return byContentType[bare]
    }

    /// Content-Type for serving a container.
    public static func mimeType(for container: MediaContainer, kind: MediaKind) -> String {
        switch container {
        case .mp4: kind == .audio ? "audio/mp4" : "video/mp4"
        case .mov: "video/quicktime"
        case .mkv: "video/x-matroska"
        case .webm: kind == .audio ? "audio/webm" : "video/webm"
        case .ts: "video/mp2t"
        case .mp3: "audio/mpeg"
        case .aac: "audio/aac"
        case .flac: "audio/flac"
        case .wav: "audio/wav"
        case .jpeg: "image/jpeg"
        case .png: "image/png"
        case .gif: "image/gif"
        case .heic: "image/heic"
        }
    }

    /// Content-Type by file name, `application/octet-stream` when unknown.
    public static func contentType(forFileName name: String) -> String {
        classify(fileName: name)?.mimeType ?? "application/octet-stream"
    }
}
