import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import CastleKit

/// Photos, Files, Link (spec F3). Multi-select builds a queue in selection order; each item is checked
/// against the receiver, and refused items are listed with their reason before anything is sent.
/// Under the link field: Favourites and Recent (ADR 0014). A plain list underneath keeps swipe actions and
/// drag-to-reorder; every row is drawn by Castle.
struct MediaSourcesSheet: View {
    let receiver: Receiver
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sources = SourcesModel()
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var link = ""
    @FocusState private var linkFocused: Bool
    @State private var editMode: EditMode = .inactive
    /// The favourite being renamed, and the text in the rename alert.
    @State private var renaming: FavoriteLink?
    @State private var renameText = ""
    @State private var showRename = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(eyebrow: String(localized: "Cast to"), title: receiver.name, closeLabel: String(localized: "Cancel")) { dismiss() }
            List {
                if let error = sources.error {
                    errorCallout(error)
                        .transition(.opacity)
                        .sourcesRow(bottom: CastleMetrics.space6)
                }
                switch sources.phase {
                case .choosing:
                    choose
                        .sourcesRow()
                    linkRows
                case let .preparing(done, total):
                    preparing(done: done, total: total)
                        .sourcesRow()
                case .review:
                    review
                        .sourcesRow()
                case let .versions(found):
                    versions(found)
                        .sourcesRow()
                }
                Color.clear.frame(height: CastleMetrics.space8)
                    .sourcesRow()
                    .accessibilityHidden(true)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .castleScreenBackground()
        .animation(.castle(reduceMotion), value: sources.phase)
        .onChange(of: sources.phase) { _, phase in
            if phase != .choosing { editMode = .inactive }
        }
        .alert(String(localized: "Rename"), isPresented: $showRename, presenting: renaming) { favorite in
            TextField(String(localized: "Name"), text: $renameText)
            Button(String(localized: "Save")) { model.links.rename(favorite.url, to: renameText) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { favorite in
            Text("Leave it empty to use the page's title, \(favorite.pageTitle).")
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

    // MARK: Choose

    private var choose: some View {
        // PhotosPicker builds its label in a nonisolated closure: everything it needs is captured as
        // Sendable values here, and SourceTile has a nonisolated init.
        let theme = self.theme
        let photosTitle = String(localized: "Photos")
        let photosDetail = String(localized: "Photos and videos from your library")
        return VStack(alignment: .leading, spacing: CastleMetrics.space6) {
            HStack(alignment: .top, spacing: CastleMetrics.space3) {
                PhotosPicker(selection: $photoSelection, maxSelectionCount: 200, selectionBehavior: .ordered,
                             matching: sources.photoFilter, preferredItemEncoding: .compatible) {
                    SourceTile(title: photosTitle, subtitle: photosDetail, symbol: "photo.on.rectangle", theme: theme)
                }
                .buttonStyle(.castleCard)
                Button { showFiles = true } label: {
                    SourceTile(title: String(localized: "Files"), subtitle: String(localized: "Videos, music and pictures in Files"),
                               symbol: "folder", theme: theme)
                }
                .buttonStyle(.castleCard)
            }

            if let caps = sources.capabilities, !caps.kinds.contains(.image) {
                Callout(tone: .info, symbol: "photo",
                        title: receiver.endpoint(.airplay) != nil
                            ? String(localized: "AirPlay from Castle plays videos and music. To show photos, use Screen Mirroring.")
                            : String(localized: "This TV plays videos and music from Castle, not photos."),
                        message: nil)
            }

            VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                SectionTitle(String(localized: "Link"))
                TextField("https://", text: $link)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($linkFocused)
                    .onSubmit { castLink() }
                    .castleField(focused: linkFocused)
                    .accessibilityLabel("Video link")
                HStack(spacing: CastleMetrics.space3) {
                    Button("Cast link") { castLink() }
                        .buttonStyle(.castlePrimary)
                        .disabled(URL(string: link.trimmingCharacters(in: .whitespaces))?.scheme == nil)
                    Button("Find video") {
                        linkFocused = false
                        sources.openFindVideo(FindVideoModel.url(fromAddress: link), model: model, receiver: receiver)
                    }
                    .buttonStyle(.castleSecondary)
                }
                Text("A video page, file or stream. If Castle can't find the video, use Find video: open the page, press play, and Castle lists what it plays.")
                    .castleText(.bodyXs)
                    .foregroundStyle(theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Favourites and Recent (ADR 0014)

    /// Separate list rows, so they get swipe actions and (favourites) drag-to-reorder in Edit.
    @ViewBuilder
    private var linkRows: some View {
        let links = model.links
        LinkListHeader(title: String(localized: "Favourites"),
                       editTitle: links.favorites.count > 1 ? (editMode.isEditing ? String(localized: "Done") : String(localized: "Edit")) : nil) {
            withAnimation(.castle(reduceMotion)) { editMode = editMode.isEditing ? .inactive : .active }
        }
        .sourcesRow(top: CastleMetrics.space6, bottom: CastleMetrics.space3)
        if links.favorites.isEmpty {
            LinkEmptyRow(text: String(localized: "Save a link with its star in Find video, or from the menu on a recent link."))
                .sourcesRow(bottom: CastleMetrics.space2)
        } else {
            ForEach(links.favorites) { favorite in
                linkButton(url: favorite.url) {
                    LinkRowLabel(title: favorite.title, detail: favorite.site, symbol: "star.fill", highlighted: true)
                }
                .contextMenu { favoriteMenu(favorite) }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(String(localized: "Unfavourite"), systemImage: "star.slash") { links.unfavorite(favorite.url) }
                        .tint(theme.warning)
                    Button(String(localized: "Rename"), systemImage: "pencil") { startRename(favorite) }
                        .tint(theme.primary)
                }
                .swipeActions(edge: .leading) {
                    Button(String(localized: "Copy link"), systemImage: "doc.on.doc") { copy(favorite.url) }
                        .tint(theme.info)
                }
                .sourcesRow(top: CastleMetrics.space1, bottom: CastleMetrics.space1)
            }
            .onMove { source, destination in links.moveFavorites(fromOffsets: source, toOffset: destination) }
            .onDelete { offsets in
                let urls = offsets.compactMap { links.favorites.indices.contains($0) ? links.favorites[$0].url : nil }
                for url in urls { links.unfavorite(url) }
            }
        }

        LinkListHeader(title: String(localized: "Recent"), editTitle: nil) {}
            .sourcesRow(top: CastleMetrics.space6, bottom: CastleMetrics.space3)
        if links.recents.isEmpty {
            LinkEmptyRow(text: links.remember
                         ? String(localized: "Links you open appear here.")
                         : String(localized: "Remembering recent links is off. Turn it on in Settings › Links."))
                .sourcesRow()
        } else {
            ForEach(links.recents) { recent in
                let saved = links.isFavorite(recent.url)
                linkButton(url: recent.url) {
                    LinkRowLabel(title: recent.title, detail: Self.recentDetail(recent), symbol: saved ? "star.fill" : "clock",
                                 highlighted: saved)
                }
                .contextMenu { recentMenu(recent, saved: saved) }
                .swipeActions(edge: .trailing) {
                    Button(String(localized: "Remove"), systemImage: "trash", role: .destructive) { links.removeRecent(recent.url) }
                }
                .swipeActions(edge: .leading) {
                    Button(saved ? String(localized: "Unfavourite") : String(localized: "Favourite"),
                           systemImage: saved ? "star.slash" : "star") {
                        if saved { links.unfavorite(recent.url) } else { links.favorite(recent.url, title: recent.title) }
                    }
                    .tint(saved ? theme.warning : theme.primary)
                }
                .sourcesRow(top: CastleMetrics.space1, bottom: CastleMetrics.space1)
            }
        }
    }

    /// A row that runs the normal link flow (cast, chooser, Find video, or the protected-site message).
    private func linkButton<RowLabel: View>(url: String, @ViewBuilder label: () -> RowLabel) -> some View {
        Button {
            guard !editMode.isEditing, let target = URL(string: url) else { return }
            linkFocused = false
            Task { await sources.importLink(target, model: model, receiver: receiver) }
        } label: {
            label()
        }
        .buttonStyle(.castleCard)
        .accessibilityHint(String(localized: "Opens the link"))
    }

    @ViewBuilder
    private func favoriteMenu(_ favorite: FavoriteLink) -> some View {
        Button(String(localized: "Unfavourite"), systemImage: "star.slash") { model.links.unfavorite(favorite.url) }
        Button(String(localized: "Rename"), systemImage: "pencil") { startRename(favorite) }
        Button(String(localized: "Copy link"), systemImage: "doc.on.doc") { copy(favorite.url) }
        Divider()
        Button(String(localized: "Remove"), systemImage: "trash", role: .destructive) { model.links.unfavorite(favorite.url) }
    }

    @ViewBuilder
    private func recentMenu(_ recent: RecentLink, saved: Bool) -> some View {
        if saved {
            Button(String(localized: "Unfavourite"), systemImage: "star.slash") { model.links.unfavorite(recent.url) }
            if let favorite = model.links.favorites.first(where: { $0.url == recent.url }) {
                Button(String(localized: "Rename"), systemImage: "pencil") { startRename(favorite) }
            }
        } else {
            Button(String(localized: "Favourite"), systemImage: "star") { model.links.favorite(recent.url, title: recent.title) }
        }
        Button(String(localized: "Copy link"), systemImage: "doc.on.doc") { copy(recent.url) }
        Divider()
        Button(String(localized: "Remove"), systemImage: "trash", role: .destructive) { model.links.removeRecent(recent.url) }
    }

    private func startRename(_ favorite: FavoriteLink) {
        renaming = favorite
        renameText = favorite.title
        showRename = true
    }

    private func copy(_ url: String) {
        UIPasteboard.general.string = url
    }

    /// "news.example · 5 minutes ago · 3 visits".
    static func recentDetail(_ recent: RecentLink, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        var parts = [recent.site, formatter.localizedString(for: recent.lastVisited, relativeTo: now)]
        if recent.visits > 1 {
            parts.append(String(AttributedString(localized: "^[\(recent.visits) visit](inflect: true)").characters))
        }
        return parts.joined(separator: " · ")
    }

    /// The error, and Save under a protected-site message (the link stays one tap away).
    private func errorCallout(_ error: SourcesModel.Problem) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space2) {
            Callout(tone: .error, symbol: "exclamationmark.triangle", title: error.title, message: error.message,
                    actionTitle: error.action?.title,
                    action: calloutAction(error))
            if let url = error.saveURL {
                SaveLinkButton(url: url, title: sources.linkTitle, links: model.links)
            }
        }
    }

    /// Explicitly typed: a closure built inside `Optional.map` is hard on the type checker.
    private func calloutAction(_ error: SourcesModel.Problem) -> (@MainActor () -> Void)? {
        guard let action = error.action else { return nil }
        return { perform(action) }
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
        // The link's visit was recorded when it was entered.
        case let .findVideo(url): sources.openFindVideo(url, model: model, receiver: receiver, alreadyRecorded: true)
        }
    }

    // MARK: Preparing

    private func preparing(done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            HStack(spacing: CastleMetrics.space3) {
                ProgressView().tint(theme.primary)
                Text(total > 1 ? String(localized: "Preparing \(done) of \(total)…") : String(localized: "Getting it ready…"))
                    .castleText(.headlineXs)
                    .foregroundStyle(theme.text)
            }
            CastleProgressBar(fraction: Double(done) / Double(max(total, 1)))
            Text("Castle checks each item against \(receiver.name) before anything is sent.")
                .castleText(.bodyXs)
                .foregroundStyle(theme.quiet)
        }
        .padding(.top, CastleMetrics.space6)
        .accessibilityElement(children: .combine)
    }

    // MARK: Versions

    /// Several finds on one page (qualities, formats, languages): best first, the person picks.
    private func versions(_ found: [ResolvedMedia]) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            HStack(alignment: .top, spacing: CastleMetrics.space3) {
                VStack(alignment: .leading, spacing: CastleMetrics.space1) {
                    Text("Choose a version").castleEyebrow().foregroundStyle(theme.quiet)
                    Text(found.first?.title ?? String(localized: "This page has several"))
                        .castleText(.headlineSm).foregroundStyle(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let page = sources.linkURL {
                    SaveLinkButton(url: page, title: sources.linkTitle, links: model.links)
                }
            }
            CastleSection(footer: String(localized: "The first one is the best this TV can play.")) {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, media in
                    Button {
                        Task { await sources.castResolved(media, model: model, receiver: receiver) }
                    } label: {
                        CastleRow(title: media.displayName, detail: media.url.host ?? "") {
                            Text(String(format: "%02d", index + 1)).castleMono(12).foregroundStyle(theme.quiet)
                                .accessibilityHidden(true)
                        } trailing: {
                            if index == 0 {
                                Text("Best")
                                    .castleText(.labelSm)
                                    .foregroundStyle(theme.primaryText)
                                    .padding(.horizontal, CastleMetrics.space2)
                                    .frame(minHeight: LookMetrics.galleryBadge)
                                    .background(theme.primarySoft, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusXs, style: .continuous))
                            }
                            Image(systemName: "arrow.right").foregroundStyle(theme.quiet).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.castleCard)
                    .staggeredReveal(index)
                }
            }
            Button("Choose something else") { sources.reset() }
                .buttonStyle(.castleQuiet)
        }
    }

    // MARK: Review

    private var review: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            Text(sources.playable.isEmpty ? String(localized: "None of these can play on \(receiver.name)") : String(localized: "Some of these can't play here"))
                .castleText(.headlineSm)
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            CastleSection(title: String(localized: "Left out")) {
                ForEach(sources.refused) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.item.title).castleText(.labelLg).foregroundStyle(theme.text)
                        Text(entry.reason.localized).castleText(.bodySm).foregroundStyle(theme.errorText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .castleRowSurface()
                    .accessibilityElement(children: .combine)
                }
            }
            if !sources.playable.isEmpty {
                Button(String(localized: "Cast the rest (\(sources.playable.count))")) {
                    Task { await sources.castNow(model: model, receiver: receiver) }
                }
                .buttonStyle(.castlePrimary)
            }
            Button("Choose something else") { sources.reset() }
                .buttonStyle(.castleQuiet)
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
        /// Offer Save for this link under the message (protected sites, ADR 0014).
        var saveURL: URL? = nil
    }

    private(set) var phase: Phase = .choosing
    private(set) var capabilities: Capabilities?
    private(set) var playable: [PreparedMedia] = []
    private(set) var refused: [RefusedItem] = []
    private(set) var didCast = false
    var error: Problem?
    /// Find video for this TV, presented full screen.
    var findVideo: FindVideoModel?
    /// The link being opened, and its page title when the resolver read it: for Save (ADR 0014).
    private(set) var linkURL: URL?
    private(set) var linkTitle: String?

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
        linkURL = url
        linkTitle = nil
        phase = .preparing(done: 0, total: 1)
        do {
            let resolution = try await UrlResolver().resolveLink(url, capabilities: capabilities)
            // Recent links (ADR 0014): one visit per link entered, titled by the page when it was read.
            if case let .media(found) = resolution { linkTitle = found.first?.pageTitle }
            model.links.visit(url, title: linkTitle)
            switch resolution {
            case let .media(found) where found.count == 1:
                await castResolved(found[0], model: model, receiver: receiver)
            case let .media(found):
                phase = .versions(found)
            case let .needsBrowser(page):
                phase = .choosing
                openFindVideo(page, model: model, receiver: receiver, alreadyRecorded: true)
            case let .protectedSite(site):
                phase = .choosing
                error = Problem(title: String(localized: "\(site.name) plays only in its own app"),
                                message: String(localized: "Open it there and use its AirPlay or Chromecast button."),
                                action: .open(title: String(localized: "Open \(site.name)"), site.openURL),
                                saveURL: LinksStore.canSave(url) ? url : nil)
            case .drmProtected:
                phase = .choosing
                error = Problem(title: String(localized: "This video is copy-protected"),
                                message: String(localized: "Castle doesn't cast protected media. Use the site's own app and its AirPlay or Chromecast button."))
            }
        } catch let e as UrlResolutionError {
            phase = .choosing
            model.links.visit(url)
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
                                action: .open(title: String(localized: "Open \(site.name)"), site.openURL),
                                saveURL: LinksStore.canSave(url) ? url : nil)
            case .drmProtected:
                error = Problem(title: String(localized: "This video is copy-protected"), message: nil)
            }
        } catch {
            phase = .choosing
            model.links.visit(url)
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

    /// `alreadyRecorded`: the link's visit is in Recent already, so Find video's first load only adds the title.
    func openFindVideo(_ url: URL?, model: AppModel, receiver: Receiver, alreadyRecorded: Bool = false) {
        error = nil
        findVideo = FindVideoModel(initialURL: url, receiverName: receiver.name, links: model.links,
                                   initialAlreadyRecorded: alreadyRecorded) { [weak self] item in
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

/// A source tile. A struct with a nonisolated init, because PhotosPicker builds its label in a
/// nonisolated closure, where a main-actor method returning `some View` is not allowed. It takes the theme
/// as a value for the same reason (no main-actor state is read while it is built).
private struct SourceTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let theme: CastleTheme

    nonisolated init(title: String, subtitle: String, symbol: String, theme: CastleTheme) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.theme = theme
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space6) {
            Image(systemName: symbol)
                .font(.system(size: CastleMetrics.iconXl))
                .foregroundStyle(theme.primary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).castleText(.labelLg).foregroundStyle(theme.text)
                Text(subtitle).castleText(.bodyXs).foregroundStyle(theme.quiet)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(CastleMetrics.space4 + 2)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .castleCard(radius: theme.look == .gallery ? 0 : CastleMetrics.radiusLg)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Link rows (ADR 0014)

private extension View {
    /// One row of the sources list: Castle draws it, the list only lays it out (no background, no separator).
    func sourcesRow(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: top, leading: LookMetrics.screenPadding, bottom: bottom, trailing: LookMetrics.screenPadding))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// "Favourites" / "Recent", with Edit for reordering favourites.
private struct LinkListHeader: View {
    let title: String
    let editTitle: String?
    let edit: @MainActor () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionTitle(title)
            Spacer(minLength: CastleMetrics.space2)
            if let editTitle {
                Button(editTitle) { edit() }
                    .buttonStyle(.castleQuiet)
            }
        }
        .frame(minHeight: CastleMetrics.target, alignment: .bottom)
    }
}

/// What an empty list will hold.
private struct LinkEmptyRow: View {
    let text: String
    @Environment(\.castleTheme) private var theme

    var body: some View {
        Text(text)
            .castleText(.bodySm)
            .foregroundStyle(theme.quiet)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, theme.look == .gallery ? 0 : CastleMetrics.space2)
    }
}

/// One favourite or recent link on the look's row surface.
private struct LinkRowLabel: View {
    let title: String
    let detail: String
    let symbol: String
    let highlighted: Bool
    @Environment(\.castleTheme) private var theme

    var body: some View {
        CastleRow(title: title, detail: detail) {
            Image(systemName: symbol)
                .font(.system(size: CastleMetrics.iconMd))
                .foregroundStyle(highlighted ? theme.primary : theme.quiet)
                .frame(width: CastleMetrics.iconMd + CastleMetrics.space2)
                .accessibilityHidden(true)
        } trailing: {
            Image(systemName: "arrow.right").foregroundStyle(theme.quiet).accessibilityHidden(true)
        }
        .lineLimit(2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Save / Saved for a link the person is looking at (the version chooser, a protected site).
private struct SaveLinkButton: View {
    let url: URL
    let title: String?
    let links: LinksStore
    @State private var taps = 0

    var body: some View {
        let saved = links.isFavorite(url)
        Button {
            links.toggleFavorite(url, title: title)
            taps += 1
        } label: {
            Label(saved ? String(localized: "Saved") : String(localized: "Save"), systemImage: saved ? "star.fill" : "star")
        }
        .buttonStyle(.castle(.secondary, size: .small, fullWidth: false))
        .accessibilityLabel(saved ? String(localized: "Remove from favourites") : String(localized: "Add to favourites"))
        .sensoryFeedback(saved ? SensoryFeedback.success : SensoryFeedback.selection, trigger: taps)
    }
}
