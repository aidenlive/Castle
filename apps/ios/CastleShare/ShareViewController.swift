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
            // Shared links go to Recent (ADR 0014), titled by the page when it was read.
            var pageTitle: String?
            if case let .media(found)? = resolution { pageTitle = found.first?.pageTitle }
            await Self.recordLinks([url], title: pageTitle)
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
        } else {
            await Self.recordLinks(entries.compactMap { $0.kind == .url ? $0.url : nil }, title: nil)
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

    /// Into `links.json` in the app group, off the main actor; the app reloads it when it becomes active.
    private static func recordLinks(_ urls: [URL], title: String?) async {
        guard !urls.isEmpty else { return }
        await Task.detached(priority: .utility) { LinksFile.recordVisits(urls, title: title) }.value
    }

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

/// The share sheet in the person's look and colour (read from the app group, ADR 0013).
struct ShareView: View {
    let state: ShareState
    let done: () -> Void
    @State private var appearance = Appearance()

    var body: some View {
        ShareContent(state: state, done: done)
            .castleTheme(look: appearance.look, family: appearance.primaryFamily)
    }
}

private struct ShareContent: View {
    let state: ShareState
    let done: () -> Void
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: CastleMetrics.space3) {
                CastleMark(size: LookMetrics.markHeader)
                Text("Cast with Castle")
                    .castleText(.headlineXs)
                    .foregroundStyle(theme.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: CastleMetrics.space2)
                Button { done() } label: {
                    Text("Done")
                        .castleText(.labelLg)
                        .foregroundStyle(theme.onPrimary)
                        .padding(.horizontal, CastleMetrics.space5)
                        .frame(minHeight: CastleMetrics.target)
                        .background(theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(state.phase == .working)
                .opacity(state.phase == .working ? 0.4 : 1)
            }
            .padding(.horizontal, LookMetrics.screenPadding)
            .padding(.vertical, CastleMetrics.space4)

            Spacer(minLength: CastleMetrics.space4)
            VStack(alignment: theme.look == .gallery ? .leading : .center, spacing: CastleMetrics.space4) {
                symbol
                Text(headline)
                    .castleDisplay(theme.look == .gallery ? CGFloat(CastleType.headlineLg.size) : CGFloat(CastleType.headlineMd.size), tracking: -0.025)
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(theme.look == .gallery ? .leading : .center)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .castleText(.bodyMd)
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(theme.look == .gallery ? .leading : .center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 520, alignment: theme.look == .gallery ? .leading : .center)
            .padding(.horizontal, LookMetrics.screenPadding)
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82), value: state.phase)
            Spacer(minLength: CastleMetrics.space8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: theme.look == .gallery ? .leading : .center)
        .background(theme.background.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: state.phase) { _, new in
            if case .saved = new { return true }
            return false
        }
    }

    @ViewBuilder
    private var symbol: some View {
        switch state.phase {
        case .working:
            ProgressView().controlSize(.large).tint(theme.primary)
        case .saved:
            Image(systemName: "checkmark")
                .font(.system(size: CastleMetrics.iconXl + 6, weight: .semibold))
                .foregroundStyle(theme.onPrimary)
                .frame(width: CastleMetrics.space10, height: CastleMetrics.space10)
                .background(theme.primary, in: Circle())
                .transition(.scale.combined(with: .opacity))
                .accessibilityHidden(true)
        case .protectedSite, .copyProtected:
            Image(systemName: "lock")
                .font(.system(size: CastleMetrics.iconXl + 6))
                .foregroundStyle(theme.warningText)
                .accessibilityHidden(true)
        case .nothing, .failed:
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: CastleMetrics.iconXl + 6))
                .foregroundStyle(theme.warningText)
                .accessibilityHidden(true)
        }
    }

    private var headline: String {
        switch state.phase {
        case .working: String(localized: "Getting your items ready…")
        case let .saved(count, _): String(AttributedString(localized: "^[\(count) item](inflect: true) saved for Castle").characters)
        case let .protectedSite(name): String(localized: "\(name) plays only in its own app")
        case .copyProtected: String(localized: "This video is copy-protected")
        case .nothing: String(localized: "Nothing to cast here")
        case .failed: String(localized: "Castle couldn't save these items")
        }
    }

    private var detail: String? {
        switch state.phase {
        case .working: nil
        case let .saved(_, note):
            note == .findVideo
                ? String(localized: "This page has no video file Castle can read. Open Castle: the page opens in Find video. Press play there.")
                : String(localized: "Open Castle and choose a TV. Your items wait at the top of the list.")
        case .protectedSite: String(localized: "Open it there and use its AirPlay or Chromecast button.")
        case .copyProtected: String(localized: "Castle doesn't cast protected media.")
        case .nothing: String(localized: "Castle can cast videos, photos, music and web links. There's nothing like that here.")
        case .failed: String(localized: "Check that there's free space on this device.")
        }
    }
}
