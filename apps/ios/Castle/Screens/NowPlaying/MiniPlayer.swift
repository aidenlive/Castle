import SwiftUI
import CastleKit

/// The compact Now Playing bar on Home (chrome): glass in Cinema, a ringed disc in Signal, a ruled bar in Gallery.
struct MiniPlayer: View {
    let session: CastSession
    let open: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var art: CGFloat = 40

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            Button { open() } label: {
                HStack(spacing: CastleMetrics.space3) {
                    artwork
                    VStack(alignment: .leading, spacing: 1) {
                        if theme.look == .gallery {
                            Text(String(localized: "Now on \(session.receiver.name)")).castleEyebrow(10).foregroundStyle(theme.quiet).lineLimit(1)
                            Text(session.currentItem?.title ?? session.state.spoken).castleText(.labelLg).foregroundStyle(theme.text).lineLimit(1)
                        } else {
                            Text(session.currentItem?.title ?? session.state.spoken).castleText(.labelMd).foregroundStyle(theme.text).lineLimit(1)
                            HStack(spacing: CastleMetrics.space1 + 2) {
                                StatusDot(color: dotColor, pulsing: session.isPlaying)
                                Text(session.receiver.name).castleText(.bodyXs).foregroundStyle(theme.quiet).lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.castleCard)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Now playing on \(session.receiver.name): \(session.currentItem?.title ?? session.state.spoken)"))
            .accessibilityHint(String(localized: "Opens Now Playing"))
            .accessibilityAddTraits(.isButton)

            playButton
        }
        .padding(.leading, CastleMetrics.space2)
        .padding(.trailing, CastleMetrics.space1 + 2)
        .padding(.vertical, CastleMetrics.space1 + 2)
        .background { surface }
        .overlay(alignment: .bottom) {
            if theme.look != .signal { progress }
        }
        .zoomSource(NowPlayingTransition.miniPlayerID)
    }

    private var dotColor: Color {
        switch session.phase {
        case .active: theme.success
        case .connecting, .reconnecting: theme.warning
        case .failed, .stopped: theme.error
        }
    }

    @ViewBuilder
    private var artwork: some View {
        switch theme.look {
        case .cinema:
            ArtworkView(item: session.currentItem, seed: session.receiver.id)
                .frame(width: art, height: art)
                .clipShape(RoundedRectangle(cornerRadius: CastleMetrics.radiusSm, style: .continuous))
        case .signal:
            PlaybackTimeline(session: session) { time in
                ZStack {
                    Circle().stroke(theme.text.opacity(0.14), lineWidth: 2.5)
                    Circle().trim(from: 0, to: time.fraction)
                        .stroke(theme.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    ArtworkView(item: session.currentItem, seed: session.receiver.id)
                        .clipShape(Circle())
                        .padding(5)
                }
            }
            .frame(width: art + 6, height: art + 6)
        case .gallery:
            ArtworkView(item: session.currentItem, seed: session.receiver.id)
                .frame(width: art, height: art)
                .clipShape(Rectangle())
        }
    }

    @ViewBuilder
    private var playButton: some View {
        let label = session.isPlaying ? String(localized: "Pause") : String(localized: "Play")
        switch theme.look {
        case .gallery:
            Button(label) { Task { await session.togglePlay() } }
                .buttonStyle(.castleQuiet)
                .disabled(session.currentItem == nil)
        case .cinema, .signal:
            Button {
                Task { await session.togglePlay() }
            } label: {
                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: CastleMetrics.iconMd, weight: .semibold))
                    .foregroundStyle(theme.look == .signal ? theme.onPrimary : theme.text)
                    .frame(width: CastleMetrics.target, height: CastleMetrics.target)
                    .background(theme.look == .signal ? theme.primary : theme.scrim, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.castleCard)
            .disabled(session.currentItem == nil)
            .accessibilityLabel(label)
        }
    }

    @ViewBuilder
    private var surface: some View {
        switch theme.look {
        case .cinema:
            Capsule().fill(Color.clear).castleGlass(in: Capsule())
        case .signal:
            Capsule().fill(theme.background.opacity(0.94))
                .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
        case .gallery:
            Rectangle().fill(theme.surface)
                .overlay(Rectangle().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
        }
    }

    private var progress: some View {
        PlaybackTimeline(session: session) { time in
            GeometryReader { geo in
                Rectangle()
                    .fill(theme.look == .gallery ? theme.text : theme.primary)
                    .frame(width: geo.size.width * time.fraction, height: theme.look == .gallery ? 1 : 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .padding(.horizontal, theme.look == .cinema ? CastleMetrics.space6 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
