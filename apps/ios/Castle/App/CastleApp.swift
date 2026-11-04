import SwiftUI
import CastleKit

@main
struct CastleApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(CastleColor.primary)
                .onAppear { model.start() }
                .onOpenURL { model.handle(url: $0) }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active: model.sceneDidBecomeActive()
                    case .background: model.sceneDidEnterBackground()
                    default: break
                    }
                }
        }
    }
}

/// iPhone: one stack. iPad (regular width): the device list beside Now Playing.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        @Bindable var model = model
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    HomeView()
                } detail: {
                    NavigationStack {
                        if let session = model.session {
                            NowPlayingView(session: session)
                        } else {
                            ContentUnavailableView(
                                "Choose a TV",
                                systemImage: "tv",
                                description: Text("Pick a TV or speaker from the list, then choose what to play."))
                        }
                    }
                }
            } else {
                NavigationStack { HomeView() }
                    .sheet(isPresented: $model.showNowPlaying) {
                        if let session = model.session {
                            NavigationStack { NowPlayingView(session: session) }
                                .presentationDragIndicator(.visible)
                        }
                    }
            }
        }
        .sheet(item: $model.pairing) { flow in
            PairingSheet(flow: flow)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $model.sourcesRequest) { request in
            MediaSourcesSheet(receiver: request.receiver)
        }
        .sheet(isPresented: $model.showAddByAddress) {
            AddByAddressSheet()
        }
        .fullScreenCover(item: $model.findVideo) { findVideo in
            FindVideoView(model: findVideo)
        }
        .alert(
            model.notice?.title ?? "",
            isPresented: $model.isShowingNotice,
            presenting: model.notice
        ) { notice in
            if let title = notice.actionTitle, let url = notice.actionURL {
                Button(title) { openURL(url) }
            }
            Button("OK", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
    }
}
