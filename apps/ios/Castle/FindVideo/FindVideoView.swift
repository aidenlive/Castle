import SwiftUI
import CastleKit

/// Find video (ADR 0011 step 3): the page on top, every stream it plays underneath with "Cast this".
/// A thin view over `FindVideoModel`; the screens get their visual redesign later.
struct FindVideoView: View {
    let model: FindVideoModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @FocusState private var addressFocused: Bool

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 0) {
                addressBar(text: $model.address)
                if model.isLoading {
                    ProgressView(value: model.progress)
                        .progressViewStyle(.linear)
                        .accessibilityLabel("Loading page")
                }
                FindVideoWebView(model: model)
                    .ignoresSafeArea(.container, edges: .bottom)
                Divider()
                panel
                    .frame(maxHeight: 280)
            }
            .background(CastleColor.background)
            .navigationTitle("Find video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { model.goBack() } label: { Label("Back", systemImage: "chevron.backward") }
                        .disabled(!model.canGoBack)
                    Button { model.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                }
            }
        }
    }

    private func addressBar(text: Binding<String>) -> some View {
        TextField("Search or enter address", text: text)
            .keyboardType(.webSearch)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .focused($addressFocused)
            .onSubmit { model.go() }
            .padding(.horizontal, CastleMetrics.space3)
            .frame(minHeight: CastleMetrics.target)
            .background(CastleColor.surface2, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusSm, style: .continuous))
            .padding(.horizontal, CastleMetrics.space4)
            .padding(.vertical, CastleMetrics.space2)
            .accessibilityLabel("Page address")
    }

    @ViewBuilder
    private var panel: some View {
        if let site = model.protectedSite {
            Callout(tone: .warning, symbol: "lock",
                    title: String(localized: "\(site.name) plays only in its own app"),
                    message: String(localized: "Open it there and use its AirPlay or Chromecast button."),
                    actionTitle: String(localized: "Open \(site.name)"),
                    action: { openURL(site.openURL) })
                .padding(CastleMetrics.space4)
        } else if model.found.isEmpty {
            VStack(alignment: .leading, spacing: CastleMetrics.space2) {
                if model.sawProtected {
                    Callout(tone: .warning, symbol: "lock",
                            title: String(localized: "This video is copy-protected"),
                            message: String(localized: "Castle doesn't cast protected media. Use the site's own app and its AirPlay or Chromecast button."))
                } else {
                    Label {
                        Text("Press play on the video").castleText(.labelLg)
                    } icon: {
                        Image(systemName: "play.circle").foregroundStyle(CastleColor.primary)
                    }
                    Text("Castle lists every video the page plays. Pick one to cast.")
                        .castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(CastleMetrics.space4)
            .accessibilityElement(children: .combine)
        } else {
            List {
                Section {
                    ForEach(model.found) { stream in
                        FoundStreamRow(stream: stream,
                                       isPlaying: model.playingID == stream.id,
                                       isCasting: model.castingID == stream.id,
                                       refusal: model.refusals[stream.id],
                                       castTitle: castTitle) {
                            Task { await model.cast(stream) }
                        }
                    }
                } header: {
                    Text("Found on this page")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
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
    let cast: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space2) {
            HStack(spacing: CastleMetrics.space3) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: CastleMetrics.space2) {
                        Text(stream.stream.displayName).castleText(.labelLg)
                        if isPlaying {
                            Text("Playing").castleText(.labelMd).foregroundStyle(CastleColor.primary)
                        }
                    }
                    Text(stream.stream.url.host ?? "").castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2).lineLimit(1)
                }
                Spacer(minLength: 0)
                if isCasting {
                    ProgressView()
                } else {
                    Button(castTitle, action: cast)
                        .buttonStyle(.borderedProminent)
                }
            }
            if let refusal {
                Text(refusal).castleText(.bodySm).foregroundStyle(CastleColor.error)
            }
        }
        .frame(minHeight: CastleMetrics.target)
        .accessibilityElement(children: .contain)
    }
}
