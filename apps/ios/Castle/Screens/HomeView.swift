import SwiftUI
import CastleKit

/// The device list is the home screen (spec principle 1, flow F1).
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        List {
            notices
            if !model.ready.isEmpty {
                Section("Ready") {
                    ForEach(model.ready) { ReceiverRow(receiver: $0) }
                }
            }
            if !model.nearby.isEmpty {
                Section {
                    ForEach(model.nearby) { ReceiverRow(receiver: $0) }
                } header: {
                    Text("Nearby")
                } footer: {
                    Text("These need pairing or the Castle app on the TV.")
                }
            }
            if model.receivers.isEmpty {
                Section { emptyOrSearching }
            }
            Section("AirPlay") { AirPlayRow() }
            Section {
                Button {
                    model.showAddByAddress = true
                } label: {
                    Label("Add by address", systemImage: "plus.circle")
                }
                Button {
                    model.openFindVideo(nil)
                } label: {
                    Label("Find video on a web page", systemImage: "safari")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(CastleColor.background)
        .navigationTitle("Castle")
        .refreshable { await model.refreshAndWait() }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(model.phase == .searching)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if sizeClass != .regular, let session = model.session {
                MiniPlayer(session: session)
                    .padding(.horizontal, CastleMetrics.space4)
                    .padding(.bottom, CastleMetrics.space2)
            }
        }
    }

    @ViewBuilder
    private var notices: some View {
        if !model.pendingFound.isEmpty {
            Section {
                Callout(
                    tone: .info, symbol: "play.rectangle",
                    title: String(localized: "Video ready to cast"),
                    message: String(localized: "Choose a TV to play it on."),
                    actionTitle: String(localized: "Discard"),
                    action: { model.discardPendingFound() })
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        if !model.pendingShare.isEmpty {
            Section {
                Callout(
                    tone: .info, symbol: "square.and.arrow.down",
                    title: String(localized: "Shared items ready: \(model.pendingShare.count)"),
                    message: String(localized: "Choose a TV to cast them to."),
                    actionTitle: String(localized: "Discard"),
                    action: { model.discardPendingShare() })
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        if model.network == .noWifi {
            Section {
                Callout(tone: .warning, symbol: "wifi.slash",
                        title: String(localized: "Connect to Wi-Fi"),
                        message: String(localized: "Castle finds TVs on your Wi-Fi network. Join the same network as your TV."))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        if model.localNetworkDenied {
            Section {
                Callout(tone: .error, symbol: "lock.shield",
                        title: String(localized: "Local Network is off for Castle"),
                        message: String(localized: "Castle needs it to find and control TVs. Turn on Local Network for Castle in Settings."),
                        actionTitle: String(localized: "Open Settings"),
                        action: { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } })
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private var emptyOrSearching: some View {
        if model.phase == .searching {
            HStack(spacing: CastleMetrics.space3) {
                ProgressView()
                Text("Looking for TVs and speakers…").castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
            }
            .padding(.vertical, CastleMetrics.space2)
            .accessibilityElement(children: .combine)
        } else {
            EmptyDevicesView()
        }
    }
}

/// After 8 s with nothing found: the likely causes, in order (spec F1).
struct EmptyDevicesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            Label {
                Text("No TVs found").castleText(.headlineXs)
            } icon: {
                Image(systemName: "tv.slash").foregroundStyle(CastleColor.onSurface3)
            }
            VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                cause(1, String(localized: "Your phone and TV are on different Wi-Fi networks."))
                cause(2, model.localNetworkDenied
                      ? String(localized: "Local Network access is off for Castle. Turn it on in Settings.")
                      : String(localized: "Local Network access may be off for Castle (Settings › Privacy & Security › Local Network)."))
                cause(3, String(localized: "The Wi-Fi is a guest network that keeps devices apart."))
                cause(4, String(localized: "The TV is off or asleep."))
            }
            HStack(spacing: CastleMetrics.space3) {
                Button("Add by address") { model.showAddByAddress = true }
                    .buttonStyle(.castlePrimary)
                Button("Try again") { model.refresh() }
                    .buttonStyle(.castleSecondary)
            }
        }
        .padding(.vertical, CastleMetrics.space2)
    }

    private func cause(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CastleMetrics.space2) {
            Text("\(n).").castleText(.labelMd).foregroundStyle(CastleColor.onSurface3).accessibilityHidden(true)
            Text(text).castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
        }
    }
}

struct ReceiverRow: View {
    @Environment(AppModel.self) private var model
    let receiver: Receiver

    var body: some View {
        Button {
            model.select(receiver)
        } label: {
            HStack(spacing: CastleMetrics.space3) {
                ReceiverIcon(kind: receiver.kind, endpointProtocol: receiver.bestEndpoint?.endpointProtocol ?? .dlna)
                VStack(alignment: .leading, spacing: 2) {
                    Text(receiver.name).castleText(.labelLg).foregroundStyle(CastleColor.onSurface)
                    Text("\(receiver.kind.word) · \(receiver.stateText)")
                        .castleText(.bodyXs)
                        .foregroundStyle(CastleColor.onSurface2)
                }
                Spacer(minLength: 0)
                if model.session?.receiver.id == receiver.id {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .foregroundStyle(CastleColor.primary)
                        .accessibilityLabel("Casting")
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(CastleColor.onSurface3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: CastleMetrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(receiver.accessibilitySummary)
        .accessibilityHint(receiver.isReady ? String(localized: "Choose what to play") : String(localized: "Connect to this TV"))
        .accessibilityAddTraits(.isButton)
    }
}

/// The system AirPlay picker plus, once a route is chosen, a way to play to it.
struct AirPlayRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            AirPlayRoutePicker()
                .frame(width: CastleMetrics.target, height: CastleMetrics.target)
            VStack(alignment: .leading, spacing: 2) {
                if model.airPlay.isAirPlayActive {
                    Text(model.airPlay.routeName ?? String(localized: "AirPlay")).castleText(.labelLg)
                    Text("Connected").castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2)
                } else {
                    Text("Apple TV and AirPlay TVs").castleText(.labelLg)
                    Text(model.airPlay.routesAvailable ? String(localized: "Tap the AirPlay button to choose one.") : String(localized: "None found on this network yet."))
                        .castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2)
                }
            }
            Spacer(minLength: 0)
            if model.airPlay.isAirPlayActive {
                Button("Choose") { model.selectAirPlay() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(minHeight: CastleMetrics.target)
    }
}

/// Compact Now Playing bar (chrome: glass on iOS 26, material before).
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    let session: CastSession

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            Button {
                model.showNowPlaying = true
            } label: {
                HStack(spacing: CastleMetrics.space3) {
                    Image(systemName: session.receiver.kind.symbol)
                        .foregroundStyle(CastleColor.primary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.currentItem?.title ?? session.state.spoken).castleText(.labelMd).lineLimit(1)
                        Text(session.receiver.name).castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Now playing on \(session.receiver.name)"))
            Button {
                Task { await session.togglePlay() }
            } label: {
                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: CastleMetrics.target, height: CastleMetrics.target)
            }
            .accessibilityLabel(session.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
        }
        .padding(.horizontal, CastleMetrics.space4)
        .padding(.vertical, CastleMetrics.space2)
        .castleChrome(in: Capsule())
    }
}
