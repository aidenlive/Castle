import SwiftUI
import CastleKit

// Home (choose a screen) is a signature screen: one implementation per look (ADR 0013). The looks are
// presentational: they take `HomeContent` and `HomeActions`, so Settings › Appearance can show them live
// with sample data. `HomeView` wires them to the app model.

/// Everything a look's Home shows.
struct HomeContent {
    enum Notice: Identifiable, Equatable {
        case foundVideo(Int)
        case shared(Int)
        case noWifi
        case localNetworkOff

        var id: String {
            switch self {
            case .foundVideo: "found"
            case .shared: "shared"
            case .noWifi: "wifi"
            case .localNetworkOff: "lan"
            }
        }
    }

    /// Ready first, then the ones that need pairing or the channel.
    var receivers: [Receiver]
    /// The TV with the session.
    var activeID: String?
    /// What's on the active TV.
    var nowShowing: MediaItem?
    var isPlaying = false
    /// The active TV, else the last one used, else the first ready one (Cinema's hero card).
    var heroID: String?
    var searching: Bool
    var localNetworkDenied = false
    var notices: [Notice] = []
    var airPlayActive = false
    var airPlayName: String?
    var airPlayAvailable = false
    /// Seconds from the start of a search to the first TV (Gallery: "found in 1.2 s").
    var foundIn: Double?
    /// Sample content in Settings › Appearance: no system pickers, no hit testing.
    var isPreview = false

    var hero: Receiver? { heroID.flatMap { id in receivers.first { $0.id == id } } }
    var others: [Receiver] { receivers.filter { $0.id != heroID } }
    var isEmpty: Bool { receivers.isEmpty }
    var showsEmptyState: Bool { receivers.isEmpty && !searching }

    @MainActor
    static func live(model: AppModel, lastReceiverID: String, foundIn: Double?) -> HomeContent {
        let receivers = model.ready + model.nearby
        let activeID = model.session?.receiver.id
        let heroID = activeID.flatMap { id in receivers.contains { $0.id == id } ? id : nil }
            ?? (receivers.contains { $0.id == lastReceiverID } ? lastReceiverID : nil)
            ?? model.ready.first?.id
        var notices: [Notice] = []
        if !model.pendingFound.isEmpty { notices.append(.foundVideo(model.pendingFound.count)) }
        if !model.pendingShare.isEmpty { notices.append(.shared(model.pendingShare.count)) }
        if model.network == .noWifi { notices.append(.noWifi) }
        if model.localNetworkDenied { notices.append(.localNetworkOff) }
        return HomeContent(
            receivers: receivers, activeID: activeID, nowShowing: model.session?.currentItem,
            isPlaying: model.session?.isPlaying ?? false, heroID: heroID,
            searching: model.phase == .searching, localNetworkDenied: model.localNetworkDenied,
            notices: notices, airPlayActive: model.airPlay.isAirPlayActive, airPlayName: model.airPlay.routeName,
            airPlayAvailable: model.airPlay.routesAvailable, foundIn: foundIn)
    }

    /// Settings › Appearance previews: four TVs, the first showing a photo.
    static var sample: HomeContent {
        let living = Receiver(id: "sample.living", name: String(localized: "Living Room"), model: "Roku Ultra", kind: .roku,
                              endpoints: [Endpoint(.crp, host: "", pairing: .paired)])
        let bedroom = Receiver(id: "sample.bedroom", name: String(localized: "Bedroom"), model: "Chromecast", kind: .chromecast,
                               endpoints: [Endpoint(.cast, host: "")])
        let studio = Receiver(id: "sample.studio", name: String(localized: "Studio"), model: "Apple TV", kind: .appletv,
                              endpoints: [Endpoint(.airplay, host: "")])
        let sony = Receiver(id: "sample.sony", name: "Sony Bravia 85″", kind: .tv,
                            endpoints: [Endpoint(.ecp, host: "")])
        let item = MediaItem(id: "sample.beach", url: "", kind: .image, format: .progressive,
                             title: String(localized: "Beach, July"), origin: .local)
        return HomeContent(receivers: [living, bedroom, studio, sony], activeID: living.id, nowShowing: item,
                           isPlaying: true, heroID: living.id, searching: false, foundIn: 1.2, isPreview: true)
    }
}

/// What a look's Home can do.
struct HomeActions {
    var select: @MainActor (Receiver) -> Void
    var openNowPlaying: @MainActor () -> Void
    var addByAddress: @MainActor () -> Void
    var openSettings: @MainActor () -> Void
    var findVideo: @MainActor () -> Void
    var retry: @MainActor () -> Void
    var refresh: @MainActor @Sendable () async -> Void
    var chooseAirPlay: @MainActor () -> Void
    var discardFound: @MainActor () -> Void
    var discardShared: @MainActor () -> Void
    var openSystemSettings: @MainActor () -> Void

    static var preview: HomeActions {
        HomeActions(select: { _ in }, openNowPlaying: {}, addByAddress: {}, openSettings: {}, findVideo: {}, retry: {},
                    refresh: {}, chooseAirPlay: {}, discardFound: {}, discardShared: {}, openSystemSettings: {})
    }
}

/// The look's Home for the given content.
struct LookHome: View {
    let look: Look
    let content: HomeContent
    let actions: HomeActions

    var body: some View {
        ZStack {
            switch look {
            case .cinema: CinemaHome(content: content, actions: actions)
            case .signal: SignalHome(content: content, actions: actions)
            case .gallery: GalleryHome(content: content, actions: actions)
            }
        }
        .id(look)
        .transition(.opacity)
    }
}

/// Home wired to the app.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(NowPlayingTransition.self) private var transition
    @Environment(\.castleTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openURL) private var openURL
    @AppStorage("home.lastReceiverID") private var lastReceiverID = ""
    @State private var showSettings = false
    @State private var searchStarted = Date()
    @State private var foundIn: Double?

    var body: some View {
        LookHome(look: theme.look,
                 content: HomeContent.live(model: model, lastReceiverID: lastReceiverID, foundIn: foundIn),
                 actions: actions)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showSettings) { SettingsView() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if sizeClass != .regular, let session = model.session {
                    MiniPlayer(session: session) {
                        transition.sourceID = NowPlayingTransition.miniPlayerID
                        model.showNowPlaying = true
                    }
                    .padding(.horizontal, CastleMetrics.space4)
                    .padding(.bottom, CastleMetrics.space2)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.castle(false), value: model.session?.id)
            .onChange(of: model.session?.receiver.id) { _, id in
                if let id { lastReceiverID = id }
            }
            .onChange(of: model.phase) { _, phase in
                if phase == .searching {
                    searchStarted = Date()
                    if model.receivers.isEmpty { foundIn = nil }
                }
            }
            .onChange(of: model.receivers.isEmpty) { _, empty in
                if !empty, foundIn == nil { foundIn = Date().timeIntervalSince(searchStarted) }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: model.session?.id)
    }

    private var actions: HomeActions {
        let model = self.model
        let transition = self.transition
        let openURL = self.openURL
        return HomeActions(
            select: { receiver in
                transition.sourceID = NowPlayingTransition.receiverID(receiver.id)
                if model.session?.receiver.id == receiver.id, model.session?.phase == .active {
                    model.showNowPlaying = true
                } else {
                    model.select(receiver)
                }
            },
            openNowPlaying: {
                if let id = model.session?.receiver.id { transition.sourceID = NowPlayingTransition.receiverID(id) }
                model.showNowPlaying = true
            },
            addByAddress: { model.showAddByAddress = true },
            openSettings: { showSettings = true },
            findVideo: { model.openFindVideo(nil) },
            retry: { model.refresh() },
            refresh: { await model.refreshAndWait() },
            chooseAirPlay: { model.selectAirPlay() },
            discardFound: { model.discardPendingFound() },
            discardShared: { model.discardPendingShare() },
            openSystemSettings: {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            })
    }
}

// MARK: - Shared pieces

/// Mark and word on the left, the look's icon buttons on the right.
struct HomeHeader: View {
    enum Item { case add, refresh, settings }
    let items: [Item]
    let actions: HomeActions
    var searching = false

    var body: some View {
        HStack(spacing: CastleMetrics.space1) {
            CastleWordmark()
            Spacer(minLength: CastleMetrics.space2)
            ForEach(items, id: \.self) { item in
                switch item {
                case .add:
                    IconButton(systemName: "plus", label: String(localized: "Add a TV by address")) { actions.addByAddress() }
                case .refresh:
                    IconButton(systemName: "arrow.clockwise", label: String(localized: "Look again")) { actions.retry() }
                        .disabled(searching)
                case .settings:
                    IconButton(systemName: "gearshape", label: String(localized: "Settings")) { actions.openSettings() }
                }
            }
        }
    }
}

/// The notices above the screens, in the look's callout style.
struct HomeNotices: View {
    let notices: [HomeContent.Notice]
    let actions: HomeActions

    var body: some View {
        if !notices.isEmpty {
            VStack(spacing: CastleMetrics.space3) {
                ForEach(notices) { notice in
                    callout(notice).staggeredReveal(0)
                }
            }
        }
    }

    @ViewBuilder
    private func callout(_ notice: HomeContent.Notice) -> some View {
        switch notice {
        case .foundVideo:
            Callout(tone: .info, symbol: "play.rectangle",
                    title: String(localized: "Video ready to cast"),
                    message: String(localized: "Choose a TV to play it on."),
                    actionTitle: String(localized: "Discard"), action: { actions.discardFound() })
        case let .shared(count):
            Callout(tone: .info, symbol: "square.and.arrow.down",
                    title: String(localized: "Shared items ready: \(count)"),
                    message: String(localized: "Choose a TV to cast them to."),
                    actionTitle: String(localized: "Discard"), action: { actions.discardShared() })
        case .noWifi:
            Callout(tone: .warning, symbol: "wifi.slash",
                    title: String(localized: "Connect to Wi-Fi"),
                    message: String(localized: "Castle finds TVs on your Wi-Fi network. Join the same network as your TV."))
        case .localNetworkOff:
            Callout(tone: .error, symbol: "lock.shield",
                    title: String(localized: "Local Network is off for Castle"),
                    message: String(localized: "Castle needs it to find and control TVs. Turn on Local Network for Castle in Settings."),
                    actionTitle: String(localized: "Open Settings"), action: { actions.openSystemSettings() })
        }
    }
}

/// The likely reasons nothing was found, in order (spec F1).
enum HomeCopy {
    static func causes(localNetworkDenied: Bool) -> [String] {
        [
            String(localized: "Your phone and TV are on different Wi-Fi networks."),
            localNetworkDenied
                ? String(localized: "Local Network access is off for Castle. Turn it on in Settings.")
                : String(localized: "Local Network access may be off for Castle (Settings › Privacy & Security › Local Network)."),
            String(localized: "The Wi-Fi is a guest network that keeps devices apart."),
            String(localized: "The TV is off or asleep."),
        ]
    }

    static func screensLine(_ content: HomeContent) -> String {
        if content.isEmpty {
            return content.searching ? String(localized: "Looking on your Wi-Fi…") : String(localized: "Nothing answered on this Wi-Fi yet.")
        }
        let count = content.receivers.count
        return String(AttributedString(localized: "^[\(count) screen](inflect: true) on your Wi-Fi").characters)
    }

    /// "Now showing · Beach, July", "Ready", "Last used".
    static func heroChip(_ content: HomeContent, _ receiver: Receiver) -> String {
        if receiver.id == content.activeID {
            if let title = content.nowShowing?.title { return String(localized: "Now showing · \(title)") }
            return String(localized: "Connected")
        }
        return receiver.isReady ? String(localized: "Ready") : (receiver.shortState ?? String(localized: "Nearby"))
    }

    static func accessibilityLabel(_ receiver: Receiver, content: HomeContent) -> String {
        if receiver.id == content.activeID, let title = content.nowShowing?.title {
            return String(localized: "\(receiver.accessibilitySummary), now showing \(title)")
        }
        return receiver.accessibilitySummary
    }

    static func accessibilityHint(_ receiver: Receiver, content: HomeContent) -> String {
        if receiver.id == content.activeID { return String(localized: "Opens Now Playing") }
        return receiver.isReady ? String(localized: "Choose what to play") : String(localized: "Connect to this TV")
    }
}

/// The system AirPlay picker, or a stand-in glyph in previews.
struct AirPlayButton: View {
    let isPreview: Bool
    @Environment(\.castleTheme) private var theme

    var body: some View {
        Group {
            if isPreview {
                Image(systemName: "airplayvideo").font(.system(size: CastleMetrics.iconMd)).foregroundStyle(theme.textSecondary)
            } else {
                AirPlayRoutePicker()
            }
        }
        .frame(width: CastleMetrics.target, height: CastleMetrics.target)
    }
}

/// One numbered cause.
struct CauseRow: View {
    let number: Int
    let text: String
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CastleMetrics.space3) {
            Text(String(format: "%02d", number))
                .castleMono(12)
                .foregroundStyle(theme.quiet)
                .accessibilityHidden(true)
            Text(text).castleText(.bodySm).foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A breathing placeholder while looking for TVs.
struct Breathing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.45 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}
