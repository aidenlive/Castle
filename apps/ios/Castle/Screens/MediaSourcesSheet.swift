import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import CastleKit

/// Photos, Files, Link (spec F3). Multi-select builds a queue in selection order; each item is checked
/// against the receiver, and refused items are listed with their reason before anything is sent.
struct MediaSourcesSheet: View {
    let receiver: Receiver
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sources = SourcesModel()
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var link = ""
    @FocusState private var linkFocused: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                switch sources.phase {
                case .choosing:
                    choose
                case let .preparing(done, total):
                    Section {
                        VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                            ProgressView(value: Double(done), total: Double(max(total, 1)))
                            Text("Preparing \(done) of \(total)…").castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                        }
                        .padding(.vertical, CastleMetrics.space2)
                    }
                case .review:
                    review
                case let .versions(found):
                    versions(found)
                }
                if let error = sources.error {
                    Section {
                        Callout(tone: .error, symbol: "exclamationmark.triangle", title: error.title, message: error.message,
                                actionTitle: error.action?.title, action: error.action.map { a in { perform(a) } })
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(CastleColor.background)
            .navigationTitle(String(localized: "Cast to \(receiver.name)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.movie, .audio, .image], allowsMultipleSelection: true) { result in
                switch result {
                case let .success(urls): Task { await sources.importFiles(urls, model: model, receiver: receiver) }
                case .failure: sources.error = SourcesModel.Problem(title: String(localized: "Couldn't open those files"), message: nil)
                }
            }
            .onChange(of: photoSelection) { _, items in
                guard !items.isEmpty else { return }
                let picked = items
                photoSelection = []
                Task { await sources.importPhotos(picked, model: model, receiver: receiver) }
            }
            .task { await sources.loadCapabilities(model: model, receiver: receiver) }
            .fullScreenCover(item: $sources.findVideo) { findVideo in
                FindVideoView(model: findVideo)
            }
            .onChange(of: sources.didCast) { _, cast in if cast { dismiss() } }
        }
    }

    // MARK: Choose

    private var choose: some View {
        Group {
            Section {
                PhotosPicker(selection: $photoSelection, maxSelectionCount: 200, selectionBehavior: .ordered,
                             matching: sources.photoFilter, preferredItemEncoding: .compatible) {
                    SourceLabel(title: String(localized: "Photos"), subtitle: String(localized: "Photos and videos from your library"), symbol: "photo.on.rectangle")
                }
                Button { showFiles = true } label: {
                    SourceLabel(title: String(localized: "Files"), subtitle: String(localized: "Videos, music and pictures in Files"), symbol: "folder")
                }
            }
            Section {
                HStack {
                    TextField("https://", text: $link)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($linkFocused)
                        .onSubmit { castLink() }
                        .accessibilityLabel("Video link")
                }
                Button("Cast link") { castLink() }
                    .disabled(URL(string: link.trimmingCharacters(in: .whitespaces))?.scheme == nil)
                Button("Find video") {
                    linkFocused = false
                    sources.openFindVideo(FindVideoModel.url(fromAddress: link), model: model, receiver: receiver)
                }
            } header: {
                Text("Link")
            } footer: {
                Text("A video page, file or stream. If Castle can't find the video, use Find video: open the page, press play, and Castle lists what it plays.")
            }
            if let caps = sources.capabilities, !caps.kinds.contains(.image) {
                Section {
                    Text(receiver.endpoint(.airplay) != nil
                         ? String(localized: "AirPlay from Castle plays videos and music. To show photos, use Screen Mirroring.")
                         : String(localized: "This TV plays videos and music from Castle, not photos."))
                        .castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                }
            }
        }
    }

    private func castLink() {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.scheme != nil else { return }
        linkFocused = false
        Task { await sources.importLink(url, model: model, receiver: receiver) }
    }

    private func perform(_ action: SourcesModel.Problem.Action) {
        switch action {
        case let .open(_, url): openURL(url)
        case let .findVideo(url): sources.openFindVideo(url, model: model, receiver: receiver)
        }
    }

    // MARK: Versions

    /// Several finds on one page (qualities, formats, languages): best first, the person picks.
    private func versions(_ found: [ResolvedMedia]) -> some View {
        Group {
            Section {
                ForEach(found) { media in
                    Button {
                        Task { await sources.castResolved(media, model: model, receiver: receiver) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.displayName).castleText(.labelLg).foregroundStyle(CastleColor.onSurface)
                            Text(media.url.host ?? "").castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: CastleMetrics.target, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(found.first?.title ?? String(localized: "Choose a version"))
            } footer: {
                Text("The first one is the best this TV can play.")
            }
            Section {
                Button("Choose something else") { sources.reset() }
            }
        }
    }

    // MARK: Review

    @ViewBuilder
    private var review: some View {
        if !sources.playable.isEmpty {
            Section {
                Button(String(localized: "Cast the rest (\(sources.playable.count))")) {
                    Task { await sources.castNow(model: model, receiver: receiver) }
                }
                .buttonStyle(.castlePrimary)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        Section {
            ForEach(sources.refused) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.item.title).castleText(.labelLg)
                    Text(entry.reason.localized).castleText(.bodySm).foregroundStyle(CastleColor.error)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text(sources.playable.isEmpty ? String(localized: "None of these can play on \(receiver.name)") : String(localized: "Left out"))
        }
        Section {
            Button("Choose something else") { sources.reset() }
        }
    }
}

/// Picking and preparing for one receiver.
@MainActor @Observable
final class SourcesModel {
    enum Phase: Equatable {
        case choosing
        case preparing(done: Int, total: Int)
        case review
        /// A page with several finds (ADR 0011): the person picks one.
        case versions([ResolvedMedia])
    }

    struct RefusedItem: Identifiable {
        let item: MediaItem
        let reason: IncompatibilityReason
        var id: String { item.id }
    }

    struct Problem: Equatable {
        enum Action: Equatable {
            case open(title: String, URL)
            case findVideo(URL)

            var title: String {
                switch self {
                case let .open(title, _): title
                case .findVideo: String(localized: "Find video")
                }
            }
        }

        let title: String
        let message: String?
        var action: Action? = nil
    }

    private(set) var phase: Phase = .choosing
    private(set) var capabilities: Capabilities?
    private(set) var playable: [PreparedMedia] = []
    private(set) var refused: [RefusedItem] = []
    private(set) var didCast = false
    var error: Problem?
    /// Find video for this TV, presented full screen.
    var findVideo: FindVideoModel?

    /// Photo items only when the receiver shows images.
    var photoFilter: PHPickerFilter {
        guard let caps = capabilities else { return .any(of: [.images, .videos]) }
        var filters: [PHPickerFilter] = []
        if caps.kinds.contains(.image) { filters.append(.images) }
        if caps.kinds.contains(.video) { filters.append(.videos) }
        return filters.isEmpty ? .videos : .any(of: filters)
    }

    func loadCapabilities(model: AppModel, receiver: Receiver) async {
        capabilities = await model.capabilities(for: receiver)
    }

    func reset() {
        phase = .choosing
        playable = []
        refused = []
        error = nil
    }

    func importPhotos(_ items: [PhotosPickerItem], model: AppModel, receiver: Receiver) async {
        await prepareAll(count: items.count, model: model, receiver: receiver) { index in
            guard let picked = try await items[index].loadTransferable(type: PickedFile.self) else { return nil }
            return picked.url
        }
    }

    func importFiles(_ urls: [URL], model: AppModel, receiver: Receiver) async {
        await prepareAll(count: urls.count, model: model, receiver: receiver) { index in
            try LocalMediaStore.copyScoped(urls[index])
        }
    }

    /// ADR 0011: protected platform → named; one find → cast; several → choose; none → Find video.
    func importLink(_ url: URL, model: AppModel, receiver: Receiver) async {
        error = nil
        phase = .preparing(done: 0, total: 1)
        do {
            let resolution = try await UrlResolver().resolveLink(url, capabilities: capabilities)
            switch resolution {
            case let .media(found) where found.count == 1:
                await castResolved(found[0], model: model, receiver: receiver)
            case let .media(found):
                phase = .versions(found)
            case let .needsBrowser(page):
                phase = .choosing
                openFindVideo(page, model: model, receiver: receiver)
            case let .protectedSite(site):
                phase = .choosing
                error = Problem(title: String(localized: "\(site.name) plays only in its own app"),
                                message: String(localized: "Open it there and use its AirPlay or Chromecast button."),
                                action: .open(title: String(localized: "Open \(site.name)"), site.openURL))
            case .drmProtected:
                phase = .choosing
                error = Problem(title: String(localized: "This video is copy-protected"),
                                message: String(localized: "Castle doesn't cast protected media. Use the site's own app and its AirPlay or Chromecast button."))
            }
        } catch let e as UrlResolutionError {
            phase = .choosing
            switch e {
            case .noPlayableMedia:
                error = Problem(title: String(localized: "No video on this page"),
                                message: String(localized: "Open it in Find video and press play."), action: .findVideo(url))
            case .signInRequired:
                error = Problem(title: String(localized: "This page needs a sign-in"),
                                message: String(localized: "Open it in Find video, sign in there and press play. Castle never gets around a sign-in."),
                                action: .findVideo(url))
            case .notHTTP:
                error = Problem(title: String(localized: "That isn't a web link"), message: String(localized: "Links start with https://"))
            case .unreachable:
                error = Problem(title: String(localized: "Couldn't open that link"),
                                message: String(localized: "Check the address and this phone's internet connection. Castle reads https pages; plain http pages can't be read."))
            case let .protectedSite(site):
                error = Problem(title: String(localized: "\(site.name) plays only in its own app"), message: nil,
                                action: .open(title: String(localized: "Open \(site.name)"), site.openURL))
            case .drmProtected:
                error = Problem(title: String(localized: "This video is copy-protected"), message: nil)
            }
        } catch {
            phase = .choosing
            self.error = Problem(title: String(localized: "Couldn't open that link"), message: error.localizedDescription)
        }
    }

    /// One found item, headers fitted to this TV just before sending.
    func castResolved(_ media: ResolvedMedia, model: AppModel, receiver: Receiver) async {
        error = nil
        let previous = phase
        phase = .preparing(done: 0, total: 1)
        let outcome = await model.castFound(media.mediaItem(id: MediaPreparer.newItemId()), to: receiver)
        switch outcome {
        case .cast:
            didCast = true
        case .waitingForTV:
            phase = previous
        case let .refused(reason):
            phase = previous == .preparing(done: 0, total: 1) ? .choosing : previous
            error = Problem(title: String(localized: "Can't play this on \(receiver.name)"), message: reason)
        }
    }

    func openFindVideo(_ url: URL?, model: AppModel, receiver: Receiver) {
        error = nil
        findVideo = FindVideoModel(initialURL: url, receiverName: receiver.name) { [weak self] item in
            let outcome = await model.castFound(item, to: receiver)
            if outcome == .cast { self?.didCast = true }
            return outcome
        }
    }

    func castNow(model: AppModel, receiver: Receiver) async {
        await model.cast(playable, to: receiver)
        didCast = true
    }

    private func prepareAll(count: Int, model: AppModel, receiver: Receiver, file: (Int) async throws -> URL?) async {
        guard count > 0 else { return }
        error = nil
        phase = .preparing(done: 0, total: count)
        let host: String
        do {
            host = try await model.mediaHost()
        } catch {
            phase = .choosing
            self.error = Problem(title: String(localized: "Connect to Wi-Fi"),
                                 message: String(localized: "Castle sends files from this phone over Wi-Fi. Join the same network as the TV."))
            return
        }
        var prepared: [PreparedMedia] = []
        var failed: [String] = []
        for i in 0..<count {
            do {
                if let url = try await file(i) {
                    prepared.append(try await MediaPreparer.prepare(file: url, server: model.mediaServer, host: host))
                } else {
                    failed.append(String(localized: "Item \(i + 1)"))
                }
            } catch let MediaPrepareError.notMedia(name) {
                failed.append(name)
            } catch {
                failed.append(String(localized: "Item \(i + 1)"))
            }
            phase = .preparing(done: i + 1, total: count)
        }
        if !failed.isEmpty {
            error = Problem(title: String(localized: "Some items couldn't be prepared"), message: failed.joined(separator: ", "))
        }
        await finish(prepared, model: model, receiver: receiver)
    }

    private func finish(_ prepared: [PreparedMedia], model: AppModel, receiver: Receiver) async {
        guard !prepared.isEmpty else {
            phase = .choosing
            return
        }
        let caps = capabilities ?? Dlna.fallbackCapabilities
        let split = CompatibilityCheck.partition(prepared.map { ($0.item, $0.hints) }, against: caps)
        let keep = Set(split.playable.map(\.id))
        playable = prepared.filter { keep.contains($0.id) }
        refused = split.refused.map { RefusedItem(item: $0.0, reason: $0.1) }
        if refused.isEmpty {
            await castNow(model: model, receiver: receiver)
        } else {
            phase = .review
        }
    }
}

/// A row label for a media source. A struct with a nonisolated init, because PhotosPicker builds its
/// label in a nonisolated closure, where a main-actor method returning `some View` is not allowed.
private struct SourceLabel: View {
    let title: String
    let subtitle: String
    let symbol: String

    nonisolated init(title: String, subtitle: String, symbol: String) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(CastleColor.primary)
                .frame(width: CastleMetrics.target, height: CastleMetrics.target)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).castleText(.labelLg).foregroundStyle(CastleColor.onSurface)
                Text(subtitle).castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
