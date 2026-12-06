import Foundation
import Observation
import CastleKit

/// Recent links and favourites (ADR 0014) for the app's screens. The rules are `LinkLibrary`'s (CastleKit,
/// tested against the shared fixtures); this adds the clock, the "Remember recent links" setting and the
/// file. Every change writes `links.json` atomically off the main actor, one write after another; the
/// share extension writes the same file, so the store reloads when the app becomes active.
@MainActor @Observable
final class LinksStore {
    private(set) var library: LinkLibrary

    @ObservationIgnored private let fileURL: URL
    /// The last disk operation: each new one waits for it, so writes land in order.
    @ObservationIgnored private var diskTail: Task<Void, Never>?
    /// Bumped by every local change; a reload that started before a change is not applied over it.
    @ObservationIgnored private var generation = 0

    init(fileURL: URL = LinksFile.url) {
        self.fileURL = fileURL
        // A small file (≤ 600 entries), read once at launch so the lists are there on first paint.
        var loaded = LinkLibraryFile.load(from: fileURL)
        loaded.remember = LinksFile.remember
        library = loaded
    }

    var recents: [RecentLink] { library.recents }
    var favorites: [FavoriteLink] { library.favorites }

    /// "Remember recent links" (Settings › Links). Settable, so a `Toggle` binds to it through `@Bindable`.
    var remember: Bool {
        get { library.remember }
        set {
            guard newValue != library.remember else { return }
            library.setRemember(newValue)
            LinksFile.setRemember(newValue)
        }
    }

    // MARK: Reading

    func isFavorite(_ url: URL?) -> Bool {
        guard let url else { return false }
        return library.isFavorite(url.absoluteString)
    }

    func isFavorite(_ url: String) -> Bool { library.isFavorite(url) }

    /// Only http and https links can be recorded or saved.
    static func canSave(_ url: URL?) -> Bool {
        guard let url else { return false }
        return LinkNormalizer.normalize(url) != nil
    }

    // MARK: Changing

    /// A link entered the flow (pasted, typed, shared, loaded in Find video, tapped in these lists).
    func visit(_ url: URL, title: String? = nil) {
        change { $0.visit(url.absoluteString, title: title, at: Self.now) }
    }

    /// A page title learned after the visit was recorded (no visit counted).
    func refreshTitle(_ url: URL, title: String?) {
        change { $0.refreshTitle(url.absoluteString, title: title) }
    }

    func favorite(_ url: String, title: String? = nil) {
        change { $0.favorite(url, title: title, at: Self.now) }
    }

    func unfavorite(_ url: String) {
        change { $0.unfavorite(url) }
    }

    /// The Find video star and the Save buttons.
    func toggleFavorite(_ url: URL, title: String?) {
        let link = url.absoluteString
        if library.isFavorite(link) { unfavorite(link) } else { favorite(link, title: title) }
    }

    func rename(_ url: String, to name: String) {
        change { $0.rename(url, name: name) }
    }

    /// From `.onMove`: SwiftUI's destination counts the moved row still in place.
    func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard source.count == 1, let from = source.first, library.favorites.indices.contains(from) else { return }
        let url = library.favorites[from].url
        change { $0.move(url, to: destination > from ? destination - 1 : destination) }
    }

    func removeRecent(_ url: String) {
        change { $0.removeRecent(url) }
    }

    func clearRecents() {
        change { library in
            guard !library.recents.isEmpty else { return false }
            library.clearRecents()
            return true
        }
    }

    // MARK: Disk

    /// Picks up links the share extension recorded while Castle was in the background.
    func reload() {
        let startedAt = generation
        let file = fileURL
        let previous = diskTail
        let read = Task.detached(priority: .userInitiated) { () -> LinkLibrary in
            await previous?.value
            return LinkLibraryFile.load(from: file)
        }
        diskTail = Task.detached { _ = await read.value }
        Task { [weak self] in
            var loaded = await read.value
            guard let self, self.generation == startedAt else { return }
            loaded.remember = self.library.remember
            if loaded != self.library { self.library = loaded }
        }
    }

    private func change(_ operation: (inout LinkLibrary) -> Bool) {
        var next = library
        guard operation(&next) else { return }
        library = next
        generation += 1
        save(next)
    }

    private func save(_ snapshot: LinkLibrary) {
        let file = fileURL
        let previous = diskTail
        diskTail = Task.detached(priority: .utility) {
            await previous?.value
            try? LinkLibraryFile.save(snapshot, to: file)
        }
    }

    private static var now: Int64 { LinkLibrary.timestamp(Date()) }
}
