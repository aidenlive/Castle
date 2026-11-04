import SwiftUI
import CastleKit

@main
struct CastleApp: App {
    @State private var model = AppModel()
    @State private var appearance = Appearance()
    @State private var transition = NowPlayingTransition()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(appearance)
                .environment(transition)
                .castleTheme(look: appearance.look, family: appearance.primaryFamily)
                .onAppear { model.start() }
                .onOpenURL { model.handle(url: $0) }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        appearance.reload()
                        model.sceneDidBecomeActive()
                    case .background:
                        model.sceneDidEnterBackground()
                    default:
                        break
                    }
                }
        }
    }
}

/// iPhone: one stack, Now Playing full screen over it (zooming out of the chosen TV on iOS 18).
/// iPad (regular width): Home beside Now Playing.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(NowPlayingTransition.self) private var transition
    @Environment(\.castleTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var zoom
    @State private var nowPlayingPresented = false
    @State private var lastDismissal = Date.distantPast

    var body: some View {
        @Bindable var model = model
        let namespace: Namespace.ID? = reduceMotion ? nil : zoom
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    NavigationStack { HomeView() }
                        .navigationSplitViewColumnWidth(min: 340, ideal: 400, max: 480)
                } detail: {
                    if let session = model.session {
                        NowPlayingView(session: session, embedded: true)
                    } else {
                        NothingPlayingView()
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack { HomeView() }
            }
        }
        .castleScreenBackground()
        .environment(\.zoomNamespace, namespace)
        .fullScreenCover(isPresented: $nowPlayingPresented) {
            if let session = model.session {
                NowPlayingView(session: session)
                    .zoomDestination(transition.sourceID, in: namespace)
            }
        }
        .sheet(item: $model.pairing) { flow in
            PairingSheet(flow: flow)
                .presentationDetents([.medium, .large])
                .castleSheetChrome()
        }
        .sheet(item: $model.sourcesRequest) { request in
            MediaSourcesSheet(receiver: request.receiver)
                .castleSheetChrome()
        }
        .sheet(isPresented: $model.showAddByAddress) {
            AddByAddressSheet()
                .presentationDetents([.medium, .large])
                .castleSheetChrome()
        }
        .fullScreenCover(item: $model.findVideo) { findVideo in
            FindVideoView(model: findVideo)
        }
        .overlay { NoticeOverlay() }
        .onChange(of: otherPresentation) { was, now in
            if was && !now { lastDismissal = Date() }
        }
        .onChange(of: readyForNowPlaying) { _, ready in
            if ready { presentNowPlaying() } else if !wantsNowPlaying { nowPlayingPresented = false }
        }
        .onChange(of: nowPlayingPresented) { _, presented in
            if !presented { model.showNowPlaying = false }
        }
    }

    private var wantsNowPlaying: Bool {
        sizeClass != .regular && model.showNowPlaying && model.session != nil
    }

    /// Pairing, sources, add-by-address and Find video come first; Now Playing waits for them to close.
    private var otherPresentation: Bool {
        model.pairing != nil || model.sourcesRequest != nil || model.showAddByAddress || model.findVideo != nil
    }

    private var readyForNowPlaying: Bool { wantsNowPlaying && !otherPresentation }

    private func presentNowPlaying() {
        let wait = max(0, 0.5 - Date().timeIntervalSince(lastDismissal))
        Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if readyForNowPlaying { nowPlayingPresented = true }
        }
    }
}

/// iPad's detail column with nothing playing, in the look.
struct NothingPlayingView: View {
    @Environment(\.castleTheme) private var theme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                theme.background.ignoresSafeArea()
                switch theme.look {
                case .cinema:
                    AmbientGlow(anchor: UnitPoint(x: 0.5, y: 0.35), intensity: 1.2)
                case .signal:
                    SignalRings(center: CGPoint(x: geo.size.width / 2, y: geo.size.height / 2),
                                scale: min(geo.size.width, geo.size.height) / LookMetrics.referenceWidth * 0.9, searching: false)
                case .gallery:
                    EmptyView()
                }
                VStack(alignment: theme.look == .gallery ? .leading : .center, spacing: CastleMetrics.space4) {
                    if theme.look != .gallery { CastleMark(size: CastleMetrics.space10) }
                    Text(theme.look == .gallery ? String(localized: "Nothing playing.") : String(localized: "Choose a TV"))
                        .castleDisplay(theme.look == .gallery ? LookMetrics.galleryTitle * 0.75 : LookMetrics.signalTitle)
                        .foregroundStyle(theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Pick a TV or speaker from the list, then choose what to play.")
                        .castleText(.bodyMd)
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(theme.look == .gallery ? .leading : .center)
                }
                .padding(CastleMetrics.space8)
                .frame(maxWidth: 520, alignment: theme.look == .gallery ? .leading : .center)
            }
        }
    }
}

/// App notices as a card over a dimmed page, in the look (replaces the stock alert).
struct NoticeOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.castleTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        ZStack {
            if let notice = model.notice {
                theme.overlay
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .accessibilityHidden(true)
                card(notice)
                    .padding(LookMetrics.screenPadding)
                    .frame(maxWidth: 480)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
                    .onAppear { titleFocused = true }
            }
        }
        .animation(.castle(reduceMotion), value: model.notice?.id)
        .sensoryFeedback(.warning, trigger: model.notice?.id) { _, new in new != nil }
    }

    private func card(_ notice: AppModel.Notice) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            if theme.look != .gallery { CastleMark(size: LookMetrics.markHeader) }
            Text(notice.title)
                .castleText(.headlineSm)
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Text(notice.message)
                .castleText(.bodyMd)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: CastleMetrics.space2) {
                if let title = notice.actionTitle, let url = notice.actionURL {
                    Button(title) {
                        openURL(url)
                        model.notice = nil
                    }
                    .buttonStyle(.castlePrimary)
                    Button("OK") { model.notice = nil }
                        .buttonStyle(.castleSecondary)
                } else {
                    Button("OK") { model.notice = nil }
                        .buttonStyle(.castlePrimary)
                }
            }
            .padding(.top, CastleMetrics.space2)
        }
        .padding(CastleMetrics.space6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .castleCard(radius: theme.look == .gallery ? CastleMetrics.radiusMd : LookMetrics.cinemaHeroRadius)
        .shadow(color: theme.look == .cinema ? theme.glow.opacity(0.35) : .clear, radius: 40, x: 0, y: 20)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
