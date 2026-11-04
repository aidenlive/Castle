import SwiftUI
import CastleKit

/// Cinema: full-bleed artwork over a blurred, content-coloured backdrop; large white transport; glass chips
/// (`A-nowplaying.dc.html`).
struct CinemaNowPlaying: View {
    let session: CastSession
    let chrome: NowPlayingChrome
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showVolume = false

    var body: some View {
        let info = NowPlayingInfo(session)
        GeometryReader { geo in
            let side = min(geo.size.width - LookMetrics.screenPadding * 2, LookMetrics.cinemaArtwork * 1.3, geo.size.height * 0.44)
            ZStack {
                backdrop
                ScrollView {
                    VStack(spacing: 0) {
                        topBar
                        NowPlayingBanners(session: session).padding(.top, CastleMetrics.space4)
                        ArtworkView(item: session.currentItem, seed: session.receiver.id)
                            .frame(width: side, height: side)
                            .clipShape(RoundedRectangle(cornerRadius: LookMetrics.cinemaArtworkRadius, style: .continuous))
                            .shadow(color: .black.opacity(0.6), radius: 40, x: 0, y: 30)
                            .padding(.top, CastleMetrics.space8 - CastleMetrics.space1)
                            .id(session.currentItem?.id)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                        VStack(alignment: .leading, spacing: CastleMetrics.space2 - 2) {
                            Text(info.eyebrow).castleEyebrow().foregroundStyle(theme.quiet)
                            Text(info.title)
                                .castleFont(LookMetrics.cinemaNowTitle, weight: .medium, tracking: -0.025, relativeTo: .title)
                                .foregroundStyle(theme.text)
                                .lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, CastleMetrics.space7)
                        .accessibilityElement(children: .combine)
                        SessionScrubber(session: session).padding(.top, CastleMetrics.space4)
                        Spacer(minLength: CastleMetrics.space6)
                        transport
                        chips.padding(.top, CastleMetrics.space6 + CastleMetrics.space1)
                        if showVolume {
                            VolumeControl(session: session).padding(.top, CastleMetrics.space4)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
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
        .animation(.castle(reduceMotion), value: session.currentItem?.id)
    }

    /// The artwork again, huge and blurred: the room lit by what's on.
    private var backdrop: some View {
        ZStack {
            theme.background
            ArtworkView(item: session.currentItem, seed: session.receiver.id)
                .scaleEffect(1.5)
                .blur(radius: LookMetrics.cinemaBackdropBlur)
                .opacity(0.9)
            LinearGradient(stops: [
                .init(color: theme.background.opacity(theme.increasedContrast ? 0.5 : 0.2), location: 0),
                .init(color: theme.background.opacity(theme.increasedContrast ? 0.8 : 0.55), location: 0.55),
                .init(color: theme.background, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack {
            if let close = chrome.close {
                IconButton(systemName: "chevron.down", label: String(localized: "Close"), placement: .overContent) { close() }
            } else {
                Color.clear.frame(width: CastleMetrics.target, height: CastleMetrics.target)
            }
            Spacer(minLength: CastleMetrics.space2)
            HStack(spacing: CastleMetrics.space2) {
                StatusDot(color: statusColor, pulsing: session.isPlaying)
                Text(session.receiver.name).castleText(.labelMd).foregroundStyle(theme.text).lineLimit(1)
            }
            .padding(.horizontal, CastleMetrics.space3 + 2)
            .frame(minHeight: LookMetrics.pillHeight)
            .castleGlass(in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityLabel(String(localized: "Playing on \(session.receiver.name)"))
            Spacer(minLength: CastleMetrics.space2)
            IconButton(systemName: "list.bullet", label: String(localized: "Queue"), placement: .overContent) { chrome.openQueue() }
        }
    }

    private var statusColor: Color {
        switch session.phase {
        case .active: theme.success
        case .connecting, .reconnecting: theme.warning
        case .failed, .stopped: theme.error
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            TransportButton(symbol: "backward.end.fill", label: String(localized: "Previous"), enabled: session.hasPrevious) { await session.previous() }
            Spacer(minLength: 0)
            TransportButton(symbol: "gobackward.10", label: String(localized: "Back 10 seconds"), enabled: session.canSeek) { await session.skip(by: -10_000) }
            Spacer(minLength: 0)
            PlayPauseButton(session: session, diameter: LookMetrics.cinemaPlay)
            Spacer(minLength: 0)
            TransportButton(symbol: "goforward.30", label: String(localized: "Forward 30 seconds"), enabled: session.canSeek) { await session.skip(by: 30_000) }
            Spacer(minLength: 0)
            TransportButton(symbol: "forward.end.fill", label: String(localized: "Next"), enabled: session.hasNext) { await session.next() }
        }
        .padding(.horizontal, CastleMetrics.space1 + 2)
    }

    private var chips: some View {
        HStack(spacing: CastleMetrics.space2 + 2) {
            SubtitlesMenu(session: session) {
                Text("Subtitles")
                    .castleText(.labelMd)
                    .foregroundStyle(session.status?.textTrackId == nil ? theme.text : theme.primaryText)
                    .padding(.horizontal, CastleMetrics.space4)
                    .frame(minHeight: LookMetrics.chipHeight)
                    .castleGlass(in: Capsule())
                    .frame(minHeight: CastleMetrics.target)
            }
            if session.capabilities.volume {
                Button {
                    withAnimation(.castle(reduceMotion)) { showVolume.toggle() }
                } label: {
                    Text("Volume")
                }
                .buttonStyle(CastleChipStyle(selected: showVolume))
            }
            Button("Stop") { chrome.askStop() }
                .buttonStyle(.castleChip)
        }
    }
}
