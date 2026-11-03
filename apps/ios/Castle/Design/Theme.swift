import SwiftUI
import UIKit
import CastleKit

// SwiftUI mapping of the generated, platform-neutral tokens (CastleTokens.swift; ADR 0008).
// Colours are dynamic (light/dark follow the trait collection); type scales with Dynamic Type
// relative to a text style. Components use these, never raw values (AGENTS.md).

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
}

enum CastleColor {
    private static func token(_ path: KeyPath<CastleColorScheme, CastleRGBA>) -> Color {
        Color(light: CastleColors.light[keyPath: path], dark: CastleColors.dark[keyPath: path])
    }

    static let primary = token(\.primary)
    static let onPrimary = token(\.onPrimary)
    static let background = token(\.background)
    static let surface = token(\.surface)
    static let surface2 = token(\.surface2)
    static let surface3 = token(\.surface3)
    static let onSurface = token(\.onSurface)
    static let onSurface2 = token(\.onSurface2)
    static let onSurface3 = token(\.onSurface3)
    static let outline = token(\.outline)
    static let outlineStrong = token(\.outlineStrong)
    static let focusField = token(\.focusField)
    static let error = token(\.error)
    static let success = token(\.success)
    static let warning = token(\.warning)
    static let info = token(\.info)
    static let errorSurface = token(\.errorSurface)
    static let warningSurface = token(\.warningSurface)
    static let infoSurface = token(\.infoSurface)
    static let successSurface = token(\.successSurface)

    /// Receiver-kind category colours (roku violet, cast teal, airplay sky, dlna orange).
    static func category(_ p: EndpointProtocol) -> (fg: Color, bg: Color) {
        switch p {
        case .crp, .ecp: (token(\.catRoku), token(\.catRokuSurface))
        case .cast: (token(\.catCast), token(\.catCastSurface))
        case .airplay: (token(\.catAirplay), token(\.catAirplaySurface))
        case .dlna: (token(\.catDlna), token(\.catDlnaSurface))
        }
    }
}

enum CastleMetrics {
    static let space1 = CGFloat(CastleSpace.s1)
    static let space2 = CGFloat(CastleSpace.s2)
    static let space3 = CGFloat(CastleSpace.s3)
    static let space4 = CGFloat(CastleSpace.s4)
    static let space5 = CGFloat(CastleSpace.s5)
    static let space6 = CGFloat(CastleSpace.s6)
    static let space7 = CGFloat(CastleSpace.s7)
    static let space8 = CGFloat(CastleSpace.s8)
    static let radiusSm = CGFloat(CastleRadius.sm)
    static let radiusMd = CGFloat(CastleRadius.md)
    static let radiusLg = CGFloat(CastleRadius.lg)
    static let target = CGFloat(CastleSize.target)
    static let controlLg = CGFloat(CastleSize.controlHLg)
    static let fieldH = CGFloat(CastleSize.fieldH)
    static let iconXl = CGFloat(CastleSize.iconXl)
    static let fab = CGFloat(CastleSize.fab)
    static let focusRing = CGFloat(CastleSize.focusRing)
    static let durationFast = CastleMotion.durationFast / 1000
    static let durationNormal = CastleMotion.durationNormal / 1000
}

/// Type roles: a token plus the Dynamic Type text style it scales with.
enum CastleTextRole {
    case headlineMd, headlineSm, headlineXs, bodyLg, bodyMd, bodySm, bodyXs, labelLg, labelMd, labelSm, caption, mono

    var token: CastleTypeToken {
        switch self {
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

extension View {
    func castleText(_ role: CastleTextRole) -> some View { modifier(CastleTextModifier(role: role)) }
}

// MARK: - Chrome material

extension View {
    /// Liquid Glass on iOS 26 for chrome (bars, the mini player); a system material before it.
    /// Content surfaces never use this.
    @ViewBuilder
    func castleChrome<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
        #else
        self.background(.regularMaterial, in: shape)
        #endif
    }
}

// MARK: - Buttons

/// The brand-filled primary button: cobalt, full width, 52 pt.
struct CastlePrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .castleText(.labelLg)
            .frame(maxWidth: .infinity, minHeight: CastleMetrics.controlLg)
            .padding(.horizontal, CastleMetrics.space4)
            .foregroundStyle(CastleColor.onPrimary)
            .background(CastleColor.primary.opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4),
                        in: RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
    }
}

struct CastleSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .castleText(.labelLg)
            .frame(maxWidth: .infinity, minHeight: CastleMetrics.controlLg)
            .padding(.horizontal, CastleMetrics.space4)
            .foregroundStyle(CastleColor.primary)
            .background(CastleColor.surface3.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
    }
}

extension ButtonStyle where Self == CastlePrimaryButtonStyle {
    static var castlePrimary: CastlePrimaryButtonStyle { CastlePrimaryButtonStyle() }
}

extension ButtonStyle where Self == CastleSecondaryButtonStyle {
    static var castleSecondary: CastleSecondaryButtonStyle { CastleSecondaryButtonStyle() }
}
