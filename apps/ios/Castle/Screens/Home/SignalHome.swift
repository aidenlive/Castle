import SwiftUI
import CastleKit

/// Signal: the cast itself. TVs sit on rings spreading from the phone, nearer rings for the ones ready
/// to play; a bottom card for the selected TV with Cast (`B-home.dc.html`). At accessibility text sizes,
/// or with more TVs than the rings hold, the same TVs are listed instead.
struct SignalHome: View {
    let content: HomeContent
    let actions: HomeActions
    @Environment(\.castleTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = LookMetrics.signalTitle
    @State private var selectedID: String?

    private var selected: Receiver? {
        if let id = selectedID, let r = content.receivers.first(where: { $0.id == id }) { return r }
        return content.receivers.first { $0.id == content.activeID } ?? content.hero ?? content.receivers.first
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let scale = max(0.7, min(size.width / LookMetrics.referenceWidth, 1.4))
            let center = CGPoint(x: size.width / 2, y: size.height * LookMetrics.signalCenterY)
            let top = CastleMetrics.target + CastleMetrics.space7 + titleSize * 2.4 + CastleMetrics.space4 + CastleMetrics.target + LookMetrics.signalNodeSelected / 2
            let bottom = size.height - 150 - CGFloat(content.notices.count) * 96
            let placement = SignalPlacement.place(content.receivers, activeID: content.activeID, size: size, center: center,
                                                  scale: scale, top: top, bottom: bottom)
            let radial = !typeSize.isAccessibilitySize && placement.overflow.isEmpty
            ZStack {
                theme.background.ignoresSafeArea()
                SignalRings(center: center, scale: scale, searching: content.searching)
                if radial {
                    if let sel = selected, let point = placement.points[sel.id] {
                        SignalBeam(from: center, to: point).id(sel.id).transition(.opacity)
                    }
                    ForEach(Array(content.receivers.enumerated()), id: \.element.id) { index, receiver in
                        if let point = placement.points[receiver.id] {
                            node(receiver).position(point).staggeredReveal(index)
                        }
                    }
                    SignalPhone().position(center)
                }
                VStack(alignment: .leading, spacing: 0) {
                    HomeHeader(items: [.add, .settings], actions: actions)
                    title.padding(.top, CastleMetrics.space6 + CastleMetrics.space1)
                    chips.padding(.top, CastleMetrics.space4)
                    if !radial { list.padding(.top, CastleMetrics.space5) }
                    Spacer(minLength: CastleMetrics.space4)
                    HomeNotices(notices: content.notices, actions: actions)
                        .padding(.bottom, CastleMetrics.space3)
                    card
                }
                .padding(.horizontal, LookMetrics.screenPadding)
                .padding(.top, CastleMetrics.space3)
                .padding(.bottom, CastleMetrics.space3)
            }
        }
    }

    private var title: some View {
        Group {
            if content.isEmpty {
                Text(content.searching ? String(localized: "Listening for\nscreens…") : String(localized: "Nothing around\nyou yet"))
            } else {
                Text("^[\(content.receivers.count) screen](inflect: true)\naround you")
            }
        }
        .castleDisplay(LookMetrics.signalTitle, tracking: -0.025)
        .foregroundStyle(theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
    }

    private var chips: some View {
        HStack(spacing: CastleMetrics.space2) {
            AirPlayButton(isPreview: content.isPreview)
                .overlay(Circle().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline))
            if content.airPlayActive {
                Button(String(localized: "Play on \(content.airPlayName ?? String(localized: "AirPlay"))"), action: { actions.chooseAirPlay() })
                    .buttonStyle(CastleChipStyle(selected: true))
            }
            Button { actions.findVideo() } label: {
                Label("Find video", systemImage: "safari")
            }
            .buttonStyle(.castleChip)
            Spacer(minLength: 0)
        }
    }

    // MARK: Nodes

    private func node(_ receiver: Receiver) -> some View {
        let isSelected = receiver.id == selected?.id
        return SignalNode(receiver: receiver, isSelected: isSelected, isActive: receiver.id == content.activeID) {
            tap(receiver)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeCopy.accessibilityLabel(receiver, content: content))
        .accessibilityHint(isSelected ? String(localized: "Double-tap to cast") : String(localized: "Double-tap to choose"))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
        .accessibilityAction(named: Text("Cast")) { actions.select(receiver) }
    }

    private func tap(_ receiver: Receiver) {
        if receiver.id == selected?.id {
            actions.select(receiver)
        } else {
            withAnimation(.castle(reduceMotion)) { selectedID = receiver.id }
        }
    }

    /// The same TVs as rows, for large text and crowded networks.
    private var list: some View {
        ScrollView {
            VStack(spacing: CastleMetrics.space2) {
                ForEach(Array(content.receivers.enumerated()), id: \.element.id) { index, receiver in
                    let isSelected = receiver.id == selected?.id
                    Button { tap(receiver) } label: {
                        HStack(spacing: CastleMetrics.space3) {
                            ReceiverGlyph(kind: receiver.kind, endpointProtocol: receiver.bestEndpoint?.endpointProtocol ?? .dlna)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(receiver.name).castleText(.labelLg).foregroundStyle(theme.text)
                                Text(receiver.detailLine).castleText(.bodyXs).foregroundStyle(theme.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(CastleMetrics.space3)
                        .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusLg, style: .continuous)
                            .strokeBorder(isSelected ? theme.primary : theme.hairline, lineWidth: isSelected ? CastleMetrics.focusRing : CastleMetrics.hairline))
                        .contentShape(RoundedRectangle(cornerRadius: CastleMetrics.radiusLg, style: .continuous))
                    }
                    .buttonStyle(.castleCard)
                    .staggeredReveal(index)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(HomeCopy.accessibilityLabel(receiver, content: content))
                    .accessibilityAddTraits(isSelected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
                    .accessibilityAction(named: Text("Cast")) { actions.select(receiver) }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Bottom card

    @ViewBuilder
    private var card: some View {
        if let receiver = selected {
            HStack(spacing: CastleMetrics.space3 + 2) {
                VStack(alignment: .leading, spacing: CastleMetrics.space1) {
                    Text(eyebrow(receiver)).castleEyebrow().foregroundStyle(theme.inverseText.opacity(0.68)).lineLimit(2)
                    Text(receiver.name)
                        .castleFont(20, weight: .medium, tracking: -0.015, relativeTo: .title3)
                        .foregroundStyle(theme.inverseText)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button(castTitle(receiver)) { actions.select(receiver) }
                    .buttonStyle(.castle(.onInverse, size: .large, fullWidth: false))
            }
            .padding(CastleMetrics.space5)
            .background(theme.inverseSurface, in: RoundedRectangle(cornerRadius: LookMetrics.signalCardRadius, style: .continuous))
            .padding(.horizontal, -CastleMetrics.space2)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                if content.searching {
                    HStack(spacing: CastleMetrics.space3) {
                        ProgressView().tint(theme.inverseText)
                        Text("Listening on your Wi-Fi for TVs and speakers…")
                            .castleText(.bodySm).foregroundStyle(theme.inverseText)
                    }
                } else {
                    Text("Nothing answered").castleText(.headlineXs).foregroundStyle(theme.inverseText)
                    ForEach(Array(HomeCopy.causes(localNetworkDenied: content.localNetworkDenied).enumerated()), id: \.offset) { i, cause in
                        HStack(alignment: .firstTextBaseline, spacing: CastleMetrics.space2) {
                            Text(String(format: "%02d", i + 1)).castleMono(11).foregroundStyle(theme.inverseText.opacity(0.6))
                            Text(cause).castleText(.bodyXs).foregroundStyle(theme.inverseText.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: CastleMetrics.space2) {
                        Button("Add by address") { actions.addByAddress() }.buttonStyle(.castle(.onInverse, size: .medium))
                        Button("Try again") { actions.retry() }.buttonStyle(.castle(.onInverse, size: .medium))
                    }
                }
            }
            .padding(CastleMetrics.space5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.inverseSurface, in: RoundedRectangle(cornerRadius: LookMetrics.signalCardRadius, style: .continuous))
            .padding(.horizontal, -CastleMetrics.space2)
        }
    }

    private func eyebrow(_ r: Receiver) -> String {
        let p = r.bestEndpoint?.endpointProtocol
        var parts = [r.kind.word]
        if let p { parts.append(p.displayName) }
        if r.id == content.activeID { parts.append(String(localized: "live")) }
        else if r.bestEndpoint?.pairing == .paired { parts.append(String(localized: "paired")) }
        else if let s = r.shortState { parts.append(s) }
        return parts.joined(separator: " · ")
    }

    private func castTitle(_ r: Receiver) -> String {
        if r.id == content.activeID { return String(localized: "Open") }
        if r.isReady { return String(localized: "Cast") }
        return r.bestEndpoint?.endpointProtocol == .ecp ? String(localized: "Connect") : String(localized: "Pair")
    }
}

/// Where each TV goes: ring by readiness, spread evenly over the arc that is on screen.
enum SignalPlacement {
    struct Result {
        var points: [String: CGPoint] = [:]
        var overflow: [String] = []
    }

    /// 0 = the TV playing or a paired Castle TV; 1 = ready; 2 = needs pairing; 3 = needs the channel, asleep.
    static func tier(_ r: Receiver, activeID: String?) -> Int {
        if r.id == activeID { return 0 }
        guard let best = r.bestEndpoint else { return 3 }
        if r.isReady { return best.endpointProtocol == .crp ? 0 : 1 }
        return best.endpointProtocol == .ecp ? 3 : 2
    }

    static func place(_ receivers: [Receiver], activeID: String?, size: CGSize, center: CGPoint, scale: CGFloat,
                      top: CGFloat, bottom: CGFloat) -> Result {
        let radii = LookMetrics.signalRings.map { $0 * scale }
        let margin = LookMetrics.signalNode
        let spacing = LookMetrics.signalNode * 2.2
        let step = 2.0
        let free: [[Double]] = radii.map { r in
            stride(from: 184.0, through: 356.0, by: step).filter { deg in
                let a = deg * .pi / 180
                let x = center.x + r * CGFloat(cos(a)), y = center.y + r * CGFloat(sin(a))
                return x >= margin && x <= size.width - margin && y >= top && y <= bottom
            }
        }
        let capacity: [Int] = zip(radii, free).map { r, angles in
            angles.isEmpty ? 0 : max(1, Int(Double(angles.count) * step * .pi / 180 * Double(r) / Double(spacing)))
        }
        var buckets: [[Receiver]] = Array(repeating: [], count: radii.count)
        var result = Result()
        let sorted = receivers.sorted { (tier($0, activeID: activeID), $0.name) < (tier($1, activeID: activeID), $1.name) }
        for r in sorted {
            var ring = tier(r, activeID: activeID)
            while ring < radii.count && buckets[ring].count >= capacity[ring] { ring += 1 }
            if ring < radii.count { buckets[ring].append(r) } else { result.overflow.append(r.id) }
        }
        let offsets = [0.5, 0.3, 0.7, 0.42]
        for (i, bucket) in buckets.enumerated() where !bucket.isEmpty {
            let angles = free[i]
            let n = bucket.count
            for (k, r) in bucket.enumerated() {
                let position = n == 1 ? offsets[i % offsets.count] : (Double(k) + 0.5) / Double(n)
                let index = min(angles.count - 1, max(0, Int(position * Double(angles.count))))
                let a = angles[index] * .pi / 180
                result.points[r.id] = CGPoint(x: center.x + radii[i] * CGFloat(cos(a)), y: center.y + radii[i] * CGFloat(sin(a)))
            }
        }
        return result
    }
}

/// Concentric rings from the phone, fading outward, with a ripple while looking.
struct SignalRings: View {
    let center: CGPoint
    let scale: CGFloat
    let searching: Bool
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ripple = false

    private static let opacities: [Double] = [0.55, 0.32, 0.18, 0.09]

    var body: some View {
        ZStack {
            ForEach(Array(LookMetrics.signalRings.enumerated()), id: \.offset) { i, r in
                Circle()
                    .stroke(theme.primary.opacity(Self.opacities[i] * (theme.increasedContrast ? 1.6 : 1)), lineWidth: 1.5)
                    .frame(width: r * scale * 2, height: r * scale * 2)
                    .position(center)
            }
            if !reduceMotion {
                let d = (LookMetrics.signalRings.last ?? 360) * scale * 2
                Circle()
                    .stroke(theme.primary, lineWidth: searching ? 2 : 1.5)
                    .frame(width: d, height: d)
                    .scaleEffect(ripple ? 1 : 0.08)
                    .opacity(ripple ? 0 : (searching ? 0.7 : 0.35))
                    .position(center)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 3.2).repeatForever(autoreverses: false)) { ripple = true }
        }
    }
}

/// The dotted line from the phone to the selected TV; the dots travel outward.
struct SignalBeam: View {
    let from: CGPoint
    let to: CGPoint
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        BeamDots(from: from, to: to, phase: phase)
            .fill(theme.primary)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { phase = BeamDots.spacing }
            }
    }
}

/// Dots every 8 pt along a line, shifted by `phase` (animatable, so they travel).
struct BeamDots: Shape {
    static let spacing: CGFloat = 8
    var from: CGPoint
    var to: CGPoint
    var phase: CGFloat

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let dx = to.x - from.x, dy = to.y - from.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return path }
        let dot: CGFloat = 2.5
        // Start clear of the phone.
        var d = LookMetrics.signalPhone / 2 + phase.truncatingRemainder(dividingBy: Self.spacing)
        while d < length - LookMetrics.signalNodeSelected / 2 {
            let t = d / length
            path.addEllipse(in: CGRect(x: from.x + dx * t - dot / 2, y: from.y + dy * t - dot / 2, width: dot, height: dot))
            d += Self.spacing
        }
        return path
    }
}

/// The phone at the centre of the rings.
struct SignalPhone: View {
    @Environment(\.castleTheme) private var theme

    var body: some View {
        Image(systemName: "iphone")
            .font(.system(size: CastleMetrics.iconMd, weight: .medium))
            .foregroundStyle(theme.background)
            .frame(width: LookMetrics.signalPhone, height: LookMetrics.signalPhone)
            .background(theme.text, in: Circle())
            .accessibilityHidden(true)
    }
}

/// One TV on a ring: lit in the primary when selected, a dashed outline when it needs waking or pairing.
struct SignalNode: View {
    let receiver: Receiver
    let isSelected: Bool
    let isActive: Bool
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme

    var body: some View {
        let p = receiver.bestEndpoint?.endpointProtocol ?? .dlna
        let side = isSelected ? LookMetrics.signalNodeSelected : LookMetrics.signalNode
        Button { action() } label: {
            ZStack {
                if isSelected {
                    Circle().fill(theme.primary)
                        .shadow(color: theme.primary.opacity(theme.reduceTransparency ? 0 : 0.9), radius: 20)
                    Circle().stroke(theme.primary.opacity(0.18), lineWidth: 10).padding(-5)
                } else if receiver.isDormant {
                    Circle().strokeBorder(theme.text.opacity(0.4), style: StrokeStyle(lineWidth: CastleMetrics.hairline, dash: [4, 3]))
                } else {
                    Circle().fill(theme.surface2)
                    Circle().strokeBorder(theme.hairline, lineWidth: CastleMetrics.hairline)
                }
                Image(systemName: receiver.kind.symbol)
                    .font(.system(size: side * 0.42, weight: .medium))
                    .foregroundStyle(isSelected ? theme.onPrimary : (receiver.isDormant ? theme.text : theme.category(p).fg))
                if isActive && !isSelected {
                    StatusDot(color: theme.success, pulsing: true)
                        .offset(x: side * 0.36, y: -side * 0.36)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .overlay(alignment: .top) {
                Text(receiver.isDormant ? "\(receiver.name) · \(receiver.shortState ?? String(localized: "asleep"))" : receiver.name)
                    .castleFont(isSelected ? 15 : 14, weight: isSelected ? .medium : .regular, relativeTo: .subheadline)
                    .foregroundStyle(isSelected ? theme.text : theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: 128)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: side + CastleMetrics.space2)
            }
            .opacity(receiver.isDormant && !isSelected ? 0.6 : 1)
        }
        .buttonStyle(.castleCard)
        .zoomSource(NowPlayingTransition.receiverID(receiver.id))
    }
}
