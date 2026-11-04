import SwiftUI
import CastleKit

/// Gallery: Neue at full strength. A huge "Screens" title, numbered hairline rows with category badges,
/// one primary Cast button (`C-home.dc.html`). Follows the system appearance.
struct GalleryHome: View {
    let content: HomeContent
    let actions: HomeActions
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedID: String?

    private var selected: Receiver? {
        if let id = selectedID, let r = content.receivers.first(where: { $0.id == id }) { return r }
        return content.receivers.first { $0.id == content.activeID } ?? content.hero
    }

    var body: some View {
        let refresh = actions.refresh
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HomeHeader(items: [.add, .settings], actions: actions)
                Text("Screens")
                    .castleDisplay(LookMetrics.galleryTitle, tracking: -0.04)
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.top, CastleMetrics.space8)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .castleText(.bodySm)
                    .foregroundStyle(theme.textSecondary)
                    .padding(.top, CastleMetrics.space3 + 2)
                if !content.notices.isEmpty {
                    HomeNotices(notices: content.notices, actions: actions)
                        .padding(.top, CastleMetrics.space6)
                }
                rows.padding(.top, CastleMetrics.space7)
                otherWays.padding(.top, CastleMetrics.space8)
            }
            .padding(.horizontal, LookMetrics.screenPadding)
            .padding(.top, CastleMetrics.space3)
            .padding(.bottom, CastleMetrics.space6)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await refresh() }
        .castleScreenBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) { castBar }
    }

    private var subtitle: String {
        if let s = content.foundIn, !content.isEmpty {
            let seconds = s.formatted(.number.precision(.fractionLength(1)))
            return String(localized: "Your Wi-Fi · found in \(seconds) s")
        }
        return HomeCopy.screensLine(content)
    }

    // MARK: Rows

    @ViewBuilder
    private var rows: some View {
        VStack(spacing: 0) {
            if content.isEmpty {
                if content.searching {
                    ForEach(1...3, id: \.self) { n in
                        GalleryPlaceholderRow(number: n)
                    }
                    CastleProgress(text: String(localized: "Looking for TVs and speakers…"))
                        .padding(.top, CastleMetrics.space4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    empty
                }
            } else {
                ForEach(Array(content.receivers.enumerated()), id: \.element.id) { index, receiver in
                    GalleryRow(number: index + 1, receiver: receiver, content: content,
                               isSelected: receiver.id == selected?.id) {
                        tap(receiver)
                    }
                    .staggeredReveal(index)
                    .accessibilityAction(named: Text("Cast")) { actions.select(receiver) }
                }
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
    }

    private func tap(_ receiver: Receiver) {
        if receiver.id == selected?.id {
            actions.select(receiver)
        } else {
            withAnimation(.castle(reduceMotion)) { selectedID = receiver.id }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Nothing found.")
                .castleDisplay(CGFloat(CastleType.headlineMd.size), tracking: -0.02)
                .foregroundStyle(theme.text)
                .padding(.vertical, CastleMetrics.space5)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(HomeCopy.causes(localNetworkDenied: content.localNetworkDenied).enumerated()), id: \.offset) { i, cause in
                CauseRow(number: i + 1, text: cause)
                    .padding(.vertical, CastleMetrics.space4)
                    .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
            }
            Button("Try again") { actions.retry() }
                .buttonStyle(.castleQuiet)
                .padding(.top, CastleMetrics.space2)
        }
    }

    private var otherWays: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Other ways").castleEyebrow().foregroundStyle(theme.quiet).padding(.bottom, CastleMetrics.space3)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: CastleMetrics.space3) {
                AirPlayButton(isPreview: content.isPreview)
                VStack(alignment: .leading, spacing: 2) {
                    Text(content.airPlayActive ? (content.airPlayName ?? String(localized: "AirPlay")) : String(localized: "AirPlay"))
                        .castleText(.labelLg).foregroundStyle(theme.text)
                    Text(content.airPlayActive ? String(localized: "Connected") : String(localized: "Apple TV and AirPlay TVs"))
                        .castleText(.bodyXs).foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 0)
                if content.airPlayActive {
                    Button("Play here") { actions.chooseAirPlay() }.buttonStyle(.castleQuiet)
                }
            }
            .padding(.vertical, CastleMetrics.space2)
            .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
            .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
            Button { actions.findVideo() } label: {
                HStack {
                    Text("Find video on a web page").castleText(.labelLg).foregroundStyle(theme.text)
                    Spacer()
                    Image(systemName: "arrow.right").foregroundStyle(theme.text).accessibilityHidden(true)
                }
                .frame(minHeight: CastleMetrics.target + CastleMetrics.space4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.castleCard)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
        }
    }

    // MARK: Cast bar

    private var castBar: some View {
        HStack(spacing: CastleMetrics.space3 - 2) {
            Button {
                if let selected { actions.select(selected) }
            } label: {
                Text(castTitle)
            }
            .buttonStyle(.castlePrimary)
            .disabled(selected == nil)
            .zoomSource(NowPlayingTransition.receiverID(selected?.id ?? ""))
            Button("Add") { actions.addByAddress() }
                .buttonStyle(.castle(.secondary, fullWidth: false))
        }
        .padding(.horizontal, LookMetrics.screenPadding)
        .padding(.top, CastleMetrics.space3)
        .padding(.bottom, CastleMetrics.space2)
        .background(theme.background.opacity(0.96).ignoresSafeArea())
        .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
    }

    private var castTitle: String {
        guard let selected else { return String(localized: "Cast") }
        if selected.id == content.activeID { return String(localized: "Open \(selected.name)") }
        if !selected.isReady { return String(localized: "Connect to \(selected.name)") }
        return String(localized: "Cast to \(selected.name)")
    }
}

/// One numbered screen: index cell, name and what it's doing, category badge.
struct GalleryRow: View {
    let number: Int
    let receiver: Receiver
    let content: HomeContent
    let isSelected: Bool
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var indexSide: CGFloat = LookMetrics.galleryIndex

    var body: some View {
        let dormant = receiver.isDormant
        Button { action() } label: {
            HStack(spacing: CastleMetrics.space3 + 2) {
                Text(String(format: "%02d", number))
                    .castleMono(12)
                    .foregroundStyle(isSelected ? theme.onPrimary : theme.quiet)
                    .frame(width: indexSide, height: indexSide)
                    .background(isSelected ? theme.primary : Color.clear, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusXs, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusXs, style: .continuous)
                        .strokeBorder(isSelected ? Color.clear : theme.hairline, lineWidth: CastleMetrics.hairline))
                VStack(alignment: .leading, spacing: 2) {
                    Text(receiver.name)
                        .castleFont(LookMetrics.galleryRowTitle, weight: .medium, tracking: -0.015, relativeTo: .title2)
                        .foregroundStyle(dormant ? theme.quiet : theme.text)
                    Text(detail)
                        .castleText(.bodyXs)
                        .foregroundStyle(dormant ? theme.quiet : theme.textSecondary)
                }
                Spacer(minLength: CastleMetrics.space2)
                if let p = receiver.bestEndpoint?.endpointProtocol {
                    CategoryBadge(endpointProtocol: p)
                }
            }
            .padding(.vertical, CastleMetrics.space5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.castleCard)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeCopy.accessibilityLabel(receiver, content: content))
        .accessibilityHint(isSelected ? String(localized: "Double-tap to cast") : String(localized: "Double-tap to choose"))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
    }

    private var detail: String {
        let what = receiver.model.flatMap { $0.isEmpty ? nil : $0 } ?? receiver.kind.word
        if receiver.id == content.activeID, let title = content.nowShowing?.title {
            return String(localized: "\(what) · now showing \(title)")
        }
        if receiver.bestEndpoint?.endpointProtocol == .ecp {
            return String(localized: "Asleep · wakes when you cast")
        }
        if let s = receiver.shortState { return "\(what) · \(s)" }
        return what
    }
}

/// A numbered row waiting to be filled while TVs are found.
struct GalleryPlaceholderRow: View {
    let number: Int
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(spacing: CastleMetrics.space3 + 2) {
            Text(String(format: "%02d", number))
                .castleMono(12)
                .foregroundStyle(theme.textDisabled)
                .frame(width: LookMetrics.galleryIndex, height: LookMetrics.galleryIndex)
                .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusXs, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
            VStack(alignment: .leading, spacing: CastleMetrics.space2) {
                Capsule().fill(theme.surface3).frame(width: CGFloat(120 + number * 24), height: 14)
                Capsule().fill(theme.surface2).frame(width: CGFloat(80 + number * 12), height: 10)
            }
            .modifier(Breathing())
            Spacer()
        }
        .padding(.vertical, CastleMetrics.space5)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
        .accessibilityHidden(true)
    }
}
