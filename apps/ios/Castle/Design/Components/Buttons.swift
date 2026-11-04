import SwiftUI
import CastleKit

// Buttons for every look. Shapes come from the references: pills everywhere; what changes per look is
// the fill (Cinema: lit and translucent, Signal: outlined, Gallery: paper and hairline).

enum CastleButtonKind {
    /// The one primary action: primary fill, on-primary text.
    case primary
    /// The second action: translucent (Cinema), outlined (Signal), paper with a strong hairline (Gallery).
    case secondary
    /// Text only, at least 44 pt tall: Gallery's word controls, "Discard", "Choose something else".
    case quiet
    /// On an inverse surface (Signal's light bottom card): the page colour as fill.
    case onInverse
    /// Destructive: error text on the secondary shape.
    case destructive
}

enum CastleButtonSize {
    case large, medium, small

    var height: CGFloat {
        switch self {
        case .large: CastleMetrics.controlLg
        case .medium: CastleMetrics.target
        case .small: CastleMetrics.controlSm
        }
    }
}

struct CastleButtonStyle: ButtonStyle {
    var kind: CastleButtonKind = .primary
    var size: CastleButtonSize = .large
    var fullWidth = true

    @Environment(\.castleTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .castleText(size == .small ? .labelMd : .labelLg)
            .multilineTextAlignment(.center)
            .padding(.horizontal, kind == .quiet ? CastleMetrics.space1 : (size == .small ? CastleMetrics.space4 : CastleMetrics.space5))
            .padding(.vertical, CastleMetrics.space1)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: max(size.height, kind == .quiet ? CastleMetrics.target : 0))
            .foregroundStyle(foreground)
            .background { fill(pressed: configuration.isPressed) }
            .overlay { border }
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: theme.onPrimary
        case .secondary: theme.text
        case .quiet: theme.look == .gallery ? theme.textSecondary : theme.text
        case .onInverse: theme.text
        case .destructive: theme.errorText
        }
    }

    @ViewBuilder
    private func fill(pressed: Bool) -> some View {
        switch kind {
        case .primary:
            Capsule().fill(pressed ? theme.primaryHover : theme.primary)
        case .secondary, .destructive:
            switch theme.look {
            case .cinema: Capsule().fill(pressed ? theme.scrimStrong : theme.scrim)
            case .signal: Capsule().fill(pressed ? theme.scrim : Color.clear)
            case .gallery: Capsule().fill(pressed ? theme.surface2 : theme.surface)
            }
        case .quiet:
            Capsule().fill(pressed ? theme.scrim : Color.clear)
        case .onInverse:
            Capsule().fill(theme.background.opacity(pressed ? 0.85 : 1))
        }
    }

    @ViewBuilder
    private var border: some View {
        switch (kind, theme.look) {
        case (.secondary, .signal), (.destructive, .signal):
            Capsule().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline)
        case (.secondary, .gallery), (.destructive, .gallery):
            Capsule().strokeBorder(theme.borderStrong, lineWidth: CastleMetrics.hairline)
        case (.primary, _) where theme.increasedContrast:
            Capsule().strokeBorder(theme.text.opacity(0.6), lineWidth: CastleMetrics.hairline)
        default:
            EmptyView()
        }
    }
}

extension ButtonStyle where Self == CastleButtonStyle {
    static var castlePrimary: CastleButtonStyle { CastleButtonStyle(kind: .primary) }
    static var castleSecondary: CastleButtonStyle { CastleButtonStyle(kind: .secondary) }
    static var castleQuiet: CastleButtonStyle { CastleButtonStyle(kind: .quiet, size: .medium, fullWidth: false) }
    static func castle(_ kind: CastleButtonKind, size: CastleButtonSize = .large, fullWidth: Bool = true) -> CastleButtonStyle {
        CastleButtonStyle(kind: kind, size: size, fullWidth: fullWidth)
    }
}

// MARK: - Icon buttons

/// Where an icon button sits: on the page, or over artwork and content (then it is glass chrome).
enum IconButtonPlacement { case page, overContent }

/// A 44 pt (at least) round icon button: translucent in Cinema, a hairline ring in Signal, paper in Gallery.
struct CastleIconButtonStyle: ButtonStyle {
    var placement: IconButtonPlacement = .page
    @Environment(\.castleTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = CastleMetrics.target

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: CastleMetrics.iconMd * side / CastleMetrics.target, weight: theme.look == .gallery ? .regular : .medium))
            .foregroundStyle(theme.text)
            .frame(width: max(side, CastleMetrics.target), height: max(side, CastleMetrics.target))
            .background { background(pressed: configuration.isPressed) }
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }

    @ViewBuilder
    private func background(pressed: Bool) -> some View {
        switch (theme.look, placement) {
        case (_, .overContent):
            Circle().fill(Color.clear).castleGlass(in: Circle())
                .overlay(Circle().fill(pressed ? theme.scrimStrong : Color.clear))
        case (.cinema, .page):
            Circle().fill(pressed ? theme.scrimStrong : theme.scrim)
        case (.signal, .page):
            Circle().fill(pressed ? theme.scrim : Color.clear)
                .overlay(Circle().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
        case (.gallery, .page):
            Circle().fill(pressed ? theme.surface2 : theme.surface)
                .overlay(Circle().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
        }
    }
}

/// An icon button with a spoken label.
struct IconButton: View {
    let systemName: String
    let label: String
    var placement: IconButtonPlacement = .page
    let action: @MainActor () -> Void

    var body: some View {
        Button { action() } label: {
            Label(label, systemImage: systemName)
        }
        .buttonStyle(CastleIconButtonStyle(placement: placement))
        .accessibilityLabel(label)
    }
}

// MARK: - Chips

/// 40 pt chips under the transport: glass in Cinema, outlined in Signal, words in Gallery.
struct CastleChipStyle: ButtonStyle {
    var selected = false
    @Environment(\.castleTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .castleText(theme.look == .gallery ? .bodySm : .labelMd)
            .foregroundStyle(selected ? theme.primaryText : (theme.look == .gallery ? theme.textSecondary : theme.text))
            .padding(.horizontal, theme.look == .gallery ? CastleMetrics.space1 : CastleMetrics.space4)
            .frame(minHeight: theme.look == .gallery ? CastleMetrics.target : LookMetrics.chipHeight)
            .background { background(pressed: configuration.isPressed) }
            .contentShape(Capsule())
            .frame(minHeight: CastleMetrics.target)
            .opacity(isEnabled ? 1 : 0.4)
    }

    @ViewBuilder
    private func background(pressed: Bool) -> some View {
        switch theme.look {
        case .cinema:
            Capsule().fill(Color.clear).castleGlass(in: Capsule())
                .overlay(Capsule().fill(pressed ? theme.scrimStrong : Color.clear))
        case .signal:
            Capsule().fill(pressed ? theme.scrim : Color.clear)
                .overlay(Capsule().strokeBorder(selected ? theme.primary : theme.hairline, lineWidth: CastleMetrics.hairline))
        case .gallery:
            Capsule().fill(pressed ? theme.scrim : Color.clear)
        }
    }
}

extension ButtonStyle where Self == CastleChipStyle {
    static var castleChip: CastleChipStyle { CastleChipStyle() }
}

// MARK: - Cards as buttons

/// A whole card that is one button: presses in slightly, no tint.
struct CastleCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == CastleCardButtonStyle {
    static var castleCard: CastleCardButtonStyle { CastleCardButtonStyle() }
}
