import SwiftUI
import CastleKit

/// Gallery: content full-bleed on top, big type, a hairline scrubber, controls set as words
/// (`C-nowplaying.dc.html`).
struct GalleryNowPlaying: View {
    let session: CastSession
    let chrome: NowPlayingChrome
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showVolume = false

    var body: some View {
        let info = NowPlayingInfo(session)
        GeometryReader { geo in
            let artHeight = (geo.size.height + geo.safeAreaInsets.top) * LookMetrics.galleryArtFraction
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ArtworkView(item: session.currentItem, seed: session.receiver.id)
                        .frame(height: artHeight)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .overlay(alignment: .topLeading) {
                            HStack {
                                if let close = chrome.close {
                                    IconButton(systemName: "chevron.down", label: String(localized: "Close")) { close() }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, CastleMetrics.space5)
                            .padding(.top, geo.safeAreaInsets.top + CastleMetrics.space2)
                        }
                        .id(session.currentItem?.id)
                        .transition(.opacity)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .center) {
                            Text([info.ordinal, session.receiver.name].compactMap { $0 }.joined(separator: " · "))
                                .castleEyebrow()
                                .foregroundStyle(theme.quiet)
                            Spacer(minLength: CastleMetrics.space2)
                            CategoryBadge(endpointProtocol: session.endpoint.endpointProtocol)
                        }
                        Text(info.title)
                            .castleFont(LookMetrics.galleryNowTitle, weight: .medium, tracking: -0.03, relativeTo: .largeTitle)
                            .foregroundStyle(theme.text)
                            .lineLimit(3)
                            .padding(.top, CastleMetrics.space3)
                            .accessibilityAddTraits(.isHeader)
                        NowPlayingBanners(session: session).padding(.top, CastleMetrics.space4)
                        SessionScrubber(session: session).padding(.top, CastleMetrics.space4)
                        Spacer(minLength: CastleMetrics.space6)
                        transport
                        if showVolume {
                            VolumeControl(session: session).padding(.top, CastleMetrics.space4).transition(.opacity)
                        }
                        footer.padding(.top, CastleMetrics.space5)
                        CastingWithLine(session: session).padding(.top, CastleMetrics.space3)
                    }
                    .padding(.horizontal, LookMetrics.screenPadding)
                    .padding(.top, CastleMetrics.space6)
                    .padding(.bottom, CastleMetrics.space6)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height + geo.safeAreaInsets.top - artHeight, alignment: .top)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
        .castleScreenBackground()
        .animation(.castle(reduceMotion), value: session.currentItem?.id)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            word(String(localized: "Previous"), enabled: session.hasPrevious) { await session.previous() }
            Spacer(minLength: CastleMetrics.space1)
            word("−10", spoken: String(localized: "Back 10 seconds"), enabled: session.canSeek) { await session.skip(by: -10_000) }
            Spacer(minLength: CastleMetrics.space1)
            PlayPauseButton(session: session, diameter: LookMetrics.galleryPlay)
            Spacer(minLength: CastleMetrics.space1)
            word("+30", spoken: String(localized: "Forward 30 seconds"), enabled: session.canSeek) { await session.skip(by: 30_000) }
            Spacer(minLength: CastleMetrics.space1)
            word(String(localized: "Next"), enabled: session.hasNext) { await session.next() }
        }
    }

    private func word(_ title: String, spoken: String? = nil, enabled: Bool,
                      _ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Text(verbatim: title)
                .castleText(.bodyMd)
                .monospacedDigit()
                .foregroundStyle(theme.text)
                .padding(.horizontal, CastleMetrics.space1)
                .frame(minWidth: CastleMetrics.target, minHeight: CastleMetrics.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.castleCard)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(spoken ?? title)
    }

    private var footer: some View {
        let later = NowPlayingInfo(session).laterInQueue
        return HStack {
            Button(later > 0 ? String(localized: "Queue · \(later) more") : String(localized: "Queue")) { chrome.openQueue() }
                .buttonStyle(.castleQuiet)
            Spacer(minLength: CastleMetrics.space2)
            SubtitlesMenu(session: session) {
                Text("Subtitles")
                    .castleText(.bodySm)
                    .foregroundStyle(session.status?.textTrackId == nil ? theme.textSecondary : theme.primaryText)
                    .frame(minHeight: CastleMetrics.target)
            }
            if session.capabilities.volume {
                Spacer(minLength: CastleMetrics.space2)
                Button("Volume") { withAnimation(.castle(reduceMotion)) { showVolume.toggle() } }
                    .buttonStyle(.castleQuiet)
            }
            Spacer(minLength: CastleMetrics.space2)
            Button("Stop") { chrome.askStop() }
                .buttonStyle(.castleQuiet)
        }
        .padding(.top, CastleMetrics.space3 + 2)
        .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
    }
}
