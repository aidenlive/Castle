@preconcurrency import AVFoundation
import CoreTransferable
import UniformTypeIdentifiers
import CastleKit

/// A file received from PhotosPicker, copied out of the system's temporary location.
struct PickedFile: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in try PickedFile(copying: received.file) }
        FileRepresentation(importedContentType: .image) { received in try PickedFile(copying: received.file) }
        FileRepresentation(importedContentType: .audio) { received in try PickedFile(copying: received.file) }
    }

    init(url: URL) { self.url = url }

    /// The received file is deleted when the closure returns, so copy it.
    init(copying source: URL) throws {
        url = try LocalMediaStore.copyIn(source)
    }
}

/// Castle's own copies of picked and shared files, removed when the session ends.
enum LocalMediaStore {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("CastleMedia", isDirectory: true)
    }

    static func copyIn(_ source: URL) throws -> URL {
        let dir = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(source.lastPathComponent.isEmpty ? "media" : source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }

    /// For `fileImporter` results, which are security-scoped.
    static func copyScoped(_ url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try copyIn(url)
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}

/// A MediaItem ready to send, with what inspection learned for the compatibility check.
struct PreparedMedia: Sendable, Identifiable {
    var item: MediaItem
    var hints: MediaHints?
    var id: String { item.id }
}

enum MediaPrepareError: Error, Sendable {
    case notMedia(String)
    case noWifi
    case server(String)
}

/// Turns local files into served MediaItems (architecture: Media, `MediaResolver`).
enum MediaPreparer {
    static func newItemId() -> String {
        "m-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))
    }

    /// Inspects a local file, publishes it on the media server, and returns the item.
    static func prepare(file: URL, server: MediaServer, host: String) async throws -> PreparedMedia {
        let type = UTType(filenameExtension: file.pathExtension)
        var classification = MediaTypes.classify(url: file)
        if classification == nil, let type {
            if type.conforms(to: .mpeg4Movie) { classification = MediaTypes.classify(pathExtension: "mp4") }
            else if type.conforms(to: .quickTimeMovie) { classification = MediaTypes.classify(pathExtension: "mov") }
            else if type.conforms(to: .jpeg) { classification = MediaTypes.classify(pathExtension: "jpg") }
            else if type.conforms(to: .png) { classification = MediaTypes.classify(pathExtension: "png") }
            else if type.conforms(to: .heic) || type.conforms(to: .heif) { classification = MediaTypes.classify(pathExtension: "heic") }
            else if type.conforms(to: .mpeg4Audio) { classification = MediaTypes.classify(pathExtension: "m4a") }
            else if type.conforms(to: .mp3) { classification = MediaTypes.classify(pathExtension: "mp3") }
        }
        guard let classification else {
            throw MediaPrepareError.notMedia(file.lastPathComponent)
        }

        let title = file.deletingPathExtension().lastPathComponent
        var hints: MediaHints?
        var durationMs: Int?
        if classification.kind != .image {
            let inspected = await inspect(file)
            hints = inspected.hints
            durationMs = inspected.durationMs
        }

        let url: URL
        do {
            url = try server.publish(fileURL: file, contentType: classification.mimeType, host: host)
        } catch {
            throw MediaPrepareError.server(String(describing: error))
        }
        let item = MediaItem(
            id: newItemId(), url: url.absoluteString, kind: classification.kind, format: classification.format,
            container: classification.container, mimeType: classification.mimeType,
            title: String((title.isEmpty ? String(localized: "Untitled") : title).prefix(200)),
            durationMs: durationMs, imageDurationMs: classification.kind == .image ? 6000 : nil, origin: .local)
        return PreparedMedia(item: item, hints: hints)
    }

    /// Codec, height, HDR (as 10-bit), protection and duration via AVFoundation.
    static func inspect(_ file: URL) async -> (hints: MediaHints, durationMs: Int?) {
        let asset = AVURLAsset(url: file)
        var hints = MediaHints()
        var durationMs: Int?
        if case let (duration, protected)? = try? await asset.load(.duration, .hasProtectedContent) {
            hints.isProtected = protected
            if duration.isNumeric { durationMs = Int(duration.seconds * 1000) }
        }
        if let video = try? await asset.loadTracks(withMediaType: .video).first,
           case let (descriptions, size, characteristics)? = try? await video.load(.formatDescriptions, .naturalSize, .mediaCharacteristics) {
            if let d = descriptions.first { hints.videoCodec = codecName(CMFormatDescriptionGetMediaSubType(d)) }
            hints.videoHeight = Int(min(abs(size.width), abs(size.height)).rounded())
            if characteristics.contains(.containsHDRVideo) { hints.bitDepth = 10 }
        }
        if let audio = try? await asset.loadTracks(withMediaType: .audio).first,
           let descriptions = try? await audio.load(.formatDescriptions), let d = descriptions.first {
            hints.audioCodec = codecName(CMFormatDescriptionGetMediaSubType(d))
        }
        return (hints, durationMs)
    }

    /// FourCC → the codec names receivers report.
    static func codecName(_ fourCC: FourCharCode) -> String {
        let chars = [24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((fourCC >> $0) & 0xff))) }
        let code = String(chars).trimmingCharacters(in: .whitespaces).lowercased()
        switch code {
        case "avc1", "avc3": return "h264"
        case "hvc1", "hev1", "dvh1", "dvhe": return "hevc"
        case "vp09": return "vp9"
        case "av01": return "av1"
        case "aac", "mp4a": return "aac"
        case "ac-3": return "ac3"
        case "ec-3": return "eac3"
        case ".mp3": return "mp3"
        case "flac": return "flac"
        case "alac": return "alac"
        case "opus": return "opus"
        case "lpcm": return "pcm"
        default: return code
        }
    }
}
