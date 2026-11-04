import SwiftUI
import UIKit
import CastleKit

// SwiftUI mapping of the generated, platform-neutral tokens (CastleTokens.swift; ADR 0008, 0012, 0013).
// The active look and the person's primary resolve into one `CastleTheme`, passed down the environment.
// Components read `@Environment(\.castleTheme)`, never raw values (AGENTS.md).
// Compiled into the app and the share extension.

extension UIColor {
    convenience init(_ c: CastleRGBA) {
        self.init(red: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255, alpha: CGFloat(c.alpha) / 255)
    }
}

extension Color {
    /// A colour that follows light and dark appearance.
    init(light: CastleRGBA, dark: CastleRGBA) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }

    /// One fixed token value.
    init(_ c: CastleRGBA) {
        self.init(.sRGB, red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255, opacity: Double(c.alpha) / 255)
    }
}

// MARK: - Theme

/// Every colour a screen needs, resolved for one look, one primary family and one appearance.
struct CastleTheme: Sendable, Equatable {
    let look: Look
    let family: String
    let isDark: Bool
    let increasedContrast: Bool
    let reduceTransparency: Bool
    /// The raw scheme, with the person's primary applied.
    let scheme: CastleColorScheme

    let background: Color
    let surface: Color
    let surface2: Color
    let surface3: Color
    let border: Color
    let borderStrong: Color
    let text: Color
    let textSecondary: Color
    let textMuted: Color
    let textDisabled: Color
    let inverseSurface: Color
    let inverseText: Color
    let primary: Color
    let primaryHover: Color
    let primaryText: Color
    let primarySoft: Color
    let onPrimary: Color
    let success: Color
    let warning: Color
    let error: Color
    let info: Color
    let successText: Color
    let warningText: Color
    let errorText: Color
    let infoText: Color
    let successSurface: Color
    let warningSurface: Color
    let errorSurface: Color
    let infoSurface: Color
    let scrim: Color
    let scrimStrong: Color
    let overlay: Color
    /// The family's 500 step: the ambient light behind Cinema and Signal.
    let glow: Color
    /// Hairlines: card edges, rows, rings. Stronger with Increase Contrast.
    let hairline: Color
    /// Muted text, raised to secondary with Increase Contrast.
    let quiet: Color

    static func resolve(look: Look, family: String, systemIsDark: Bool,
                        increasedContrast: Bool = false, reduceTransparency: Bool = false) -> CastleTheme {
        let dark = look.alwaysDark || systemIsDark
        let fam = CastlePrimaryOptions.families.contains(family) ? family : CastlePrimaryOptions.defaultFamily
        let base = dark ? CastleColors.dark : CastleColors.light
        let options = dark ? CastlePrimaryOptions.dark : CastlePrimaryOptions.light
        let s = options[fam].map { base.withPrimary($0) } ?? base
        let glowRGBA = CastlePrimaryOptions.light[fam]?.primary ?? s.primary

        let hairline: Color
        switch look {
        case .cinema: hairline = Color(s.text).opacity(increasedContrast ? 0.24 : 0.08)
        case .signal: hairline = Color(s.text).opacity(increasedContrast ? 0.36 : 0.17)
        case .gallery: hairline = Color(increasedContrast ? s.borderStrong : s.surface3)
        }

        return CastleTheme(
            look: look, family: fam, isDark: dark, increasedContrast: increasedContrast,
            reduceTransparency: reduceTransparency, scheme: s,
            background: Color(s.background), surface: Color(s.surface), surface2: Color(s.surface2),
            surface3: Color(s.surface3), border: Color(s.border), borderStrong: Color(s.borderStrong),
            text: Color(s.text), textSecondary: Color(s.textSecondary), textMuted: Color(s.textMuted),
            textDisabled: Color(s.textDisabled), inverseSurface: Color(s.inverseSurface), inverseText: Color(s.inverseText),
            primary: Color(s.primary), primaryHover: Color(s.primaryHover), primaryText: Color(s.primaryText),
            primarySoft: Color(s.primarySoft), onPrimary: Color(s.onPrimary),
            success: Color(s.success), warning: Color(s.warning), error: Color(s.error), info: Color(s.info),
            successText: Color(s.successText), warningText: Color(s.warningText), errorText: Color(s.errorText),
            infoText: Color(s.infoText), successSurface: Color(s.successSurface), warningSurface: Color(s.warningSurface),
            errorSurface: Color(s.errorSurface), infoSurface: Color(s.infoSurface),
            scrim: Color(s.scrim), scrimStrong: Color(s.scrimStrong), overlay: Color(s.overlay),
            glow: Color(glowRGBA), hairline: hairline,
            quiet: Color(increasedContrast ? s.textSecondary : s.textMuted))
    }

    /// Cinema, pink, dark: what a view sees with no provider above it.
    static let standard = CastleTheme.resolve(look: .cinema, family: CastlePrimaryOptions.defaultFamily, systemIsDark: true)

    /// A family's fill in this theme's appearance, for the colour swatches.
    func swatch(_ family: String) -> Color {
        let options = isDark ? CastlePrimaryOptions.dark : CastlePrimaryOptions.light
        return options[family].map { Color($0.primary) } ?? primary
    }

    /// Receiver-kind category colours (roku violet, cast teal, airplay sky, dlna orange; ADR 0012).
    func category(_ p: EndpointProtocol) -> (fg: Color, bg: Color) {
        switch p {
        case .crp, .ecp: (Color(scheme.catRoku), Color(scheme.catRokuSurface))
        case .cast: (Color(scheme.catCast), Color(scheme.catCastSurface))
        case .airplay: (Color(scheme.catAirplay), Color(scheme.catAirplaySurface))
        case .dlna: (Color(scheme.catDlna), Color(scheme.catDlnaSurface))
        }
    }

    /// The colour for a callout tone.
    func tone(_ t: CalloutTone) -> (fg: Color, text: Color, bg: Color) {
        switch t {
        case .info: (info, infoText, infoSurface)
        case .warning: (warning, warningText, warningSurface)
        case .error: (error, errorText, errorSurface)
        case .success: (success, successText, successSurface)
        }
    }
}

enum CalloutTone: Sendable { case info, warning, error, success }

private struct CastleThemeKey: EnvironmentKey {
    static var defaultValue: CastleTheme { .standard }
}

extension EnvironmentValues {
    var castleTheme: CastleTheme {
        get { self[CastleThemeKey.self] }
        set { self[CastleThemeKey.self] = newValue }
    }
}

// MARK: - Provider

/// Resolves the theme for a look and family and hands it down; forces dark for Cinema and Signal.
/// The window's own style is set too, so sheets, menus, keyboards and alerts match.
struct CastleThemeProvider: ViewModifier {
    let look: Look
    let family: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let theme = CastleTheme.resolve(look: look, family: family, systemIsDark: colorScheme == .dark,
                                        increasedContrast: contrast == .increased, reduceTransparency: reduceTransparency)
        content
            .environment(\.castleTheme, theme)
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
            .tint(theme.primary)
            .background(WindowStyle(forceDark: look.alwaysDark).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

extension View {
    /// Applies the person's look and colour to this view tree.
    func castleTheme(look: Look, family: String) -> some View {
        modifier(CastleThemeProvider(look: look, family: family))
    }
}

/// Sets the hosting window's interface style: dark for Cinema and Signal, the system's for Gallery.
/// (`preferredColorScheme(nil)` does not reliably hand control back to the system once set.)
private struct WindowStyle: UIViewRepresentable {
    let forceDark: Bool

    func makeUIView(context: Context) -> WindowStyleView {
        let view = WindowStyleView()
        view.style = forceDark ? .dark : .unspecified
        return view
    }

    func updateUIView(_ view: WindowStyleView, context: Context) {
        view.style = forceDark ? .dark : .unspecified
    }
}

private final class WindowStyleView: UIView {
    var style: UIUserInterfaceStyle = .unspecified {
        didSet { apply() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
    }

    private func apply() {
        guard let window, window.overrideUserInterfaceStyle != style else { return }
        window.overrideUserInterfaceStyle = style
    }
}

// MARK: - Metrics

enum CastleMetrics {
    static let space1 = CGFloat(CastleSpace.s1)
    static let space2 = CGFloat(CastleSpace.s2)
    static let space3 = CGFloat(CastleSpace.s3)
    static let space4 = CGFloat(CastleSpace.s4)
    static let space5 = CGFloat(CastleSpace.s5)
    static let space6 = CGFloat(CastleSpace.s6)
    static let space7 = CGFloat(CastleSpace.s7)
    static let space8 = CGFloat(CastleSpace.s8)
    static let space9 = CGFloat(CastleSpace.s9)
    static let space10 = CGFloat(CastleSpace.s10)
    static let radiusXs = CGFloat(CastleRadius.xs)
    static let radiusSm = CGFloat(CastleRadius.sm)
    static let radiusMd = CGFloat(CastleRadius.md)
    static let radiusLg = CGFloat(CastleRadius.lg)
    static let radiusXl = CGFloat(CastleRadius.xl)
    static let target = CGFloat(CastleSize.target)
    static let controlSm = CGFloat(CastleSize.controlHSm)
    static let controlLg = CGFloat(CastleSize.controlHLg)
    static let fieldH = CGFloat(CastleSize.fieldH)
    static let iconMd = CGFloat(CastleSize.iconMd)
    static let iconXl = CGFloat(CastleSize.iconXl)
    static let fab = CGFloat(CastleSize.fab)
    static let hairline = CGFloat(CastleSize.hairline)
    static let focusRing = CGFloat(CastleSize.focusRing)
    static let durationInstant = CastleMotion.durationInstant / 1000
    static let durationFast = CastleMotion.durationFast / 1000
    static let durationNormal = CastleMotion.durationNormal / 1000
    static let durationSlow = CastleMotion.durationSlow / 1000
}

/// Composition sizes from the look references (`docs/design/looks/*.dc.html`, drawn at 390 × 844),
/// in one place so screens never carry raw numbers.
enum LookMetrics {
    // Shared
    static let screenPadding = CastleMetrics.space6
    static let eyebrow: CGFloat = 11
    static let chipHeight: CGFloat = 40
    static let pillHeight = CastleMetrics.controlSm
    static let markHeader: CGFloat = 30
    static let referenceWidth: CGFloat = 390
    static let referenceHeight: CGFloat = 844
    static let statusDot = CastleMetrics.space2

    // Cinema
    static let cinemaTitle: CGFloat = 40
    static let cinemaHeroRadius: CGFloat = 28
    static let cinemaHeroArt: CGFloat = 150
    static let cinemaHeroRing: CGFloat = 1.5
    static let cinemaCardRadius = CastleMetrics.radiusLg
    static let cinemaGlow: CGFloat = 520
    static let cinemaGlowBlur: CGFloat = 90
    static let cinemaGlowOpacity: Double = 0.22
    static let cinemaArtwork: CGFloat = 342
    static let cinemaArtworkRadius: CGFloat = 28
    static let cinemaPlay: CGFloat = 84
    static let cinemaTransport: CGFloat = 52
    static let cinemaNowTitle: CGFloat = 30
    static let cinemaBackdropBlur: CGFloat = 70
    static let cinemaScrubber: CGFloat = 6
    static let cinemaKnob: CGFloat = 16

    // Signal
    static let signalTitle: CGFloat = 34
    /// Ring radii at the reference width; scaled to the screen.
    static let signalRings: [CGFloat] = [90, 170, 260, 360]
    static let signalCenterY: CGFloat = 0.66
    static let signalNode: CGFloat = 52
    static let signalNodeSelected: CGFloat = 64
    static let signalPhone: CGFloat = 48
    static let signalCardRadius: CGFloat = 28
    static let signalDial: CGFloat = 320
    static let signalDialStroke: CGFloat = 6
    static let signalDialInset: CGFloat = 26
    static let signalKnob: CGFloat = 20
    static let signalPlay: CGFloat = 88
    static let signalSide: CGFloat = 56
    static let signalHalo: CGFloat = 12
    static let signalNowTitle: CGFloat = 28

    // Gallery
    static let galleryTitle: CGFloat = 64
    static let galleryRowTitle: CGFloat = 22
    static let galleryIndex: CGFloat = 28
    static let galleryBadge: CGFloat = 24
    static let galleryArtFraction: CGFloat = 0.5
    static let galleryNowTitle: CGFloat = 40
    static let galleryPlay: CGFloat = 76
    static let galleryScrubber: CGFloat = 2
    static let galleryTick: CGFloat = 16
}

// MARK: - Type

/// Type roles: a token plus the Dynamic Type text style it scales with.
enum CastleTextRole {
    case headlineDisplay, headlineLg, headlineMd, headlineSm, headlineXs, bodyLg, bodyMd, bodySm, bodyXs, labelLg, labelMd, labelSm, caption, mono

    var token: CastleTypeToken {
        switch self {
        case .headlineDisplay: CastleType.headlineDisplay
        case .headlineLg: CastleType.headlineLg
        case .headlineMd: CastleType.headlineMd
        case .headlineSm: CastleType.headlineSm
        case .headlineXs: CastleType.headlineXs
        case .bodyLg: CastleType.bodyLg
        case .bodyMd: CastleType.bodyMd
        case .bodySm: CastleType.bodySm
        case .bodyXs: CastleType.bodyXs
        case .labelLg: CastleType.labelLg
        case .labelMd: CastleType.labelMd
        case .labelSm: CastleType.labelSm
        case .caption: CastleType.captionMd
        case .mono: CastleType.monoSm
        }
    }

    var textStyle: Font.TextStyle {
        switch self {
        case .headlineDisplay, .headlineLg: .largeTitle
        case .headlineMd: .title
        case .headlineSm: .title2
        case .headlineXs: .headline
        case .bodyLg: .body
        case .bodyMd: .body
        case .bodySm: .subheadline
        case .bodyXs: .footnote
        case .labelLg: .body
        case .labelMd: .subheadline
        case .labelSm: .footnote
        case .caption: .caption
        case .mono: .caption2
        }
    }
}

extension Font.Weight {
    init(cssWeight: Int) {
        switch cssWeight {
        case ..<350: self = .light
        case ..<450: self = .regular
        case ..<550: self = .medium
        case ..<650: self = .semibold
        default: self = .bold
        }
    }
}

/// Applies a type role with Dynamic Type scaling (`@ScaledMetric` relative to the role's text style).
private struct CastleTextModifier: ViewModifier {
    let role: CastleTextRole
    @ScaledMetric private var size: CGFloat

    init(role: CastleTextRole) {
        self.role = role
        _size = ScaledMetric(wrappedValue: CGFloat(role.token.size), relativeTo: role.textStyle)
    }

    func body(content: Content) -> some View {
        let t = role.token
        content
            .font(.system(size: size, weight: Font.Weight(cssWeight: t.weight), design: t.mono ? .monospaced : .default))
            .tracking(CGFloat(t.trackingEm) * size)
            .lineSpacing(max(0, CGFloat(t.lineHeight - 1.2)) * size)
    }
}

/// A look's own size (display titles, the Now Playing title), still scaled with Dynamic Type.
private struct CastleFontModifier: ViewModifier {
    let weight: Font.Weight
    let trackingEm: CGFloat
    let mono: Bool
    let uppercase: Bool
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, weight: Font.Weight, trackingEm: CGFloat, mono: Bool, uppercase: Bool, relativeTo style: Font.TextStyle) {
        self.weight = weight
        self.trackingEm = trackingEm
        self.mono = mono
        self.uppercase = uppercase
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: weight, design: mono ? .monospaced : .default))
            .tracking(trackingEm * size)
            .textCase(uppercase ? .uppercase : nil)
    }
}

extension View {
    func castleText(_ role: CastleTextRole) -> some View { modifier(CastleTextModifier(role: role)) }

    /// Display type: a look's big titles (Cinema 40, Signal 34, Gallery 64), medium weight, tight tracking.
    func castleDisplay(_ size: CGFloat, tracking: CGFloat = -0.03) -> some View {
        modifier(CastleFontModifier(size: size, weight: .medium, trackingEm: tracking, mono: false, uppercase: false, relativeTo: .largeTitle))
    }

    /// Any size from the look references, relative to a text style.
    func castleFont(_ size: CGFloat, weight: Font.Weight = .regular, tracking: CGFloat = 0, mono: Bool = false,
                    relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(CastleFontModifier(size: size, weight: weight, trackingEm: tracking, mono: mono, uppercase: false, relativeTo: style))
    }

    /// The mono, upper-case, spaced eyebrow over titles ("NOW SHOWING · BEACH, JULY").
    func castleEyebrow(_ size: CGFloat = LookMetrics.eyebrow) -> some View {
        modifier(CastleFontModifier(size: size, weight: .medium, trackingEm: 0.08, mono: true, uppercase: true, relativeTo: .caption2))
    }

    /// Mono digits for clocks and indices.
    func castleMono(_ size: CGFloat = 12) -> some View {
        modifier(CastleFontModifier(size: size, weight: .medium, trackingEm: 0, mono: true, uppercase: false, relativeTo: .caption))
    }
}

// MARK: - Legacy roles

/// Fixed pink-primary colours that follow light and dark. Kept for code outside the themed tree;
/// screens use `@Environment(\.castleTheme)`.
enum CastleColor {
    private static func token(_ path: KeyPath<CastleColorScheme, CastleRGBA>) -> Color {
        Color(light: CastleColors.light[keyPath: path], dark: CastleColors.dark[keyPath: path])
    }

    static let primary = token(\.primary)
    static let onPrimary = token(\.onPrimary)
    static let background = token(\.background)
    static let surface = token(\.surface)
    static let onSurface = token(\.onSurface)
    static let onSurface2 = token(\.onSurface2)
    static let onSurface3 = token(\.onSurface3)
}
