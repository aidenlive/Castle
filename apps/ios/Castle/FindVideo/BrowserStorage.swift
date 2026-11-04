import Foundation
import WebKit
import CastleKit

/// Find video's own web storage: persistent (sign-ins survive relaunch), separate from Safari and from
/// any other web view, clearable in Settings (ADR 0011).
@MainActor
enum BrowserStorage {
    /// Fixed so the same store opens on every launch. `WKWebsiteDataStore(forIdentifier:)` is iOS 17+.
    private static let identifier = UUID(uuidString: "6C3A4F1E-2B7D-4E0A-9C5B-CA57E0F1D0B1")!

    /// One instance for the app's lifetime; every Find video web view shares it.
    static let shared = WKWebsiteDataStore(forIdentifier: identifier)

    /// Removes cookies, caches, local storage and every other website data type.
    static func clear() async {
        let store = shared
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { c.resume() }
        }
        AirPlayCookieHandOff.shared.removeAll()
    }

    /// Every cookie in the store, as Sendable values. Converted inside the callback so no `HTTPCookie`
    /// leaves the main actor.
    static func cookies() async -> [BrowserCookie] {
        let store = shared.httpCookieStore
        return await withCheckedContinuation { (c: CheckedContinuation<[BrowserCookie], Never>) in
            store.getAllCookies { cookies in
                c.resume(returning: cookies.map(BrowserCookie.init(cookie:)))
            }
        }
    }
}

extension BrowserCookie {
    nonisolated init(cookie: HTTPCookie) {
        self.init(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path,
                  isSecure: cookie.isSecure, expires: cookie.expiresDate)
    }
}

/// Cookies for AirPlay items, keyed by item id. AirPlay can't take `MediaItem.headers`, but an
/// `AVURLAsset` takes cookies through the documented `AVURLAssetHTTPCookiesKey`; `AirPlayConnection`
/// reads them here when it loads the item.
@MainActor
final class AirPlayCookieHandOff {
    static let shared = AirPlayCookieHandOff()
    private var byItem: [String: String] = [:]

    func set(_ cookieHeader: String, forItem id: String) { byItem[id] = cookieHeader }

    func removeAll() { byItem = [:] }

    /// `HTTPCookie`s for loading `url`, scoped to its host.
    func cookies(forItem id: String, url: URL) -> [HTTPCookie] {
        guard let header = byItem[id], let host = url.host else { return [] }
        let secure = url.scheme?.lowercased() == "https"
        return header.split(separator: ";").compactMap { pair in
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            var properties: [HTTPCookiePropertyKey: Any] = [.name: parts[0], .value: parts[1], .domain: host, .path: "/"]
            if secure { properties[.secure] = "TRUE" }
            return HTTPCookie(properties: properties)
        }
    }
}
