import Foundation

/// The sender-held queue for receivers without a native one (AirPlay, DLNA): spec "App-side queue".
/// It follows the same rules as a CRP receiver's queue (crp-v1.md #6 state rules), so the UI behaves
/// the same whichever receiver is in use.
public struct AppQueue: Sendable, Hashable {
    public private(set) var items: [MediaItem]
    /// Index of the current item; nil when idle or ended.
    public private(set) var index: Int?
    public var repeatMode: RepeatMode
    /// True after the last item finished with repeat off.
    public private(set) var ended: Bool

    public init(items: [MediaItem] = [], startIndex: Int = 0, repeatMode: RepeatMode = .off) {
        self.items = items
        self.index = items.isEmpty ? nil : min(max(0, startIndex), items.count - 1)
        self.repeatMode = repeatMode
        self.ended = false
    }

    public var current: MediaItem? { index.map { items[$0] } }
    public var isEmpty: Bool { items.isEmpty }
    public var hasNext: Bool { guard let index else { return false }; return index + 1 < items.count || repeatMode == .all }
    public var hasPrevious: Bool { index != nil }

    public enum QueueError: Error, Sendable, Hashable {
        case emptyQueue
        case duplicateId(String)
        case unknownId(String)
    }

    /// Replaces the queue (CRP `load`).
    public mutating func load(_ newItems: [MediaItem], startIndex: Int = 0) throws {
        guard !newItems.isEmpty else { throw QueueError.emptyQueue }
        if let dup = Self.firstDuplicate(newItems.map(\.id)) { throw QueueError.duplicateId(dup) }
        items = newItems
        index = min(max(0, startIndex), newItems.count - 1)
        ended = false
    }

    /// `next`: moves on; at the end with repeat off the queue ends (returns nil). Repeat `all` wraps.
    @discardableResult
    public mutating func next() throws -> MediaItem? {
        guard !items.isEmpty else { throw QueueError.emptyQueue }
        let i = index ?? -1
        if i + 1 < items.count {
            index = i + 1
        } else if repeatMode == .all {
            index = 0
        } else {
            index = nil
            ended = true
            return nil
        }
        ended = false
        return current
    }

    /// `previous`: restarts the current item when more than 5 s in, else moves back one (staying on
    /// the first item). Returns the item to play and whether it is a restart of the same item.
    @discardableResult
    public mutating func previous(positionMs: Int) throws -> (item: MediaItem, restart: Bool) {
        guard !items.isEmpty else { throw QueueError.emptyQueue }
        guard let i = index else {
            index = items.count - 1
            ended = false
            return (items[items.count - 1], false)
        }
        if positionMs > 5000 || i == 0 {
            return (items[i], true)
        }
        index = i - 1
        return (items[i - 1], false)
    }

    /// What plays when the current item finishes on its own.
    @discardableResult
    public mutating func itemDidEnd() -> MediaItem? {
        guard let i = index else { return nil }
        if repeatMode == .one { return items[i] }
        return (try? next()) ?? nil
    }

    public mutating func jump(to itemId: String) throws -> MediaItem {
        guard let i = items.firstIndex(where: { $0.id == itemId }) else { throw QueueError.unknownId(itemId) }
        index = i
        ended = false
        return items[i]
    }

    /// `queueAdd`. Returns the item to start when the queue was idle or ended (the first added item).
    @discardableResult
    public mutating func add(_ newItems: [MediaItem], position: QueuePosition = .end) throws -> MediaItem? {
        guard !newItems.isEmpty else { throw QueueError.emptyQueue }
        let ids = Set(items.map(\.id))
        if let dup = newItems.first(where: { ids.contains($0.id) })?.id ?? Self.firstDuplicate(newItems.map(\.id)) {
            throw QueueError.duplicateId(dup)
        }
        let wasIdle = index == nil
        let insertAt: Int
        switch position {
        case .end: insertAt = items.count
        case .next: insertAt = index.map { $0 + 1 } ?? items.count
        }
        items.insert(contentsOf: newItems, at: insertAt)
        if wasIdle {
            index = insertAt
            ended = false
            return items[insertAt]
        }
        return nil
    }

    /// `queueRemove`. Returns the item that should now play if the current one was removed
    /// (the item now at that index, else the last item), or nil when the queue became empty.
    public mutating func remove(_ itemIds: [String]) throws -> (currentRemoved: Bool, nowPlaying: MediaItem?) {
        for id in itemIds where !items.contains(where: { $0.id == id }) { throw QueueError.unknownId(id) }
        let currentId = current?.id
        let removeSet = Set(itemIds)
        let oldIndex = index
        // Items before the current one shift the index down.
        let removedBefore = oldIndex.map { i in items[..<i].filter { removeSet.contains($0.id) }.count } ?? 0
        items.removeAll { removeSet.contains($0.id) }
        guard let oldIndex else { return (false, nil) }
        if let currentId, !removeSet.contains(currentId) {
            index = oldIndex - removedBefore
            return (false, nil)
        }
        if items.isEmpty {
            index = nil
            return (true, nil)
        }
        let newIndex = min(oldIndex - removedBefore, items.count - 1)
        index = newIndex
        return (true, items[newIndex])
    }

    /// `queueMove`.
    public mutating func move(_ itemId: String, to toIndex: Int) throws {
        guard let from = items.firstIndex(where: { $0.id == itemId }) else { throw QueueError.unknownId(itemId) }
        let currentId = current?.id
        let item = items.remove(at: from)
        let target = min(max(0, toIndex), items.count)
        items.insert(item, at: target)
        if let currentId { index = items.firstIndex { $0.id == currentId } }
    }

    public mutating func clear() {
        items = []; index = nil; ended = false
    }

    /// Fills the queue fields of a Status reported by a single-item adapter.
    public func apply(to status: Status) -> Status {
        var s = status
        s.queue = items
        s.index = index
        s.itemId = current?.id
        s.repeatMode = repeatMode
        if ended { s.state = .ended }
        return s
    }

    static func firstDuplicate(_ ids: [String]) -> String? {
        var seen: Set<String> = []
        for id in ids { if !seen.insert(id).inserted { return id } }
        return nil
    }
}
