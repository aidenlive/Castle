import SwiftUI
import CastleKit

// Surfaces, badges, labels and the ambient light: the pieces every screen is built from.

// MARK: - Glass (chrome only)

/// Liquid Glass on iOS 26, a thin material before it, and a solid surface with Reduce Transparency.
/// For chrome over content (chips, bars, the mini player, buttons over artwork); never for content.
private struct CastleGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.castleTheme) private var theme

    func body(content: Content) -> some View {
        if theme.reduceTransparency {
            content.background(theme.surface2, in: shape)
                .overlay(shape.stroke(theme.hairline, lineWidth: CastleMetrics.hairline))
        } else {
            glass(content)
        }
    }

    @ViewBuilder
    private func glass(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
        #else
        content.background(.ultraThinMaterial, in: shape)
        #endif
    }
}

extension View {
    func castleGlass<S: Shape>(in shape: S) -> some View { modifier(CastleGlassModifier(shape: shape)) }

    /// The old name, kept for chrome callers.
    func castleChrome<S: Shape>(in shape: S) -> some View { castleGlass(in: shape) }

    /// The look's page colour behind everything, edge to edge.
    func castleScreenBackground() -> some View { modifier(ScreenBackground()) }
}

private struct ScreenBackground: ViewModifier {
    @Environment(\.castleTheme) private var theme
    func body(content: Content) -> some View {
        content.background(theme.background.ignoresSafeArea())
    }
}

// MARK: - Cards and tiles

/// A content surface. Cinema: lit surface with a faint edge. Signal: an outline on black.
/// Gallery: paper with a hairline. `selected` rings it in the primary.
private struct CastleCardModifier: ViewModifier {
    var radius: CGFloat
    var selected: Bool
    @Environment(\.castleTheme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(selected ? theme.primary : theme.hairline,
                                        lineWidth: selected ? LookMetrics.cinemaHeroRing : CastleMetrics.hairline))
            .clipShape(shape)
    }

    private var fill: Color {
        switch theme.look {
        case .cinema: theme.surface
        case .signal: theme.isDark ? theme.background : theme.surface
        case .gallery: theme.surface
        }
    }
}

extension View {
    func castleCard(radius: CGFloat = CastleMetrics.radiusLg, selected: Bool = false) -> some View {
        modifier(CastleCardModifier(radius: radius, selected: selected))
    }
}

/// A group of rows on the look's surface: tiles in Cinema and Signal, hairline rows in Gallery.
struct CastleSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content
    @Environment(\.castleTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space3) {
            if let title {
                SectionTitle(title)
            }
            VStack(spacing: theme.look == .gallery ? 0 : CastleMetrics.space2) {
                content
            }
            .overlay(alignment: .top) {
                if theme.look == .gallery { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
            }
            if let footer {
                Text(footer)
                    .castleText(.bodyXs)
                    .foregroundStyle(theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, theme.look == .gallery ? 0 : CastleMetrics.space2)
            }
        }
    }
}

/// A section's title: a mono eyebrow in Cinema and Signal, a plain label in Gallery.
struct SectionTitle: View {
    let text: String
    @Environment(\.castleTheme) private var theme

    init(_ text: String) { self.text = text }

    var body: some View {
        Group {
            if theme.look == .gallery {
                Text(text).castleText(.headlineXs).foregroundStyle(theme.text)
            } else {
                Text(text).castleEyebrow().foregroundStyle(theme.quiet)
            }
        }
        .padding(.horizontal, theme.look == .gallery ? 0 : CastleMetrics.space2)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One custom row: optional leading view, title and detail, optional trailing view.
struct CastleRow<Leading: View, Trailing: View>: View {
    let title: String
    var detail: String?
    var titleColor: Color?
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title).castleText(.labelLg).foregroundStyle(titleColor ?? theme.text)
                if let detail {
                    Text(detail).castleText(.bodyXs).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: CastleMetrics.space2)
            trailing
        }
        .frame(maxWidth: .infinity, minHeight: CastleMetrics.target, alignment: .leading)
        .castleRowSurface()
    }
}

extension CastleRow where Leading == EmptyView {
    init(title: String, detail: String? = nil, titleColor: Color? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, detail: detail, titleColor: titleColor, leading: { EmptyView() }, trailing: trailing)
    }
}

extension CastleRow where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, detail: String? = nil, titleColor: Color? = nil) {
        self.init(title: title, detail: detail, titleColor: titleColor, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

/// A row's surface: a tile (Cinema, Signal) or a hairline-ruled band (Gallery).
private struct RowSurface: ViewModifier {
    @Environment(\.castleTheme) private var theme

    func body(content: Content) -> some View {
        switch theme.look {
        case .gallery:
            content
                .padding(.vertical, CastleMetrics.space4)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
        case .cinema, .signal:
            content
                .padding(.horizontal, CastleMetrics.space4)
                .padding(.vertical, CastleMetrics.space3)
                .castleCard(radius: CastleMetrics.radiusLg - CastleMetrics.space1)
        }
    }
}

extension View {
    func castleRowSurface() -> some View { modifier(RowSurface()) }
}

/// A key and a value on one row (replaces `LabeledContent` in a Form).
struct ValueRow: View {
    let title: String
    let value: String
    @Environment(\.castleTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CastleMetrics.space3) {
                Text(title).castleText(.bodySm).foregroundStyle(theme.text)
                Spacer(minLength: CastleMetrics.space2)
                Text(value).castleText(.bodySm).foregroundStyle(theme.textSecondary).multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).castleText(.bodySm).foregroundStyle(theme.text)
                Text(value).castleText(.bodySm).foregroundStyle(theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: CastleMetrics.target, alignment: .leading)
        .castleRowSurface()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Badges and labels

/// The receiver's category badge: Roku violet, Cast teal, AirPlay sky, DLNA orange.
struct CategoryBadge: View {
    let endpointProtocol: EndpointProtocol
    @Environment(\.castleTheme) private var theme

    var body: some View {
        let c = theme.category(endpointProtocol)
        Text(endpointProtocol.badgeName)
            .castleText(.labelSm)
            .foregroundStyle(c.fg)
            .padding(.horizontal, CastleMetrics.space2)
            .frame(minHeight: LookMetrics.galleryBadge)
            .background(c.bg, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusXs, style: .continuous))
            .accessibilityLabel(endpointProtocol.displayName)
    }
}

/// A small coloured dot: live, reconnecting, offline.
struct StatusDot: View {
    let color: Color
    var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: LookMetrics.statusDot, height: LookMetrics.statusDot)
            .background {
                if pulsing && !reduceMotion {
                    Circle().fill(color.opacity(0.4))
                        .scaleEffect(on ? 2.4 : 1)
                        .opacity(on ? 0 : 1)
                }
            }
            .onAppear {
                guard pulsing, !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { on = true }
            }
            .accessibilityHidden(true)
    }
}

/// The receiver's glyph in its category colour, on a tile or plain.
struct ReceiverGlyph: View {
    let kind: ReceiverKind
    let endpointProtocol: EndpointProtocol
    let plain: Bool
    @Environment(\.castleTheme) private var theme
    @ScaledMetric private var size: CGFloat

    init(kind: ReceiverKind, endpointProtocol: EndpointProtocol, plain: Bool = false, size: CGFloat = CastleMetrics.target) {
        self.kind = kind
        self.endpointProtocol = endpointProtocol
        self.plain = plain
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        let c = theme.category(endpointProtocol)
        Image(systemName: kind.symbol)
            .font(.system(size: size * (plain ? 0.9 : 0.45), weight: .regular))
            .foregroundStyle(c.fg)
            .frame(width: size, height: size, alignment: plain ? .leading : .center)
            .background {
                if !plain { RoundedRectangle(cornerRadius: CastleMetrics.radiusSm, style: .continuous).fill(c.bg) }
            }
            .accessibilityHidden(true)
    }
}

/// The old name for the tiled glyph.
typealias ReceiverIcon = ReceiverGlyph

// MARK: - Ambient light

/// Cinema's light: a large blurred primary circle drifting slowly in the corner.
struct AmbientGlow: View {
    var anchor: UnitPoint = .topLeading
    var intensity: Double = 1
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / LookMetrics.referenceWidth
            let d = LookMetrics.cinemaGlow * max(scale, 0.6)
            ZStack {
                Circle()
                    .fill(theme.glow)
                    .frame(width: d, height: d)
                    .position(x: geo.size.width * anchor.x + (drift ? 30 : -10) * scale,
                              y: geo.size.height * anchor.y + (drift ? 20 : -20) * scale)
                Circle()
                    .fill(theme.primary)
                    .frame(width: d * 0.5, height: d * 0.5)
                    .position(x: geo.size.width * (1 - anchor.x) * 0.9 + (drift ? -20 : 10) * scale,
                              y: geo.size.height * 0.55 + (drift ? -30 : 10) * scale)
                    .opacity(0.35)
            }
            .blur(radius: LookMetrics.cinemaGlowBlur * max(scale, 0.6))
            .opacity(LookMetrics.cinemaGlowOpacity * intensity * (theme.isDark ? 1 : 0.6))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

// MARK: - Fields

/// A text field on the look's surface: lit well (Cinema), outlined pill (Signal), ruled line (Gallery).
private struct CastleFieldModifier: ViewModifier {
    var focused: Bool
    var mono: Bool
    @Environment(\.castleTheme) private var theme

    func body(content: Content) -> some View {
        let styled = content
            .castleFont(mono ? CGFloat(CastleType.headlineXs.size) : CGFloat(CastleType.bodyMd.size),
                        weight: mono ? .medium : .regular, mono: mono, relativeTo: .body)
            .foregroundStyle(theme.text)
            .tint(theme.primary)
            .frame(minHeight: CastleMetrics.controlLg)
        switch theme.look {
        case .cinema:
            styled
                .padding(.horizontal, CastleMetrics.space4)
                .background(theme.surface2, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous)
                    .strokeBorder(focused ? theme.primary : theme.hairline, lineWidth: focused ? CastleMetrics.focusRing : CastleMetrics.hairline))
        case .signal:
            styled
                .padding(.horizontal, CastleMetrics.space5)
                .overlay(Capsule().strokeBorder(focused ? theme.primary : theme.hairline, lineWidth: focused ? CastleMetrics.focusRing : CastleMetrics.hairline))
        case .gallery:
            styled
                .overlay(alignment: .bottom) {
                    Rectangle().fill(focused ? theme.primary : theme.borderStrong)
                        .frame(height: focused ? CastleMetrics.focusRing : CastleMetrics.hairline)
                }
        }
    }
}

extension View {
    func castleField(focused: Bool, mono: Bool = false) -> some View {
        modifier(CastleFieldModifier(focused: focused, mono: mono))
    }
}

// MARK: - Progress

/// A spinner in the look's colours, with an optional line of text.
struct CastleProgress: View {
    var text: String?
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(spacing: CastleMetrics.space3) {
            ProgressView().tint(theme.primary)
            if let text {
                Text(text).castleText(.bodySm).foregroundStyle(theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A thin determinate bar: primary on a hairline track.
struct CastleProgressBar: View {
    let fraction: Double
    @Environment(\.castleTheme) private var theme

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.hairline)
                Capsule().fill(theme.primary).frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: theme.look == .gallery ? LookMetrics.galleryScrubber : CastleMetrics.space1)
        .animation(.easeOut(duration: CastleMetrics.durationNormal), value: fraction)
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

// MARK: - Sheet header

/// The top of every Castle sheet: eyebrow, title, and a close button that reads as one of the look's icon buttons.
struct SheetHeader: View {
    var eyebrow: String?
    let title: String
    var closeLabel = String(localized: "Close")
    var closeSymbol = "xmark"
    let close: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: CastleMetrics.space3) {
            VStack(alignment: .leading, spacing: CastleMetrics.space1) {
                if let eyebrow {
                    Text(eyebrow).castleEyebrow().foregroundStyle(theme.quiet)
                }
                Text(title)
                    .castleDisplay(theme.look == .gallery ? CGFloat(CastleType.headlineMd.size) : 26, tracking: -0.02)
                    .foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            IconButton(systemName: closeSymbol, label: closeLabel) { close() }
        }
        .padding(.horizontal, LookMetrics.screenPadding)
        .padding(.top, CastleMetrics.space6)
        .padding(.bottom, CastleMetrics.space4)
    }
}

extension View {
    /// Sheet chrome in the look: background, corner radius, a visible grabber.
    func castleSheetChrome() -> some View { modifier(SheetChrome()) }
}

private struct SheetChrome: ViewModifier {
    @Environment(\.castleTheme) private var theme
    func body(content: Content) -> some View {
        content
            .presentationBackground(theme.look == .gallery ? theme.background : (theme.look == .signal ? theme.background : theme.surface))
            .presentationCornerRadius(theme.look == .gallery ? CastleMetrics.radiusMd : LookMetrics.cinemaHeroRadius)
            .presentationDragIndicator(.visible)
    }
}
