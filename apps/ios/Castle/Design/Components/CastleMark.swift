import SwiftUI

/// The Castle mark from `packages/design/brand` (32 × 32 grid): a castle-wall screen with three merlons
/// and a cast signal, the signal cut out so it reads on any background (`mark-knockout.svg`).
struct CastleMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 32
        let ox = rect.midX - 16 * unit
        let oy = rect.midY - 16 * unit
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * unit, y: oy + y * unit) }

        // body: M3 5h6v4h4V5h6v4h4V5h6v20a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z
        var body = Path()
        body.move(to: p(3, 5))
        body.addLine(to: p(9, 5))
        body.addLine(to: p(9, 9))
        body.addLine(to: p(13, 9))
        body.addLine(to: p(13, 5))
        body.addLine(to: p(19, 5))
        body.addLine(to: p(19, 9))
        body.addLine(to: p(23, 9))
        body.addLine(to: p(23, 5))
        body.addLine(to: p(29, 5))
        body.addLine(to: p(29, 25))
        body.addArc(tangent1End: p(29, 27), tangent2End: p(27, 27), radius: 2 * unit)
        body.addLine(to: p(5, 27))
        body.addArc(tangent1End: p(3, 27), tangent2End: p(3, 25), radius: 2 * unit)
        body.closeSubpath()

        // signal: dot (9.5, 21.5) r 1.7; arcs M9.5 16.5a5 5 0 0 1 5 5 and M9.5 11.5a10 10 0 0 1 10 10, stroke 2.3, round caps
        var arcs = Path()
        arcs.move(to: p(9.5, 16.5))
        arcs.addArc(center: p(9.5, 21.5), radius: 5 * unit, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        arcs.move(to: p(9.5, 11.5))
        arcs.addArc(center: p(9.5, 21.5), radius: 10 * unit, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        var signal = arcs.strokedPath(StrokeStyle(lineWidth: 2.3 * unit, lineCap: .round))
        signal.addEllipse(in: CGRect(x: ox + (9.5 - 1.7) * unit, y: oy + (21.5 - 1.7) * unit, width: 3.4 * unit, height: 3.4 * unit))

        return body.subtracting(signal)
    }
}

/// The mark in the person's primary (README: the in-app mark follows the chosen primary).
struct CastleMark: View {
    var size: CGFloat = LookMetrics.markHeader
    @Environment(\.castleTheme) private var theme

    var body: some View {
        CastleMarkShape()
            .fill(theme.primary)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Mark and word, as in every look's header.
struct CastleWordmark: View {
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(spacing: CastleMetrics.space2 + 2) {
            CastleMark(size: theme.look == .gallery ? LookMetrics.markHeader - 2 : LookMetrics.markHeader)
            Text(verbatim: "Castle")
                .castleFont(theme.look == .gallery ? 17 : 18, weight: .medium, tracking: -0.01, relativeTo: .headline)
                .foregroundStyle(theme.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Castle"))
        .accessibilityAddTraits(.isHeader)
    }
}
