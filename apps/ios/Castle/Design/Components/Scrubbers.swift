import SwiftUI
import CastleKit

// Seek controls: a bar (Cinema), a hairline with a tick (Gallery), a ring around the artwork (Signal).
// Each is one adjustable accessibility element with spoken time; dragging gives selection haptics.

/// Position and duration now, interpolated between status updates, or the scrub position while dragging.
struct PlaybackTime: Equatable {
    let position: Int
    let duration: Int
    let live: Bool

    var hasTimeline: Bool { !live && duration > 0 }
    var fraction: Double { hasTimeline ? min(1, max(0, Double(position) / Double(duration))) : 0 }
    var remaining: Int { max(0, duration - position) }

    @MainActor
    init(session: CastSession, at date: Date, scrubbingMs: Double?) {
        live = session.currentItem?.isLive == true || session.status?.live == true
        duration = session.status?.durationMs ?? session.currentItem?.durationMs ?? 0
        position = scrubbingMs.map { Int($0) } ?? session.position(at: date)
    }

    var spokenValue: String {
        String(localized: "\(TimeText.spoken(position)) of \(TimeText.spoken(duration))")
    }
}

/// Live position for a session, refreshed twice a second.
struct PlaybackTimeline<Content: View>: View {
    let session: CastSession
    var scrubbingMs: Double?
    @ViewBuilder let content: (PlaybackTime) -> Content

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            content(PlaybackTime(session: session, at: context.date, scrubbingMs: scrubbingMs))
        }
    }
}

// MARK: - Linear

/// The bar (Cinema, Signal fallback) or the hairline with a tick (Gallery).
struct LinearScrubber: View {
    let fraction: Double
    let buffering: Bool
    let enabled: Bool
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void

    @Environment(\.castleTheme) private var theme
    @State private var dragging: Double?
    @State private var tick = 0
    @ScaledMetric(relativeTo: .body) private var knob: CGFloat = LookMetrics.cinemaKnob

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let f = min(1, max(0, dragging ?? fraction))
            ZStack(alignment: .leading) {
                if theme.look == .gallery {
                    Rectangle().fill(theme.hairline).frame(height: LookMetrics.galleryScrubber)
                    Rectangle().fill(theme.text).frame(width: width * f, height: LookMetrics.galleryScrubber)
                    Rectangle().fill(theme.text)
                        .frame(width: LookMetrics.galleryScrubber, height: LookMetrics.galleryTick * (dragging == nil ? 1 : 1.5))
                        .offset(x: width * f - LookMetrics.galleryScrubber / 2)
                    if buffering {
                        ProgressView().controlSize(.mini).tint(theme.text)
                            .offset(x: min(width - knob, max(0, width * f + CastleMetrics.space2)), y: -CastleMetrics.space4)
                    }
                } else {
                    let fill = theme.look == .signal ? theme.primary : theme.text
                    Capsule().fill(theme.text.opacity(0.16)).frame(height: LookMetrics.cinemaScrubber)
                    Capsule().fill(fill).frame(width: max(LookMetrics.cinemaScrubber, width * f), height: LookMetrics.cinemaScrubber)
                    ZStack {
                        Circle().fill(theme.text.opacity(0.15)).frame(width: knob + 12, height: knob + 12)
                        Circle().fill(theme.text).frame(width: knob, height: knob)
                        if buffering { ProgressView().controlSize(.mini).tint(theme.background) }
                    }
                    .scaleEffect(dragging == nil ? 1 : 1.25)
                    .offset(x: width * f - (knob + 12) / 2)
                }
            }
            .frame(height: CastleMetrics.target)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let nf = min(1, max(0, v.location.x / width))
                        update(nf)
                        onScrub(nf)
                    }
                    .onEnded { v in
                        let nf = min(1, max(0, v.location.x / width))
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragging = nil }
                        onCommit(nf)
                    },
                including: enabled ? .all : .none)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: dragging == nil)
        }
        .frame(height: CastleMetrics.target)
        .sensoryFeedback(.selection, trigger: tick)
    }

    private func update(_ nf: Double) {
        dragging = nf
        let step = Int(nf * 40)
        if step != tick { tick = step }
    }
}

// MARK: - Ring

/// Signal's dial: progress as an arc around the artwork, draggable around the ring.
struct RingScrubber<Center: View>: View {
    let fraction: Double
    let buffering: Bool
    let enabled: Bool
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @ViewBuilder let center: Center

    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragging: Double?
    @State private var onRing: Bool?
    @State private var tick = 0
    @State private var spin = false

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let scale = side / LookMetrics.signalDial
            let stroke = LookMetrics.signalDialStroke
            let radius = side / 2 - stroke / 2
            let f = min(1, max(0, dragging ?? fraction))
            let mid = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let angle = Angle.degrees(f * 360 - 90)
            ZStack {
                Circle().inset(by: stroke / 2)
                    .stroke(theme.text.opacity(theme.increasedContrast ? 0.3 : 0.12), lineWidth: stroke)
                Circle().inset(by: stroke / 2)
                    .trim(from: 0, to: f)
                    .stroke(theme.primary, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if buffering {
                    Circle().inset(by: stroke / 2)
                        .trim(from: 0, to: 0.08)
                        .stroke(theme.text.opacity(0.6), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { spin = true }
                        }
                        .onDisappear { spin = false }
                }
                center
                    .clipShape(Circle())
                    .padding(LookMetrics.signalDialInset * scale)
                Circle()
                    .fill(theme.text)
                    .frame(width: LookMetrics.signalKnob * (dragging == nil ? 1 : 1.3), height: LookMetrics.signalKnob * (dragging == nil ? 1 : 1.3))
                    .position(x: mid.x + radius * cos(angle.radians), y: mid.y + radius * sin(angle.radians))
                    .shadow(color: theme.primary.opacity(0.6), radius: dragging == nil ? 0 : 12)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let dx = v.location.x - mid.x, dy = v.location.y - mid.y
                        if onRing == nil {
                            let d = (dx * dx + dy * dy).squareRoot()
                            onRing = d > radius - 44 && d < radius + 30
                        }
                        guard onRing == true else { return }
                        var a = atan2(dx, -dy)
                        if a < 0 { a += 2 * .pi }
                        var nf = Double(a / (2 * .pi))
                        if let last = dragging, abs(nf - last) > 0.5 { nf = last > 0.5 ? 1 : 0 }
                        dragging = nf
                        let step = Int(nf * 48)
                        if step != tick { tick = step }
                        onScrub(nf)
                    }
                    .onEnded { _ in
                        if onRing == true, let last = dragging { onCommit(last) }
                        onRing = nil
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragging = nil }
                    },
                including: enabled ? .all : .none)
        }
        .aspectRatio(1, contentMode: .fit)
        .sensoryFeedback(.selection, trigger: tick)
    }
}

// MARK: - Session scrubbers

/// The scrubber for a session in the active look, with its accessibility and seek handling.
/// `dial` gives Signal's ring (with `center` inside it); otherwise the linear scrubber with times.
struct SessionScrubber<Center: View>: View {
    let session: CastSession
    var dial = false
    @ViewBuilder var center: Center

    @Environment(\.castleTheme) private var theme
    @State private var scrubbingMs: Double?
    @State private var committed = 0

    var body: some View {
        PlaybackTimeline(session: session, scrubbingMs: scrubbingMs) { time in
            let buffering = session.state == .buffering || session.state == .loading
            let canSeek = session.capabilities.seek && time.hasTimeline
            Group {
                if dial {
                    RingScrubber(fraction: time.fraction, buffering: buffering, enabled: canSeek,
                                 onScrub: { f in scrubbingMs = f * Double(time.duration) },
                                 onCommit: { f in commit(f, duration: time.duration) }) { center }
                } else if time.hasTimeline {
                    VStack(spacing: CastleMetrics.space1) {
                        LinearScrubber(fraction: time.fraction, buffering: buffering, enabled: canSeek,
                                       onScrub: { f in scrubbingMs = f * Double(time.duration) },
                                       onCommit: { f in commit(f, duration: time.duration) })
                        times(time)
                    }
                } else {
                    liveRow(time)
                }
            }
            .accessibilityElement(children: time.hasTimeline ? .ignore : .combine)
            .modifier(SeekAccessibility(session: session, time: time, enabled: canSeek))
        }
        .sensoryFeedback(.impact(weight: .light), trigger: committed)
    }

    private func commit(_ f: Double, duration: Int) {
        let target = Int(f * Double(duration))
        committed += 1
        Task {
            await session.seek(to: target)
            scrubbingMs = nil
        }
    }

    private func times(_ time: PlaybackTime) -> some View {
        HStack {
            Text(clock(time.position))
            Spacer()
            Text(theme.look == .gallery ? clock(time.duration) : "−" + TimeText.clock(time.remaining))
        }
        .modifier(TimesStyle())
        .accessibilityHidden(true)
    }

    private func clock(_ ms: Int) -> String {
        let text = TimeText.clock(ms)
        // Gallery sets times as fixed-width "08:24".
        return theme.look == .gallery && text.count == 4 ? "0" + text : text
    }

    private func liveRow(_ time: PlaybackTime) -> some View {
        HStack(spacing: CastleMetrics.space2) {
            if time.live {
                StatusDot(color: theme.error, pulsing: true)
                Text("Live").castleEyebrow(12).foregroundStyle(theme.text)
            } else {
                Text(session.state.spoken).castleText(.labelMd).foregroundStyle(theme.textSecondary)
            }
            Spacer()
            if session.state == .buffering || session.state == .loading { ProgressView().tint(theme.text) }
        }
        .frame(minHeight: CastleMetrics.target)
    }
}

extension SessionScrubber where Center == EmptyView {
    init(session: CastSession) {
        self.init(session: session, dial: false) { EmptyView() }
    }
}

private struct TimesStyle: ViewModifier {
    @Environment(\.castleTheme) private var theme
    func body(content: Content) -> some View {
        if theme.look == .gallery {
            content.castleMono(12).foregroundStyle(theme.textSecondary)
        } else {
            content.castleText(.labelSm).monospacedDigit().foregroundStyle(theme.quiet)
        }
    }
}

/// "Playback position, 8 minutes 24 seconds of 22 minutes": swipe up for +30 s, down for −10 s.
private struct SeekAccessibility: ViewModifier {
    let session: CastSession
    let time: PlaybackTime
    let enabled: Bool

    func body(content: Content) -> some View {
        if time.hasTimeline {
            content
                .accessibilityLabel(Text("Playback position"))
                .accessibilityValue(Text(time.spokenValue))
                .accessibilityAdjustableAction { direction in
                    guard enabled else { return }
                    switch direction {
                    case .increment: Task { await session.skip(by: 30_000) }
                    case .decrement: Task { await session.skip(by: -10_000) }
                    @unknown default: break
                    }
                }
        } else {
            content
        }
    }
}
