import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CastleKit

/// "Cast with Castle": copies shared videos, photos, music and links into the app group inbox.
/// A share extension cannot open its app, so it says plainly what happens next: open Castle and
/// choose a TV; the items wait at the top of the device list.
final class ShareViewController: UIViewController {
    private let state = ShareState()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(state: state) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        Task { await collect(providers) }
    }

    private func collect(_ providers: [NSItemProvider]) async {
        var entries: [ShareInbox.Entry] = []
        for provider in providers {
            if let entry = await Self.entry(from: provider) { entries.append(entry) }
        }
        // One shared web link: find out now what Castle can do with it, so the sheet can say so.
        var note: ShareState.LinkNote?
        if entries.count == 1, entries[0].kind == .url, let url = entries[0].url {
            let resolution = await withTimeout(.seconds(6)) { try? await UrlResolver().resolveLink(url) }
            switch resolution {
            case let .protectedSite(site)?:
                state.phase = .protectedSite(site.name)
                return
            case .drmProtected?:
                state.phase = .copyProtected
                return
            case .needsBrowser?:
                entries[0].needsBrowser = true
                note = .findVideo
            case .media?, nil:
                break
            }
        }
        do {
            guard !entries.isEmpty else {
                state.phase = .nothing
                return
            }
            try ShareInbox.append(entries)
            state.phase = .saved(entries.count, note)
        } catch {
            state.phase = .failed
        }
    }

    private static let fileTypes: [UTType] = [.movie, .image, .audio]

    private static func entry(from provider: NSItemProvider) async -> ShareInbox.Entry? {
        for type in fileTypes where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            if let entry = await copyFile(provider, type: type) { return entry }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = await loadURL(provider), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                return ShareInbox.Entry(id: UUID().uuidString, kind: .url, relativePath: nil, url: url,
                                        title: url.host ?? url.absoluteString, createdAt: Date())
            }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
           let text = await loadText(provider), let url = firstWebURL(in: text) {
            return ShareInbox.Entry(id: UUID().uuidString, kind: .url, relativePath: nil, url: url,
                                    title: url.host ?? url.absoluteString, createdAt: Date())
        }
        return nil
    }

    /// The provider's file exists only inside the callback, so the copy happens there.
    private static func copyFile(_ provider: NSItemProvider, type: UTType) async -> ShareInbox.Entry? {
        let id = UUID().uuidString
        guard let dir = try? ShareInbox.makeEntryDirectory(id: id) else { return nil }
        let suggested = provider.suggestedName
        return await withCheckedContinuation { (c: CheckedContinuation<ShareInbox.Entry?, Never>) in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { @Sendable url, _ in
                guard let url else { c.resume(returning: nil); return }
                var name = url.lastPathComponent
                if let suggested, !suggested.isEmpty, (suggested as NSString).pathExtension.isEmpty {
                    name = suggested + "." + url.pathExtension
                }
                let dest = dir.appendingPathComponent(name)
                do {
                    try FileManager.default.copyItem(at: url, to: dest)
                    c.resume(returning: ShareInbox.Entry(
                        id: id, kind: .file, relativePath: "\(id)/\(name)", url: nil,
                        title: (name as NSString).deletingPathExtension, createdAt: Date()))
                } catch {
                    c.resume(returning: nil)
                }
            }
        }
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { (c: CheckedContinuation<URL?, Never>) in
            _ = provider.loadObject(ofClass: URL.self) { @Sendable url, _ in c.resume(returning: url) }
        }
    }

    private static func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            _ = provider.loadObject(ofClass: String.self) { @Sendable text, _ in c.resume(returning: text) }
        }
    }

    private static func firstWebURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).first {
            ["http", "https"].contains($0.scheme?.lowercased() ?? "")
        }
    }
}

@MainActor @Observable
final class ShareState {
    enum LinkNote: Equatable { case findVideo }
    enum Phase: Equatable { case working, saved(Int, LinkNote?), nothing, failed, protectedSite(String), copyProtected }
    var phase: Phase = .working
}

struct ShareView: View {
    let state: ShareState
    let done: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: CastleMetrics.space4) {
                switch state.phase {
                case .working:
                    ProgressView()
                    Text("Getting your items ready…")
                case let .saved(count, note):
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(CastleColor.primary)
                        .accessibilityHidden(true)
                    Text("^[\(count) item](inflect: true) saved for Castle").castleText(.headlineXs)
                    Text(note == .findVideo
                         ? String(localized: "This page has no video file Castle can read. Open Castle: the page opens in Find video. Press play there.")
                         : String(localized: "Open Castle and choose a TV. Your items wait at the top of the list."))
                        .multilineTextAlignment(.center)
                        .castleText(.bodyMd)
                        .foregroundStyle(CastleColor.onSurface2)
                case let .protectedSite(name):
                    Text("\(name) plays only in its own app. Open it there and use its AirPlay or Chromecast button.")
                        .multilineTextAlignment(.center)
                case .copyProtected:
                    Text("This video is copy-protected. Castle doesn't cast protected media.")
                        .multilineTextAlignment(.center)
                case .nothing:
                    Text("Castle can cast videos, photos, music and web links. There's nothing like that here.")
                        .multilineTextAlignment(.center)
                case .failed:
                    Text("Castle couldn't save these items. Check that there's free space on this device.")
                        .multilineTextAlignment(.center)
                }
            }
            .padding(CastleMetrics.space6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Cast with Castle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done).disabled(state.phase == .working).tint(CastleColor.primary)
                }
            }
        }
    }
}
