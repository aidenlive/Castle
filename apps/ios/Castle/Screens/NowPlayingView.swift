import SwiftUI
import CastleKit

/// The control surface (spec F4): artwork, title, scrubber with elapsed and remaining time,
/// play/pause, back 10 s, forward 30 s, previous/next, queue, subtitles, volume, Stop.
/// Buffering shows a spinner on the scrubber head, never a blocking overlay.
struct NowPlayingView: View {
    let session: CastSession
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrubbing: Double?
    @State private var showQueue = false
    @State private var confirmStop = false

    var body: some View {
        ScrollView {
            VStack(spacing: CastleMetrics.space6) {
                banners
                artwork
                titles
                scrubber
                transport
                secondary
            }
            .padding(CastleMetrics.space5)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(CastleColor.background)
        .navigationTitle(session.receiver.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Stop", role: .destructive) { confirmStop = true }
                    .tint(CastleColor.error)
            }
        }
        .confirmationDialog("Stop playing on \(session.receiver.name)?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop", role: .destructive) {
                Task { await model.endSession(stopReceiver: true) }
            }
        } message: {
            Text("This clears the TV's queue.")
        }
        .sheet(isPresented: $showQueue) {
            NavigationStack { QueueView(session: session) }
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var banners: some View {
        switch session.phase {
        case .connecting:
            Callout(tone: .info, symbol: "antenna.radiowaves.left.and.right", title: String(localized: "Connecting to \(session.receiver.name)…"), message: nil)
        case .reconnecting:
            Callout(tone: .warning, symbol: "wifi.exclamationmark", title: String(localized: "Reconnecting…"),
                    message: String(localized: "The TV keeps playing. Castle will catch up when it's back."))
        case let .failed(message):
            Callout(tone: .error, symbol: "exclamationmark.triangle", title: String(localized: "Couldn't connect"), message: message,
                    actionTitle: String(localized: "Try again"), action: { Task { await session.attach() } })
        case .active, .stopped:
            EmptyView()
        }
        if session.isForeign {
            Callout(tone: .info, symbol: "person.2", title: String(localized: "Another phone is casting"),
                    message: String(localized: "Castle shows what's playing and won't replace it until you choose something."))
        }
        if session.playsLocalFiles && session.endpoint.endpointProtocol != .airplay {
            Callout(tone: .warning, symbol: "iphone",
                    title: String(localized: "Keep Castle open"),
                    message: String(localized: "This TV plays files from this phone. If you lock the phone or leave Castle, playback may stop after about 30 seconds."))
        }
        if session.endpoint.endpointProtocol == .airplay && !model.airPlay.isAirPlayActive {
            Callout(tone: .warning, symbol: "airplayvideo",
                    title: String(localized: "Playing on this phone"),
                    message: String(localized: "Choose an AirPlay device with the AirPlay button on the home screen."))
        }
        if let error = session.status?.error {
            Callout(tone: .error, symbol: "exclamationmark.octagon", title: String(localized: "The TV couldn't play this"), message: error.message)
        }
        if let error = session.lastError {
            Callout(tone: .error, symbol: "exclamationmark.circle", title: error, message: nil,
                    actionTitle: String(localized: "Dismiss"), action: { session.lastError = nil })
        }
        if !session.refused.isEmpty {
            Callout(tone: .info, symbol: "line.3.horizontal.decrease",
                    title: String(localized: "Left out: \(session.refused.count)"),
                    message: session.refused.map { "\($0.item.title): \($0.reason.localized)" }.joined(separator: "\n"))
        }
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: CastleMetrics.radiusLg, style: .continuous)
                .fill(CastleColor.surface3)
            if let art = session.currentItem?.artworkUrl.flatMap(URL.init(string:)) {
                AsyncImage(url: art) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholderSymbol
                }
            } else {
                placeholderSymbol
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: CastleMetrics.radiusLg, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholderSymbol: some View {
        Image(systemName: symbol(for: session.currentItem?.kind))
            .font(.system(size: CastleMetrics.fab))
            .foregroundStyle(CastleColor.onSurface3)
    }

    private func symbol(for kind: MediaKind?) -> String {
        switch kind {
        case .audio: "music.note"
        case .image: "photo"
        case .video: "film"
        case nil: session.receiver.kind.symbol
        }
    }

    private var titles: some View {
        VStack(spacing: CastleMetrics.space1) {
            Text(session.currentItem?.title ?? session.state.spoken)
                .castleText(.headlineSm)
                .multilineTextAlignment(.center)
            HStack(spacing: CastleMetrics.space2) {
                if let subtitle = session.currentItem?.subtitle {
                    Text(subtitle)
                }
                if let index = session.status?.index, session.queue.count > 1 {
                    Text("\(index + 1) of \(session.queue.count)")
                }
            }
            .castleText(.bodySm)
            .foregroundStyle(CastleColor.onSurface2)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Scrubber

    private var scrubber: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let live = session.currentItem?.isLive == true || session.status?.live == true
            let duration = session.status?.durationMs ?? session.currentItem?.durationMs ?? 0
            let position = scrubbing.map { Int($0) } ?? session.position(at: context.date)
            VStack(spacing: CastleMetrics.space2) {
                if live || duration <= 0 {
                    HStack {
                        Label(live ? String(localized: "Live") : session.state.spoken, systemImage: live ? "dot.radiowaves.left.and.right" : "clock")
                            .castleText(.labelMd)
                        Spacer()
                        if session.state == .buffering { ProgressView() }
                    }
                } else {
                    ScrubberTrack(
                        fraction: Double(position) / Double(max(duration, 1)),
                        buffering: session.state == .buffering || session.state == .loading,
                        enabled: session.capabilities.seek,
                        onScrub: { f in scrubbing = f * Double(duration) },
                        onCommit: { f in
                            let target = Int(f * Double(duration))
                            Task {
                                await session.seek(to: target)
                                scrubbing = nil
                            }
                        })
                    .accessibilityElement()
                    .accessibilityLabel("Playback position")
                    .accessibilityValue(String(localized: "\(TimeText.spoken(position)) of \(TimeText.spoken(duration))"))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: Task { await session.skip(by: 30_000) }
                        case .decrement: Task { await session.skip(by: -10_000) }
                        @unknown default: break
                        }
                    }
                    HStack {
                        Text(TimeText.clock(position))
                        Spacer()
                        Text("-" + TimeText.clock(max(0, duration - position)))
                    }
                    .castleText(.mono)
                    .foregroundStyle(CastleColor.onSurface2)
                    .accessibilityHidden(true)
                }
            }
        }
    }

    // MARK: Controls

    private var transport: some View {
        let canSeek = session.capabilities.seek && session.currentItem?.isLive != true
        return HStack(spacing: CastleMetrics.space4) {
            control("backward.end.fill", String(localized: "Previous"), enabled: session.hasPrevious) { await session.previous() }
            control("gobackward.10", String(localized: "Back 10 seconds"), enabled: canSeek) { await session.skip(by: -10_000) }
            Button {
                Task { await session.togglePlay() }
            } label: {
                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title)
                    .foregroundStyle(CastleColor.onPrimary)
                    .frame(width: CastleMetrics.fab + CastleMetrics.space4, height: CastleMetrics.fab + CastleMetrics.space4)
                    .background(CastleColor.primary, in: Circle())
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .accessibilityLabel(session.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            .disabled(session.currentItem == nil)
            control("goforward.30", String(localized: "Forward 30 seconds"), enabled: canSeek) { await session.skip(by: 30_000) }
            control("forward.end.fill", String(localized: "Next"), enabled: session.hasNext) { await session.next() }
        }
        .buttonStyle(.plain)
    }

    private func control(_ symbol: String, _ label: String, enabled: Bool, _ action: @escaping @Sendable @MainActor () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: symbol)
                .font(.title2)
                .frame(width: CastleMetrics.target, height: CastleMetrics.target)
                .foregroundStyle(enabled ? CastleColor.onSurface : CastleColor.onSurface3)
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var secondary: some View {
        VStack(spacing: CastleMetrics.space4) {
            HStack(spacing: CastleMetrics.space3) {
                Button {
                    showQueue = true
                } label: {
                    Label("Queue", systemImage: "list.bullet")
                }
                .buttonStyle(.castleSecondary)
                if let tracks = session.currentItem?.textTracks, !tracks.isEmpty {
                    Menu {
                        Button("Off") { Task { await session.setTextTrack(nil) } }
                        ForEach(tracks) { t in
                            Button(t.label ?? t.language) { Task { await session.setTextTrack(t.id) } }
                        }
                    } label: {
                        Label("Subtitles", systemImage: session.status?.textTrackId == nil ? "captions.bubble" : "captions.bubble.fill")
                            .castleText(.labelLg)
                            .frame(maxWidth: .infinity, minHeight: CastleMetrics.controlLg)
                            .foregroundStyle(CastleColor.primary)
                            .background(CastleColor.surface3, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
                    }
                }
            }
            if session.capabilities.volume {
                VolumeRow(session: session)
            }
            Text(String(localized: "Casting with \(session.endpoint.endpointProtocol.displayName)"))
                .castleText(.caption)
                .foregroundStyle(CastleColor.onSurface3)
        }
    }
}

/// A scrubber with a spinner on its head while buffering.
struct ScrubberTrack: View {
    let fraction: Double
    let buffering: Bool
    let enabled: Bool
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var dragging: Double?
    @ScaledMetric(relativeTo: .body) private var head: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let f = min(1, max(0, dragging ?? fraction))
            ZStack(alignment: .leading) {
                Capsule().fill(CastleColor.surface3).frame(height: 6)
                Capsule().fill(CastleColor.primary).frame(width: width * f, height: 6)
                ZStack {
                    Circle().fill(CastleColor.surface).shadow(radius: 1)
                    if buffering { ProgressView().controlSize(.mini) }
                    else { Circle().fill(CastleColor.primary).padding(4) }
                }
                .frame(width: head, height: head)
                .offset(x: width * f - head / 2)
            }
            .frame(height: CastleMetrics.target)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let nf = min(1, max(0, v.location.x / width))
                        dragging = nf
                        onScrub(nf)
                    }
                    .onEnded { v in
                        let nf = min(1, max(0, v.location.x / width))
                        dragging = nil
                        onCommit(nf)
                    },
                including: enabled ? .all : .none)
        }
        .frame(height: CastleMetrics.target)
    }
}

struct VolumeRow: View {
    let session: CastSession
    @State private var level: Double = 0.5
    @State private var editing = false

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            Image(systemName: "speaker.fill").foregroundStyle(CastleColor.onSurface3).accessibilityHidden(true)
            Slider(value: $level, in: 0...1, onEditingChanged: { isEditing in
                editing = isEditing
                if !isEditing { Task { await session.setVolume(level) } }
            })
            .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(CastleColor.onSurface3).accessibilityHidden(true)
        }
        .onAppear { level = session.status?.volume ?? level }
        .onChange(of: session.status?.volume) { _, v in if !editing, let v { level = v } }
    }
}

/// The queue, with jump, remove and reorder.
struct QueueView: View {
    let session: CastSession
    @Environment(\.dismiss) private var dismiss
    @State private var repeatMode: RepeatMode = .off

    var body: some View {
        List {
            ForEach(session.queue) { item in
                Button {
                    Task { await session.jump(to: item.id) }
                } label: {
                    HStack {
                        Text(item.title).castleText(.labelLg).foregroundStyle(CastleColor.onSurface)
                        Spacer()
                        if item.id == session.currentItem?.id {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(CastleColor.primary)
                                .accessibilityLabel("Now playing")
                        }
                    }
                }
                .accessibilityHint("Plays this item")
            }
            .onDelete { offsets in
                let ids = offsets.map { session.queue[$0].id }
                Task { for id in ids { await session.remove(id) } }
            }
            .onMove { from, to in
                guard let first = from.first else { return }
                let id = session.queue[first].id
                Task { await session.move(id, to: to > first ? to - 1 : to) }
            }
            Section {
                Picker("Repeat", selection: $repeatMode) {
                    Text("Off").tag(RepeatMode.off)
                    Text("This item").tag(RepeatMode.one)
                    Text("All").tag(RepeatMode.all)
                }
                .onChange(of: repeatMode) { _, mode in
                    guard mode != (session.status?.repeatMode ?? .off) else { return }
                    Task { await session.setRepeat(mode) }
                }
            }
        }
        .navigationTitle("Queue")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .onAppear { repeatMode = session.status?.repeatMode ?? .off }
        .overlay {
            if session.queue.isEmpty {
                ContentUnavailableView("Nothing queued", systemImage: "list.bullet", description: Text("Choose photos, files or a link to start a queue."))
            }
        }
    }
}
