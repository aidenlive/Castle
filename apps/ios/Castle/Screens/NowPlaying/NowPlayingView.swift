import SwiftUI
import CastleKit

// Now Playing is a signature screen (ADR 0013): one layout per look over the same session and controls
// (spec F4: artwork, title, scrubber with time, play/pause, back 10 s, forward 30 s, previous/next,
// queue, subtitles, volume, Stop). Buffering shows on the scrubber, never as a blocking overlay.

/// What the surrounding presentation offers the look's layout.
struct NowPlayingChrome {
    /// nil when embedded (iPad detail column).
    var close: (@MainActor () -> Void)?
    var openQueue: @MainActor () -> Void
    var askStop: @MainActor () -> Void
}

struct NowPlayingView: View {
    let session: CastSession
    var embedded = false
    @Environment(AppModel.self) private var model
    @Environment(\.castleTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showQueue = false
    @State private var confirmStop = false
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        lookLayout
            .id(theme.look)
            .transition(.opacity)
            .offset(y: dragOffset)
            .gesture(dismissDrag, including: dismissMask)
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog(stopTitle, isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop", role: .destructive, action: stopReceiver)
            } message: {
                Text("This clears the TV's queue.")
            }
            .sheet(isPresented: $showQueue) {
                QueueView(session: session)
                    .presentationDetents([.medium, .large])
                    .castleSheetChrome()
            }
            .sensoryFeedback(SensoryFeedback.impact(weight: .light), trigger: session.isPlaying)
    }

    // Small, explicitly typed pieces: one long expression here made the type checker give up
    // ("Failed to produce diagnostic").

    @ViewBuilder private var lookLayout: some View {
        let chrome: NowPlayingChrome = makeChrome()
        ZStack {
            switch theme.look {
            case .cinema: CinemaNowPlaying(session: session, chrome: chrome)
            case .signal: SignalNowPlaying(session: session, chrome: chrome)
            case .gallery: GalleryNowPlaying(session: session, chrome: chrome)
            }
        }
    }

    private func makeChrome() -> NowPlayingChrome {
        let dismissAction: DismissAction = dismiss
        var close: (@MainActor () -> Void)? = nil
        if !embedded {
            close = { dismissAction() }
        }
        let queue: Binding<Bool> = $showQueue
        let stop: Binding<Bool> = $confirmStop
        return NowPlayingChrome(
            close: close,
            openQueue: { queue.wrappedValue = true },
            askStop: { stop.wrappedValue = true })
    }

    private var stopTitle: String {
        String(localized: "Stop playing on \(session.receiver.name)?")
    }

    private var dismissMask: GestureMask {
        usesOwnDismissGesture ? GestureMask.all : GestureMask.none
    }

    private func stopReceiver() {
        Task { await model.endSession(stopReceiver: true) }
    }

    /// The zoom transition (iOS 18) brings its own pull-to-dismiss; otherwise pull down to close.
    private var usesOwnDismissGesture: Bool {
        !embedded && (!zoomTransitionAvailable || reduceMotion)
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: CastleMetrics.space5)
            .onChanged { v in
                guard v.translation.height > 0, abs(v.translation.height) > abs(v.translation.width) else { return }
                dragOffset = v.translation.height
            }
            .onEnded { v in
                if v.translation.height > 140 || v.predictedEndTranslation.height > 420 {
                    dismiss()
                } else {
                    withAnimation(.castle(reduceMotion)) { dragOffset = 0 }
                }
            }
    }
}

// MARK: - Shared pieces

/// Title, source and position in the queue.
struct NowPlayingInfo {
    let title: String
    /// "2 of 14", when the queue has more than one item.
    let position: String?
    /// "02 / 14" (Gallery).
    let ordinal: String?
    let source: String
    let laterInQueue: Int

    @MainActor
    init(_ session: CastSession) {
        title = session.currentItem?.title ?? session.state.spoken
        source = session.currentItem?.sourceLine ?? session.receiver.name
        let count = session.queue.count
        if let index = session.status?.index, count > 1 {
            position = String(localized: "\(index + 1) of \(count)")
            ordinal = String(format: "%02d / %02d", index + 1, count)
            laterInQueue = max(0, count - index - 1)
        } else {
            position = nil
            ordinal = nil
            laterInQueue = 0
        }
    }

    /// "FROM YOUR PHONE · 2 OF 14"
    var eyebrow: String { [source, position].compactMap { $0 }.joined(separator: " · ") }
}

/// The session's state as callouts: connecting, reconnecting, failures, hand-offs, refusals.
struct NowPlayingBanners: View {
    let session: CastSession
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: CastleMetrics.space3) {
            switch session.phase {
            case .connecting:
                Callout(tone: .info, symbol: "antenna.radiowaves.left.and.right",
                        title: String(localized: "Connecting to \(session.receiver.name)…"), message: nil)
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
    }
}

/// Play/pause in the look: white with a primary glow (Cinema), primary with a halo (Signal), primary (Gallery).
struct PlayPauseButton: View {
    let session: CastSession
    let diameter: CGFloat
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1

    var body: some View {
        let d = diameter * min(scale, 1.35)
        Button {
            Task { await session.togglePlay() }
        } label: {
            Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: d * 0.34, weight: .semibold))
                .foregroundStyle(theme.look == .cinema ? theme.background : theme.onPrimary)
                .frame(width: d, height: d)
                .background {
                    switch theme.look {
                    case .cinema:
                        Circle().fill(theme.text)
                            .shadow(color: theme.glow.opacity(theme.reduceTransparency ? 0 : 0.7), radius: 24, x: 0, y: 16)
                    case .signal:
                        Circle().fill(theme.primary)
                            .overlay(Circle().stroke(theme.primary.opacity(0.16), lineWidth: LookMetrics.signalHalo * 2).padding(-LookMetrics.signalHalo))
                    case .gallery:
                        Circle().fill(theme.primary)
                    }
                }
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .buttonStyle(.castleCard)
        .disabled(session.currentItem == nil)
        .accessibilityLabel(session.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
    }
}

/// An icon transport control (previous, ±seconds, next), at least 44 pt.
struct TransportButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = LookMetrics.cinemaTransport
    let enabled: Bool
    let action: @MainActor @Sendable () async -> Void
    @Environment(\.castleTheme) private var theme

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.54, weight: .regular))
                .foregroundStyle(theme.text)
                .frame(width: max(size, CastleMetrics.target), height: max(size, CastleMetrics.target))
                .contentShape(Rectangle())
        }
        .buttonStyle(.castleCard)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}

/// Subtitles as a menu, with the look's label.
struct SubtitlesMenu<Label: View>: View {
    let session: CastSession
    @ViewBuilder let label: Label

    var body: some View {
        if let tracks = session.currentItem?.textTracks, !tracks.isEmpty {
            Menu {
                Button("Off") { Task { await session.setTextTrack(nil) } }
                ForEach(tracks) { t in
                    Button(t.label ?? t.language) { Task { await session.setTextTrack(t.id) } }
                }
            } label: {
                label
            }
            .accessibilityLabel(Text("Subtitles"))
            .accessibilityValue(session.status?.textTrackId == nil ? Text("Off") : Text("On"))
        }
    }
}

/// Volume on the look's scrubber, adjustable in tenths with VoiceOver.
struct VolumeControl: View {
    let session: CastSession
    @Environment(\.castleTheme) private var theme
    @State private var level: Double = 0.5
    @State private var editing = false

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            Image(systemName: "speaker.fill").foregroundStyle(theme.quiet).accessibilityHidden(true)
            LinearScrubber(fraction: level, buffering: false, enabled: true,
                           onScrub: { f in
                               editing = true
                               level = f
                           },
                           onCommit: { f in
                               level = f
                               editing = false
                               Task { await session.setVolume(f) }
                           })
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(theme.quiet).accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Volume"))
        .accessibilityValue(Text(level, format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: level = min(1, level + 0.1)
            case .decrement: level = max(0, level - 0.1)
            @unknown default: break
            }
            let target = level
            Task { await session.setVolume(target) }
        }
        .onAppear { level = session.status?.volume ?? level }
        .onChange(of: session.status?.volume) { _, v in if !editing, let v { level = v } }
    }
}

/// "Casting with Google Cast".
struct CastingWithLine: View {
    let session: CastSession
    @Environment(\.castleTheme) private var theme

    var body: some View {
        Text(String(localized: "Casting with \(session.endpoint.endpointProtocol.displayName)"))
            .castleText(.caption)
            .foregroundStyle(theme.quiet)
    }
}

extension CastSession {
    var canSeek: Bool { capabilities.seek && currentItem?.isLive != true }
}
