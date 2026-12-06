import Foundation

/// A link opened through Castle (ADR 0014). `url` is always normalised (`LinkNormalizer`).
public struct RecentLink: Codable, Sendable, Hashable, Identifiable {
    public var url: String
    public var title: String
    public var visits: Int
    /// Unix milliseconds.
    public var lastVisitedAt: Int64

    public var id: String { url }
    public var lastVisited: Date { LinkLibrary.date(lastVisitedAt) }
    /// The site, without `www.`.
    public var site: String { LinkNormalizer.displayHost(url) }

    public init(url: String, title: String, visits: Int, lastVisitedAt: Int64) {
        self.url = url; self.title = title; self.visits = visits; self.lastVisitedAt = lastVisitedAt
    }
}

/// A saved link, in the person's order, with an editable name.
public struct FavoriteLink: Codable, Sendable, Hashable, Identifiable {
    public var url: String
    /// The name shown: the page title until renamed.
    public var title: String
    /// The title it was saved with; an empty rename restores it.
    public var pageTitle: String
    /// Unix milliseconds.
    public var addedAt: Int64

    public var id: String { url }
    public var site: String { LinkNormalizer.displayHost(url) }

    public init(url: String, title: String, pageTitle: String, addedAt: Int64) {
        self.url = url; self.title = title; self.pageTitle = pageTitle; self.addedAt = addedAt
    }

    private enum CodingKeys: String, CodingKey { case url, title, pageTitle, addedAt }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = try c.decode(String.self, forKey: .url)
        title = try c.decode(String.self, forKey: .title)
        pageTitle = try c.decodeIfPresent(String.self, forKey: .pageTitle) ?? title
        addedAt = try c.decodeIfPresent(Int64.self, forKey: .addedAt) ?? 0
    }
}

/// Recent links and favourites (ADR 0014): a value type whose operations are the ones in
/// `packages/contracts/fixtures/links/README.md`. Invalid input (non-http links) is ignored, never an error.
/// Codable to the `links.json` v1 shape `{ "version": 1, "recents": [...], "favorites": [...] }`;
/// `remember` is a setting, kept by the app, not in the file.
public struct LinkLibrary: Sendable, Hashable, Codable {
    public static let version = 1
    public static let maxRecents = 100
    public static let maxFavorites = 500
    public static let maxNameLength = 200

    /// Newest first, at most `maxRecents`.
    public private(set) var recents: [RecentLink]
    /// In the person's order, at most `maxFavorites`.
    public private(set) var favorites: [FavoriteLink]
    /// Off: visits record nothing; existing recents stay.
    public var remember: Bool

    public init(recents: [RecentLink] = [], favorites: [FavoriteLink] = [], remember: Bool = true) {
        self.recents = []
        self.favorites = []
        self.remember = remember
        // Through the same rules as the operations: normalised, unique, capped.
        for r in recents {
            guard let n = LinkNormalizer.normalize(r.url), !self.recents.contains(where: { $0.url == n }),
                  self.recents.count < Self.maxRecents else { continue }
            var copy = r
            copy.url = n
            copy.visits = max(1, r.visits)
            if copy.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { copy.title = LinkNormalizer.displayHost(n) }
            self.recents.append(copy)
        }
        for f in favorites {
            guard let n = LinkNormalizer.normalize(f.url), !self.favorites.contains(where: { $0.url == n }),
                  self.favorites.count < Self.maxFavorites else { continue }
            var copy = f
            copy.url = n
            if copy.pageTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { copy.pageTitle = LinkNormalizer.displayHost(n) }
            if copy.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { copy.title = copy.pageTitle }
            self.favorites.append(copy)
        }
    }

    // MARK: Operations (the contract)

    /// Records a visit: added at the top or moved there, `visits` + 1, `lastVisitedAt = at`; the title is
    /// replaced only by a non-empty one. Returns whether anything changed.
    @discardableResult
    public mutating func visit(_ url: String, title: String?, at: Int64) -> Bool {
        guard remember, let n = LinkNormalizer.normalize(url) else { return false }
        let t = Self.trimmed(title)
        var entry: RecentLink
        if let i = recents.firstIndex(where: { $0.url == n }) {
            entry = recents.remove(at: i)
        } else {
            entry = RecentLink(url: n, title: t ?? LinkNormalizer.displayHost(n), visits: 0, lastVisitedAt: at)
        }
        if let t { entry.title = t }
        entry.visits += 1
        entry.lastVisitedAt = at
        recents.insert(entry, at: 0)
        if recents.count > Self.maxRecents { recents.removeLast(recents.count - Self.maxRecents) }
        return true
    }

    /// Turns recording on or off. Off keeps existing recents.
    public mutating func setRemember(_ on: Bool) {
        remember = on
    }

    @discardableResult
    public mutating func removeRecent(_ url: String) -> Bool {
        guard let n = LinkNormalizer.normalize(url), let i = recents.firstIndex(where: { $0.url == n }) else { return false }
        recents.remove(at: i)
        return true
    }

    public mutating func clearRecents() {
        recents = []
    }

    /// Adds at the end if absent: titled by the argument, else the recent's title, else the host.
    /// No change if present, or when the list is full.
    @discardableResult
    public mutating func favorite(_ url: String, title: String?, at: Int64) -> Bool {
        guard let n = LinkNormalizer.normalize(url), !favorites.contains(where: { $0.url == n }),
              favorites.count < Self.maxFavorites else { return false }
        let page = Self.trimmed(title) ?? recents.first(where: { $0.url == n })?.title ?? LinkNormalizer.displayHost(n)
        favorites.append(FavoriteLink(url: n, title: page, pageTitle: page, addedAt: at))
        return true
    }

    @discardableResult
    public mutating func unfavorite(_ url: String) -> Bool {
        guard let n = LinkNormalizer.normalize(url), let i = favorites.firstIndex(where: { $0.url == n }) else { return false }
        favorites.remove(at: i)
        return true
    }

    /// Trims; empty restores the title the favourite was saved with; longer than `maxNameLength` is cut.
    @discardableResult
    public mutating func rename(_ url: String, name: String) -> Bool {
        guard let n = LinkNormalizer.normalize(url), let i = favorites.firstIndex(where: { $0.url == n }) else { return false }
        let t = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
        let new = t.isEmpty ? favorites[i].pageTitle : t
        guard new != favorites[i].title else { return false }
        favorites[i].title = new
        return true
    }

    /// Moves a favourite to index `to` (in the list without it), clamped.
    @discardableResult
    public mutating func move(_ url: String, to: Int) -> Bool {
        guard let n = LinkNormalizer.normalize(url), let i = favorites.firstIndex(where: { $0.url == n }) else { return false }
        let f = favorites.remove(at: i)
        let target = max(0, min(to, favorites.count))
        favorites.insert(f, at: target)
        return target != i
    }

    public func isFavorite(_ url: String) -> Bool {
        guard let n = LinkNormalizer.normalize(url) else { return false }
        return favorites.contains { $0.url == n }
    }

    public func favorite(for url: String) -> FavoriteLink? {
        guard let n = LinkNormalizer.normalize(url) else { return nil }
        return favorites.first { $0.url == n }
    }

    // MARK: Beyond the contract

    /// A page title learned after the visit was recorded (Find video's `<title>` arriving late): replaces a
    /// recent's title without counting a visit. Never touches favourites' names.
    @discardableResult
    public mutating func refreshTitle(_ url: String, title: String?) -> Bool {
        guard let t = Self.trimmed(title), let n = LinkNormalizer.normalize(url),
              let i = recents.firstIndex(where: { $0.url == n }), recents[i].title != t else { return false }
        recents[i].title = t
        return true
    }

    // MARK: Time

    public static func timestamp(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    public static func date(_ ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    private static func trimmed(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    // MARK: Codable (links.json v1)

    private enum CodingKeys: String, CodingKey { case version, recents, favorites }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "links.json version \(version)")
        }
        self.init(recents: try c.decodeIfPresent([RecentLink].self, forKey: .recents) ?? [],
                  favorites: try c.decodeIfPresent([FavoriteLink].self, forKey: .favorites) ?? [])
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version)
        try c.encode(recents, forKey: .recents)
        try c.encode(favorites, forKey: .favorites)
    }
}

/// `links.json` on disk. Writes are atomic; a file that can't be read is kept beside it as
/// `links.json.bad` and the lists start empty, so one bad write never loses the app.
public enum LinkLibraryFile {
    public static let fileName = "links.json"

    /// The library in `url`; empty when there is no file. A corrupt file is moved to `<name>.bad`.
    public static func load(from url: URL) -> LinkLibrary {
        guard FileManager.default.fileExists(atPath: url.path) else { return LinkLibrary() }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(LinkLibrary.self, from: data)
        } catch {
            quarantine(url)
            return LinkLibrary()
        }
    }

    public static func save(_ library: LinkLibrary, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(library).write(to: url, options: .atomic)
    }

    /// Read, change, write: for a second process (the share extension) that has no store of its own.
    @discardableResult
    public static func update(at url: URL, remember: Bool, _ change: (inout LinkLibrary) -> Void) -> LinkLibrary {
        var library = load(from: url)
        library.remember = remember
        let before = library
        change(&library)
        if library != before { try? save(library, to: url) }
        return library
    }

    public static func badURL(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".bad")
    }

    private static func quarantine(_ url: URL) {
        let bad = badURL(for: url)
        let fm = FileManager.default
        try? fm.removeItem(at: bad)
        if (try? fm.moveItem(at: url, to: bad)) == nil {
            try? fm.removeItem(at: url)
        }
    }
}
