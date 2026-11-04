import Foundation

/// Hand-off from the "Cast with Castle" share extension to the app, through the app group container.
///
/// The extension copies shared files into `Inbox/<entry id>/` and appends an entry to `inbox.json`.
/// The app reads and clears the inbox when it becomes active, then asks which TV to use.
/// Compiled into both the app and the extension (no CastleKit dependency in the extension).
enum ShareInbox {
    static let appGroup = "group.com.aidenlive.castle"

    struct Entry: Codable, Sendable, Hashable, Identifiable {
        enum Kind: String, Codable, Sendable { case file, url }
        var id: String
        var kind: Kind
        /// For files: the path relative to the inbox directory.
        var relativePath: String?
        /// For URLs: the shared web address.
        var url: URL?
        var title: String
        var createdAt: Date
        /// For URLs: the extension already found that steps 1–2 play nothing here, so the app opens the
        /// page in Find video (ADR 0011). Optional so older inboxes still decode.
        var needsBrowser: Bool? = nil
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("Inbox", isDirectory: true)
    }

    private static var manifestURL: URL? { containerURL?.appendingPathComponent("inbox.json") }

    static func read() -> [Entry] {
        guard let url = manifestURL, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([Entry].self, from: data)) ?? []
    }

    static func append(_ entries: [Entry]) throws {
        guard let dir = containerURL, let url = manifestURL else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let all = read() + entries
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(all).write(to: url, options: .atomic)
    }

    /// Absolute file URL of a file entry.
    static func fileURL(for entry: Entry) -> URL? {
        guard let rel = entry.relativePath else { return nil }
        return containerURL?.appendingPathComponent(rel)
    }

    /// A fresh directory for one entry's file.
    static func makeEntryDirectory(id: String) throws -> URL {
        guard let dir = containerURL?.appendingPathComponent(id, isDirectory: true) else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Removes the manifest (the app has taken the entries) but leaves files until `removeFiles`.
    static func clearManifest() {
        guard let url = manifestURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func removeFiles(for entries: [Entry]) {
        guard let dir = containerURL else { return }
        for e in entries where e.kind == .file {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(e.id, isDirectory: true))
        }
    }
}
