import SwiftUI
import CastleKit

/// Find video (ADR 0011 step 3): the page on top, every stream it plays underneath with "Cast this".
/// A thin view over `FindVideoModel`, in the look: a glass address bar, the found list on the look's surface.
struct FindVideoView: View {
    let model: FindVideoModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var addressFocused: Bool
    /// Counts star taps, for the haptic (not page changes that flip the star).
    @State private var starTaps = 0

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            topBar(text: $model.address)
            ZStack(alignment: .top) {
                FindVideoWebView(model: model)
                if model.isLoading {
                    GeometryReader { geo in
                        Rectangle().fill(theme.primary)
                            .frame(width: geo.size.width * model.progress, height: CastleMetrics.focusRing)
                            .animation(.easeOut(duration: CastleMetrics.durationFast), value: model.progress)
                    }
                    .frame(height: CastleMetrics.focusRing)
                    .accessibilityElement()
                    .accessibilityLabel("Loading page")
                    .accessibilityValue(Text(model.progress, format: .percent.precision(.fractionLength(0))))
                }
            }
            panel
        }
        .castleScreenBackground()
        .animation(.castle(reduceMotion), value: model.found.count)
    }

    private func topBar(text: Binding<String>) -> some View {
        HStack(spacing: CastleMetrics.space2) {
            IconButton(systemName: "xmark", label: String(localized: "Done")) { dismiss() }
            HStack(spacing: CastleMetrics.space2) {
                Image(systemName: model.pageURL?.scheme == "https" ? "lock.fill" : "globe")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.quiet)
                    .accessibilityHidden(true)
                TextField("Search or enter address", text: text)
                    .keyboardType(.webSearch)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($addressFocused)
                    .onSubmit { model.go() }
                    .castleText(.bodySm)
                    .foregroundStyle(theme.text)
                    .accessibilityLabel("Page address")
            }
            .padding(.horizontal, CastleMetrics.space4)
            .frame(minHeight: CastleMetrics.target)
            .background(addressBackground)
            .overlay(Capsule().strokeBorder(addressFocused ? theme.primary : theme.hairline,
                                            lineWidth: addressFocused ? CastleMetrics.focusRing : CastleMetrics.hairline))
            if model.links != nil { favoriteButton }
            IconButton(systemName: "chevron.backward", label: String(localized: "Back")) { model.goBack() }
                .disabled(!model.canGoBack)
            IconButton(systemName: "arrow.clockwise", label: String(localized: "Reload")) { model.reload() }
        }
        .padding(.horizontal, CastleMetrics.space3)
        .padding(.vertical, CastleMetrics.space2)
    }

    /// Saves or unsaves the page (ADR 0014); filled in the primary when it is a favourite.
    private var favoriteButton: some View {
        let saved = model.isFavorite
        return Button {
            model.toggleFavorite()
            starTaps += 1
        } label: {
            Label {
                Text(saved ? String(localized: "Remove from favourites") : String(localized: "Add to favourites"))
            } icon: {
                Image(systemName: saved ? "star.fill" : "star")
                    .foregroundStyle(saved ? theme.primary : theme.text)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(CastleIconButtonStyle())
        .disabled(!model.canFavorite)
        .accessibilityLabel(saved ? String(localized: "Remove from favourites") : String(localized: "Add to favourites"))
        .accessibilityAddTraits(saved ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .sensoryFeedback(saved ? SensoryFeedback.success : SensoryFeedback.selection, trigger: starTaps)
    }

    @ViewBuilder
    private var addressBackground: some View {
        switch theme.look {
        case .cinema: Capsule().fill(theme.surface2)
        case .signal: Capsule().fill(Color.clear)
        case .gallery: Capsule().fill(theme.surface)
        }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(theme.hairline).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, CastleMetrics.space2)
                .accessibilityHidden(true)
            panelContent
                .padding(.horizontal, LookMetrics.screenPadding)
                .padding(.vertical, CastleMetrics.space4)
        }
        .frame(maxWidth: .infinity, maxHeight: 320, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: theme.look == .gallery ? 0 : LookMetrics.cinemaHeroRadius,
                                   topTrailingRadius: theme.look == .gallery ? 0 : LookMetrics.cinemaHeroRadius, style: .continuous)
                .fill(theme.look == .cinema ? theme.surface : theme.background)
                .overlay(alignment: .top) {
                    if theme.look != .cinema { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
                }
                .ignoresSafeArea(edges: .bottom)
                .shadow(color: .black.opacity(theme.isDark ? 0.5 : 0.08), radius: 20, x: 0, y: -6)
        }
    }

    @ViewBuilder
    private var panelContent: some View {
        if let site = model.protectedSite {
            Callout(tone: .warning, symbol: "lock",
                    title: String(localized: "\(site.name) plays only in its own app"),
                    message: String(localized: "Open it there and use its AirPlay or Chromecast button."),
                    actionTitle: String(localized: "Open \(site.name)"),
                    action: { openURL(site.openURL) })
        } else if model.found.isEmpty {
            if model.sawProtected {
                Callout(tone: .warning, symbol: "lock",
                        title: String(localized: "This video is copy-protected"),
                        message: String(localized: "Castle doesn't cast protected media. Use the site's own app and its AirPlay or Chromecast button."))
            } else {
                HStack(alignment: .top, spacing: CastleMetrics.space3) {
                    Image(systemName: "play.circle")
                        .font(.system(size: CastleMetrics.iconXl + 4))
                        .foregroundStyle(theme.primary)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: CastleMetrics.space1) {
                        Text("Press play on the video").castleText(.headlineXs).foregroundStyle(theme.text)
                        Text("Castle lists every video the page plays. Pick one to cast.")
                            .castleText(.bodySm).foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        } else {
            VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                Text("Found on this page").castleEyebrow().foregroundStyle(theme.quiet)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    VStack(spacing: theme.look == .gallery ? 0 : CastleMetrics.space2) {
                        ForEach(Array(model.found.enumerated()), id: \.element.id) { index, stream in
                            FoundStreamRow(stream: stream,
                                           isPlaying: model.playingID == stream.id,
                                           isCasting: model.castingID == stream.id,
                                           refusal: model.refusals[stream.id],
                                           castTitle: castTitle) {
                                Task { await model.cast(stream) }
                            }
                            .staggeredReveal(index)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var castTitle: String {
        model.receiverName.map { String(localized: "Cast to \($0)") } ?? String(localized: "Cast this")
    }
}

/// One found stream: what it is, where it comes from, and the cast button.
private struct FoundStreamRow: View {
    let stream: FoundStream
    let isPlaying: Bool
    let isCasting: Bool
    let refusal: String?
    let castTitle: String
    let cast: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space2) {
            HStack(spacing: CastleMetrics.space3) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: CastleMetrics.space2) {
                        Text(stream.stream.displayName).castleText(.labelLg).foregroundStyle(theme.text)
                        if isPlaying {
                            HStack(spacing: CastleMetrics.space1) {
                                StatusDot(color: theme.primary, pulsing: true)
                                Text("Playing").castleText(.labelSm).foregroundStyle(theme.primaryText)
                            }
                        }
                    }
                    Text(stream.stream.url.host ?? "").castleText(.bodyXs).foregroundStyle(theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                if isCasting {
                    ProgressView().tint(theme.primary)
                } else {
                    Button(castTitle) { cast() }
                        .buttonStyle(.castle(.primary, size: .small, fullWidth: false))
                }
            }
            if let refusal {
                Text(refusal).castleText(.bodySm).foregroundStyle(theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(minHeight: CastleMetrics.target)
        .castleRowSurface()
        .accessibilityElement(children: .contain)
    }
}
