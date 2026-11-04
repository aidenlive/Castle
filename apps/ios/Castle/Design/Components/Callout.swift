import SwiftUI

/// Offline, permission, hand-off and error states, in the look: a lit card with a toned badge (Cinema),
/// an outline with a live dot (Signal), a ruled band (Gallery).
struct Callout: View {
    typealias Tone = CalloutTone
    let tone: Tone
    let symbol: String
    let title: String
    let message: String?
    var actionTitle: String?
    var action: (@MainActor () -> Void)?

    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var badge: CGFloat = 36

    var body: some View {
        let t = theme.tone(tone)
        HStack(alignment: .top, spacing: CastleMetrics.space3) {
            leading(t)
            VStack(alignment: .leading, spacing: CastleMetrics.space1) {
                Text(title).castleText(.labelLg).foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let message {
                    Text(message).castleText(.bodySm).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let actionTitle, let action {
                    Button(actionTitle) { action() }
                        .buttonStyle(.castle(theme.look == .gallery ? .quiet : .secondary, size: .small, fullWidth: false))
                        .padding(.top, CastleMetrics.space1)
                }
            }
            Spacer(minLength: 0)
        }
        .modifier(CalloutSurface(tone: tone))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func leading(_ t: (fg: Color, text: Color, bg: Color)) -> some View {
        switch theme.look {
        case .cinema:
            Image(systemName: symbol)
                .font(.system(size: badge * 0.44, weight: .medium))
                .foregroundStyle(t.text)
                .frame(width: badge, height: badge)
                .background(t.bg, in: Circle())
                .accessibilityHidden(true)
        case .signal:
            StatusDot(color: t.fg, pulsing: tone != .info)
                .frame(width: CastleMetrics.space4, height: badge * 0.6)
        case .gallery:
            Image(systemName: symbol)
                .font(.system(size: badge * 0.5))
                .foregroundStyle(t.text)
                .frame(width: badge * 0.6, alignment: .leading)
                .accessibilityHidden(true)
        }
    }
}

private struct CalloutSurface: ViewModifier {
    let tone: CalloutTone
    @Environment(\.castleTheme) private var theme

    func body(content: Content) -> some View {
        switch theme.look {
        case .cinema:
            content
                .padding(CastleMetrics.space4)
                .castleCard(radius: CastleMetrics.radiusLg - CastleMetrics.space1)
        case .signal:
            content
                .padding(CastleMetrics.space4)
                .background(theme.background.opacity(0.94), in: RoundedRectangle(cornerRadius: CastleMetrics.radiusLg - CastleMetrics.space1, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusLg - CastleMetrics.space1, style: .continuous)
                    .strokeBorder(theme.tone(tone).fg.opacity(theme.increasedContrast ? 0.9 : 0.5), lineWidth: CastleMetrics.hairline))
        case .gallery:
            content
                .padding(.vertical, CastleMetrics.space4)
                .overlay(alignment: .top) { Rectangle().fill(theme.tone(tone).fg).frame(height: CastleMetrics.focusRing) }
                .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
        }
    }
}
