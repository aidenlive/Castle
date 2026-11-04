import SwiftUI
import CastleKit

/// Signal: the artwork in a circle with progress as a draggable ring around it; round controls
/// (`B-nowplaying.dc.html`).
struct SignalNowPlaying: View {
    let session: CastSession
    let chrome: NowPlayingChrome
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showVolume = false

    var body: some View {
        let info = NowPlayingInfo(session)
        GeometryReader { geo in
            let dial = min(geo.size.width - LookMetrics.screenPadding * 2, LookMetrics.signalDial * 1.3, geo.size.height * 0.42)
            ZStack {
                theme.background.ignoresSafeArea()
                SignalRings(center: CGPoint(x: geo.size.width / 2, y: CastleMetrics.target + CastleMetrics.space9 + dial / 2),
                            scale: dial / LookMetrics.signalDial * 1.05, searching: false)
                    .opacity(0.35)
                ScrollView {
                    VStack(spacing: 0) {
                        topBar
                        SessionScrubber(session: session, dial: true) {
                            ArtworkView(item: session.currentItem, seed: session.receiver.id)
                        }
                        .frame(width: dial, height: dial)
                        .padding(.top, CastleMetrics.space9)
                        NowPlayingBanners(session: session).padding(.top, CastleMetrics.space5)
                        VStack(spacing: CastleMetrics.space2 - 2) {
                            Text(info.title)
                                .castleFont(LookMetrics.signalNowTitle, weight: .medium, tracking: -0.02, relativeTo: .title)
                                .foregroundStyle(theme.text)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                            PlaybackTimeline(session: session) { time in
                                Text(subline(time, info))
                                    .castleText(.bodySm)
                                    .monospacedDigit()
                                    .foregroundStyle(theme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.top, CastleMetrics.space7)
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: CastleMetrics.space6)
                        transport
                        chips.padding(.top, CastleMetrics.space5 + 2)
                        if showVolume {
                            VolumeControl(session: session).padding(.top, CastleMetrics.space4)
                                .transition(.opacity)
                        }
                        CastingWithLine(session: session).padding(.top, CastleMetrics.space5)
                    }
                    .padding(.horizontal, LookMetrics.screenPadding)
                    .padding(.top, CastleMetrics.space2)
                    .padding(.bottom, CastleMetrics.space5)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
        }
    }

    private func subline(_ time: PlaybackTime, _ info: NowPlayingInfo) -> String {
        var parts: [String] = []
        if time.live {
            parts.append(String(localized: "Live"))
        } else if time.hasTimeline {
            parts.append(String(localized: "\(TimeText.clock(time.position)) of \(TimeText.clock(time.duration))"))
        } else {
            parts.append(session.state.spoken)
        }
        if let position = info.position {
            parts.append(String(localized: "\(position) \(info.source.lowercased())"))
        } else {
            parts.append(info.source)
        }
        return parts.joined(separator: " · ")
    }

    private var topBar: some View {
        HStack {
            if let close = chrome.close {
                IconButton(systemName: "chevron.down", label: String(localized: "Close")) { close() }
            } else {
                Color.clear.frame(width: CastleMetrics.target, height: CastleMetrics.target)
            }
            Spacer(minLength: CastleMetrics.space2)
            HStack(spacing: CastleMetrics.space2) {
                StatusDot(color: liveColor, pulsing: session.phase == .active && session.isPlaying)
                Text(liveText).castleEyebrow(12).foregroundStyle(liveColor).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: CastleMetrics.space2)
            IconButton(systemName: "list.bullet", label: String(localized: "Queue")) { chrome.openQueue() }
        }
    }

    private var liveText: String {
        switch session.phase {
        case .active: String(localized: "Live on \(session.receiver.name)")
        case .connecting: String(localized: "Connecting to \(session.receiver.name)")
        case .reconnecting: String(localized: "Reconnecting")
        case .failed, .stopped: String(localized: "Not connected")
        }
    }

    private var liveColor: Color {
        switch session.phase {
        case .active: theme.primaryText
        case .connecting, .reconnecting: theme.warningText
        case .failed, .stopped: theme.errorText
        }
    }

    private var transport: some View {
        HStack(spacing: CastleMetrics.space5 + 2) {
            RoundSeek(label: "−10", spoken: String(localized: "Back 10 seconds"), enabled: session.canSeek) { await session.skip(by: -10_000) }
            PlayPauseButton(session: session, diameter: LookMetrics.signalPlay)
            RoundSeek(label: "+30", spoken: String(localized: "Forward 30 seconds"), enabled: session.canSeek) { await session.skip(by: 30_000) }
        }
    }

    private var chips: some View {
        VStack(spacing: CastleMetrics.space2) {
            HStack(spacing: CastleMetrics.space2) {
                Button("Previous") { Task { await session.previous() } }
                    .buttonStyle(.castleChip)
                    .disabled(!session.hasPrevious)
                Button("Next") { Task { await session.next() } }
                    .buttonStyle(.castleChip)
                    .disabled(!session.hasNext)
                Button("Stop") { chrome.askStop() }
                    .buttonStyle(.castleChip)
            }
            HStack(spacing: CastleMetrics.space2) {
                SubtitlesMenu(session: session) {
                    Text("Subtitles")
                        .castleText(.labelMd)
                        .foregroundStyle(session.status?.textTrackId == nil ? theme.text : theme.primaryText)
                        .padding(.horizontal, CastleMetrics.space4)
                        .frame(minHeight: LookMetrics.chipHeight)
                        .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
                        .frame(minHeight: CastleMetrics.target)
                }
                if session.capabilities.volume {
                    Button("Volume") { withAnimation(.castle(reduceMotion)) { showVolume.toggle() } }
                        .buttonStyle(CastleChipStyle(selected: showVolume))
                }
            }
        }
    }
}

/// A 56 pt outlined circle with "−10" or "+30" in it.
struct RoundSeek: View {
    let label: String
    let spoken: String
    let enabled: Bool
    let action: @MainActor @Sendable () async -> Void
    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = LookMetrics.signalSide

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            Text(verbatim: label)
                .castleText(.labelLg)
                .monospacedDigit()
                .foregroundStyle(theme.text)
                .frame(width: side, height: side)
                .overlay(Circle().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.castleCard)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(spoken)
    }
}
