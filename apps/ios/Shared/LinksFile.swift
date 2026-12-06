import Foundation
import CastleKit

/// Where recent links and favourites live (ADR 0014): `links.json` in the app group container, so the
/// "Cast with Castle" extension records shared links in the same lists. The container is included in the
/// device's own backup (the lists are the person's, not secrets). "Remember recent links" is in the app
/// group's defaults, so the extension honours it too. Compiled into both the app and the extension.
enum LinksFile {
    static let rememberKey = "links.remember"

    /// The app group container, or Application Support when the group is unavailable (unsigned builds).
    static var url: URL {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ShareInbox.appGroup) {
            return group.appendingPathComponent(LinkLibraryFile.fileName)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent(LinkLibraryFile.fileName)
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: ShareInbox.appGroup) ?? .standard
    }

    /// "Remember recent links": on unless the person turned it off.
    static var remember: Bool {
        defaults.object(forKey: rememberKey) as? Bool ?? true
    }

    static func setRemember(_ on: Bool) {
        defaults.set(on, forKey: rememberKey)
    }

    /// Records shared links straight into the file (the extension has no store). Blocking file I/O:
    /// call it off the main actor.
    static func recordVisits(_ urls: [URL], title: String?, at date: Date = Date()) {
        guard !urls.isEmpty, remember else { return }
        let at = LinkLibrary.timestamp(date)
        LinkLibraryFile.update(at: url, remember: true) { library in
            for link in urls { library.visit(link.absoluteString, title: title, at: at) }
        }
    }
}
