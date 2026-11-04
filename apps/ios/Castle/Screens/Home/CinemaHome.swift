import SwiftUI
import CastleKit

/// Cinema: dark, lit by content. A large title; the active or last-used TV as a hero card showing what
/// is on it; the other TVs as a two-column grid; ambient light from the primary (`A-home.dc.html`).
struct CinemaHome: View {
    let content: HomeContent
    let actions: HomeActions
    @Environment(\.castleTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let refresh = actions.refresh
        ZStack(alignment: .top) {
            theme.background.ignoresSafeArea()
            AmbientGlow(anchor: UnitPoint(x: 0.2, y: 0.1))
            ScrollView {
                VStack(alignment: .leading, spacing: CastleMetrics.space6 + CastleMetrics.space1) {
                    HomeHeader(items: [.add, .settings], actions: actions)
                    titleBlock
                    HomeNotices(notices: content.notices, actions: actions)
                    if let hero = content.hero {
                        CinemaHeroCard(receiver: hero, content: content) { actions.select(hero) }
                            .staggeredReveal(0)
                    }
                    if content.isEmpty {
                        if content.searching { CinemaSearching() } else { CinemaEmpty(content: content, actions: actions) }
                    } else {
                        grid
                    }
                    moreWays
                }
                .padding(.horizontal, LookMetrics.screenPadding)
                .padding(.top, CastleMetrics.space3)
                .padding(.bottom, CastleMetrics.space8)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space2 + 2) {
            Text("Choose\na screen")
                .castleDisplay(LookMetrics.cinemaTitle)
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: CastleMetrics.space2) {
                if content.searching && !content.isEmpty {
                    ProgressView().controlSize(.mini).tint(theme.quiet)
                }
                Text(HomeCopy.screensLine(content))
                    .castleText(.bodySm)
                    .foregroundStyle(theme.quiet)
            }
        }
    }

    private var columns: Int { typeSize.isAccessibilitySize ? 1 : 2 }

    private var grid: some View {
        let others = content.others
        let rows: [[Receiver]] = stride(from: 0, to: others.count, by: columns).map {
            Array(others[$0..<min($0 + columns, others.count)])
        }
        return VStack(spacing: CastleMetrics.space3) {
            ForEach(Array(rows.enumerated()), id: \.element.first?.id) { rowIndex, row in
                if row.count == columns && columns > 1 {
                    HStack(alignment: .top, spacing: CastleMetrics.space3) {
                        ForEach(Array(row.enumerated()), id: \.element.id) { i, r in
                            CinemaTile(receiver: r, content: content, wide: false) { actions.select(r) }
                                .staggeredReveal(1 + rowIndex * columns + i)
                        }
                    }
                } else {
                    ForEach(row) { r in
                        CinemaTile(receiver: r, content: content, wide: true) { actions.select(r) }
                            .staggeredReveal(1 + rowIndex * columns)
                    }
                }
            }
        }
    }

    private var moreWays: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space3) {
            SectionTitle(String(localized: "More ways to cast"))
            HStack(spacing: CastleMetrics.space3) {
                AirPlayButton(isPreview: content.isPreview)
                    .background(theme.scrim, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(content.airPlayActive ? (content.airPlayName ?? String(localized: "AirPlay")) : String(localized: "AirPlay"))
                        .castleText(.labelLg).foregroundStyle(theme.text)
                    Text(content.airPlayActive ? String(localized: "Connected")
                         : (content.airPlayAvailable ? String(localized: "Apple TV and AirPlay TVs nearby") : String(localized: "None found on this network yet")))
                        .castleText(.bodyXs).foregroundStyle(theme.quiet)
                }
                Spacer(minLength: 0)
                if content.airPlayActive {
                    Button("Play here") { actions.chooseAirPlay() }
                        .buttonStyle(.castle(.primary, size: .small, fullWidth: false))
                }
            }
            .padding(CastleMetrics.space3)
            .castleCard(radius: CastleMetrics.radiusLg)

            Button { actions.findVideo() } label: {
                HStack(spacing: CastleMetrics.space3) {
                    Image(systemName: "safari")
                        .font(.system(size: CastleMetrics.iconMd))
                        .foregroundStyle(theme.text)
                        .frame(width: CastleMetrics.target, height: CastleMetrics.target)
                        .background(theme.scrim, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Find video on a web page").castleText(.labelLg).foregroundStyle(theme.text)
                        Text("Open the page, press play, cast what it plays.").castleText(.bodyXs).foregroundStyle(theme.quiet)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").foregroundStyle(theme.quiet).accessibilityHidden(true)
                }
                .padding(CastleMetrics.space3)
                .castleCard(radius: CastleMetrics.radiusLg)
            }
            .buttonStyle(.castleCard)
        }
        .padding(.top, CastleMetrics.space2)
    }
}

/// The hero: what's on the TV as a picture, the TV's name, and "Open".
struct CinemaHeroCard: View {
    let receiver: Receiver
    let content: HomeContent
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var artHeight: CGFloat = LookMetrics.cinemaHeroArt

    var body: some View {
        let isActive = receiver.id == content.activeID
        Button { action() } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    ArtworkView(item: isActive ? content.nowShowing : nil, seed: receiver.id)
                    LinearGradient(colors: [theme.surface.opacity(0), theme.surface],
                                   startPoint: UnitPoint(x: 0.5, y: 0.4), endPoint: .bottom)
                    HStack(spacing: CastleMetrics.space2) {
                        if isActive && content.isPlaying { StatusDot(color: theme.success, pulsing: true) }
                        Text(HomeCopy.heroChip(content, receiver))
                            .castleEyebrow()
                            .lineLimit(1)
                    }
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, CastleMetrics.space2 + 2)
                    .padding(.vertical, CastleMetrics.space2 - 2)
                    .background(theme.background.opacity(0.6), in: Capsule())
                    .padding(.leading, CastleMetrics.space4 + 2)
                    .padding(.top, CastleMetrics.space4)
                }
                .frame(height: artHeight)
                .clipped()

                HStack(spacing: CastleMetrics.space3) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(receiver.name)
                            .castleFont(20, weight: .medium, tracking: -0.015, relativeTo: .title3)
                            .foregroundStyle(theme.text)
                        Text(receiver.detailLine).castleText(.bodyXs).foregroundStyle(theme.quiet)
                    }
                    Spacer(minLength: CastleMetrics.space2)
                    Text(isActive ? String(localized: "Open") : (receiver.isReady ? String(localized: "Cast") : String(localized: "Pair")))
                        .castleText(.labelMd)
                        .foregroundStyle(theme.onPrimary)
                        .padding(.horizontal, CastleMetrics.space4)
                        .frame(minHeight: LookMetrics.pillHeight)
                        .background(theme.primary, in: Capsule())
                }
                .padding(.horizontal, CastleMetrics.space5)
                .padding(.top, CastleMetrics.space4)
                .padding(.bottom, CastleMetrics.space5)
            }
            .castleCard(radius: LookMetrics.cinemaHeroRadius, selected: true)
            .shadow(color: theme.glow.opacity(theme.reduceTransparency ? 0 : 0.45), radius: 30, x: 0, y: 24)
            .contentShape(RoundedRectangle(cornerRadius: LookMetrics.cinemaHeroRadius, style: .continuous))
        }
        .buttonStyle(.castleCard)
        .zoomSource(NowPlayingTransition.receiverID(receiver.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeCopy.accessibilityLabel(receiver, content: content))
        .accessibilityHint(HomeCopy.accessibilityHint(receiver, content: content))
        .accessibilityAddTraits(.isButton)
    }
}

/// A TV in the grid: glyph in its category colour, name, how Castle reaches it.
struct CinemaTile: View {
    let receiver: Receiver
    let content: HomeContent
    let wide: Bool
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme

    var body: some View {
        let p = receiver.bestEndpoint?.endpointProtocol ?? .dlna
        let isActive = receiver.id == content.activeID
        Button { action() } label: {
            Group {
                if wide {
                    HStack(spacing: CastleMetrics.space4) {
                        ReceiverGlyph(kind: receiver.kind, endpointProtocol: p, plain: true, size: 28)
                        labels
                        Spacer(minLength: 0)
                        state(isActive)
                    }
                } else {
                    VStack(alignment: .leading, spacing: CastleMetrics.space5 + 2) {
                        HStack {
                            ReceiverGlyph(kind: receiver.kind, endpointProtocol: p, plain: true, size: 28)
                            Spacer(minLength: 0)
                            state(isActive)
                        }
                        labels
                    }
                }
            }
            .padding(CastleMetrics.space4 + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .castleCard(radius: LookMetrics.cinemaCardRadius, selected: isActive)
            .opacity(receiver.isDormant ? 0.72 : 1)
            .contentShape(RoundedRectangle(cornerRadius: LookMetrics.cinemaCardRadius, style: .continuous))
        }
        .buttonStyle(.castleCard)
        .zoomSource(NowPlayingTransition.receiverID(receiver.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeCopy.accessibilityLabel(receiver, content: content))
        .accessibilityHint(HomeCopy.accessibilityHint(receiver, content: content))
        .accessibilityAddTraits(.isButton)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(receiver.name).castleFont(16, weight: .medium, relativeTo: .headline).foregroundStyle(theme.text)
                .lineLimit(2)
            Text(receiver.detailLine).castleFont(13, relativeTo: .footnote).foregroundStyle(theme.quiet)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private func state(_ isActive: Bool) -> some View {
        if isActive {
            StatusDot(color: theme.success, pulsing: content.isPlaying)
        } else if let s = receiver.shortState {
            Text(s).castleFont(13, relativeTo: .footnote).foregroundStyle(theme.quiet)
        }
    }
}

/// Looking for TVs: the hero and two tiles as breathing silhouettes.
struct CinemaSearching: View {
    @Environment(\.castleTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space3) {
            RoundedRectangle(cornerRadius: LookMetrics.cinemaHeroRadius, style: .continuous)
                .fill(theme.surface)
                .frame(height: LookMetrics.cinemaHeroArt + 76)
                .overlay(alignment: .bottomLeading) {
                    CastleProgress(text: String(localized: "Looking for TVs and speakers…"))
                        .padding(CastleMetrics.space5)
                }
            HStack(spacing: CastleMetrics.space3) {
                RoundedRectangle(cornerRadius: LookMetrics.cinemaCardRadius, style: .continuous).fill(theme.surface).frame(height: 112)
                RoundedRectangle(cornerRadius: LookMetrics.cinemaCardRadius, style: .continuous).fill(theme.surface).frame(height: 112)
            }
            .modifier(Breathing())
            .accessibilityHidden(true)
        }
    }
}

/// Nothing found after 8 s: why, in order, and what to do.
struct CinemaEmpty: View {
    let content: HomeContent
    let actions: HomeActions
    @Environment(\.castleTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space5) {
            ZStack {
                ForEach(0..<3) { i in
                    Circle().stroke(theme.primary.opacity(0.25 - Double(i) * 0.07), lineWidth: CastleMetrics.hairline)
                        .frame(width: CGFloat(56 + i * 36), height: CGFloat(56 + i * 36))
                }
                Image(systemName: "tv.slash").font(.system(size: CastleMetrics.iconXl)).foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 140)
            .accessibilityHidden(true)
            Text("No screens found").castleText(.headlineSm).foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                ForEach(Array(HomeCopy.causes(localNetworkDenied: content.localNetworkDenied).enumerated()), id: \.offset) { i, cause in
                    CauseRow(number: i + 1, text: cause)
                }
            }
            HStack(spacing: CastleMetrics.space3) {
                Button("Add by address") { actions.addByAddress() }.buttonStyle(.castlePrimary)
                Button("Try again") { actions.retry() }.buttonStyle(.castleSecondary)
            }
        }
        .padding(CastleMetrics.space5)
        .castleCard(radius: LookMetrics.cinemaHeroRadius)
    }
}
