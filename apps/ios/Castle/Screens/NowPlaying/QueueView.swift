import SwiftUI
import CastleKit

/// The queue, with jump, remove and reorder, on the look's surfaces. A plain list underneath keeps
/// swipe-to-remove and drag-to-reorder; every row is drawn by Castle.
struct QueueView: View {
    let session: CastSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var repeatMode: RepeatMode = .off
    @State private var editMode: EditMode = .inactive

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(eyebrow: session.receiver.name, title: String(localized: "Queue"), closeLabel: String(localized: "Done")) { dismiss() }
            HStack(spacing: CastleMetrics.space2) {
                RepeatPicker(mode: $repeatMode)
                Spacer(minLength: 0)
                if !session.queue.isEmpty {
                    Button(editMode.isEditing ? String(localized: "Done") : String(localized: "Edit")) {
                        withAnimation(.castle(reduceMotion)) { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .buttonStyle(.castleQuiet)
                }
            }
            .padding(.horizontal, LookMetrics.screenPadding)
            .padding(.bottom, CastleMetrics.space3)

            if session.queue.isEmpty {
                VStack(spacing: CastleMetrics.space3) {
                    Image(systemName: "list.bullet").font(.system(size: CastleMetrics.iconXl)).foregroundStyle(theme.quiet)
                        .accessibilityHidden(true)
                    Text("Nothing queued").castleText(.headlineXs).foregroundStyle(theme.text)
                    Text("Choose photos, files or a link to start a queue.")
                        .castleText(.bodySm).foregroundStyle(theme.textSecondary).multilineTextAlignment(.center)
                }
                .padding(LookMetrics.screenPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(session.queue.enumerated()), id: \.element.id) { index, item in
                        QueueRow(index: index, item: item, isCurrent: item.id == session.currentItem?.id,
                                 isPlaying: session.isPlaying) {
                            Task { await session.jump(to: item.id) }
                        }
                        .listRowInsets(EdgeInsets(top: CastleMetrics.space1, leading: LookMetrics.screenPadding,
                                                  bottom: CastleMetrics.space1, trailing: LookMetrics.screenPadding))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { session.queue[$0].id }
                        Task { for id in ids { await session.remove(id) } }
                    }
                    .onMove { from, to in
                        guard let first = from.first else { return }
                        let id = session.queue[first].id
                        Task { await session.move(id, to: to > first ? to - 1 : to) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, $editMode)
            }
        }
        .castleScreenBackground()
        .onAppear { repeatMode = session.status?.repeatMode ?? .off }
        .onChange(of: repeatMode) { _, mode in
            guard mode != (session.status?.repeatMode ?? .off) else { return }
            Task { await session.setRepeat(mode) }
        }
    }
}

/// One queued item: number, small artwork, title, and the playing marker.
private struct QueueRow: View {
    let index: Int
    let item: MediaItem
    let isCurrent: Bool
    let isPlaying: Bool
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var art: CGFloat = 44

    var body: some View {
        Button { action() } label: {
            HStack(spacing: CastleMetrics.space3) {
                Text(String(format: "%02d", index + 1))
                    .castleMono(12)
                    .foregroundStyle(isCurrent ? theme.primaryText : theme.quiet)
                    .frame(minWidth: CastleMetrics.space6, alignment: .leading)
                ArtworkView(item: item)
                    .frame(width: art, height: art)
                    .clipShape(theme.look == .signal ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: theme.look == .gallery ? 0 : CastleMetrics.radiusSm, style: .continuous)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).castleText(.labelLg).foregroundStyle(theme.text).lineLimit(2)
                    Text(item.sourceLine).castleText(.bodyXs).foregroundStyle(theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                if isCurrent {
                    EqualizerBars(animating: isPlaying)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, CastleMetrics.space2)
            .padding(.horizontal, theme.look == .gallery ? 0 : CastleMetrics.space3)
            .background {
                if theme.look != .gallery {
                    RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous)
                        .fill(isCurrent ? theme.primarySoft : (theme.look == .cinema ? theme.surface : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous)
                            .strokeBorder(theme.look == .signal ? (isCurrent ? theme.primary : theme.hairline) : Color.clear, lineWidth: CastleMetrics.hairline))
                }
            }
            .overlay(alignment: .bottom) {
                if theme.look == .gallery { Rectangle().fill(theme.hairline).frame(height: CastleMetrics.hairline) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.castleCard)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isCurrent ? String(localized: "\(item.title), now playing") : item.title)
        .accessibilityHint(String(localized: "Plays this item"))
        .accessibilityAddTraits(.isButton)
    }
}

/// Three bars that dance while playing (still with Reduce Motion or when paused).
struct EqualizerBars: View {
    let animating: Bool
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3) { i in
                Capsule()
                    .fill(theme.primary)
                    .frame(width: 3, height: up && animating && !reduceMotion ? CGFloat([14, 8, 12][i]) : CGFloat([6, 12, 8][i]))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.4 + Double(i) * 0.12).repeatForever(autoreverses: true), value: up)
            }
        }
        .frame(height: 14)
        .onAppear { up = true }
    }
}

/// Off, this item, all: three segments in the look.
struct RepeatPicker: View {
    @Binding var mode: RepeatMode
    @Environment(\.castleTheme) private var theme

    var body: some View {
        HStack(spacing: CastleMetrics.space1) {
            Image(systemName: "repeat").foregroundStyle(theme.quiet).accessibilityHidden(true)
            ForEach([RepeatMode.off, .one, .all], id: \.self) { m in
                let on = m == mode
                Button {
                    mode = m
                } label: {
                    Text(title(m))
                        .castleText(.labelMd)
                        .foregroundStyle(on ? (theme.look == .gallery ? theme.text : theme.onPrimary) : theme.textSecondary)
                        .padding(.horizontal, CastleMetrics.space3)
                        .frame(minHeight: LookMetrics.pillHeight)
                        .background {
                            if on {
                                if theme.look == .gallery {
                                    Rectangle().fill(theme.text).frame(height: CastleMetrics.focusRing).frame(maxHeight: .infinity, alignment: .bottom)
                                } else {
                                    Capsule().fill(theme.primary)
                                }
                            }
                        }
                        .frame(minHeight: CastleMetrics.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.castleCard)
                .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Repeat"))
    }

    private func title(_ m: RepeatMode) -> String {
        switch m {
        case .off: String(localized: "Off")
        case .one: String(localized: "This item")
        case .all: String(localized: "All")
        }
    }
}
