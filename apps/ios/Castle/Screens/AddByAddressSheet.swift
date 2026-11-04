import SwiftUI
import CastleKit

/// Manual address entry (crp-v1.md #2 "QR / manual"): the Castle idle screen shows the address.
struct AddByAddressSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var address = ""
    @State private var state: SearchState = .idle
    @FocusState private var focused: Bool

    enum SearchState: Equatable {
        case idle, searching, notFound(String), found([Receiver])
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(eyebrow: String(localized: "Add a TV"), title: String(localized: "By address"), closeLabel: String(localized: "Cancel")) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: CastleMetrics.space5) {
                    TextField("192.168.1.40", text: $address)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.URL)
                        .submitLabel(.search)
                        .focused($focused)
                        .onSubmit { Task { await search() } }
                        .castleField(focused: focused, mono: true)
                        .accessibilityLabel("TV address")
                    Text("The Castle screen on your TV shows its address in small type. You can add a port after a colon.")
                        .castleText(.bodyXs)
                        .foregroundStyle(theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(state == .searching ? String(localized: "Checking…") : String(localized: "Add")) {
                        Task { await search() }
                    }
                    .buttonStyle(.castlePrimary)
                    .disabled(parsed == nil || state == .searching)

                    result
                }
                .padding(.horizontal, LookMetrics.screenPadding)
                .padding(.bottom, CastleMetrics.space8)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .castleScreenBackground()
        .animation(.castle(reduceMotion), value: state)
        .onAppear { focused = true }
    }

    @ViewBuilder
    private var result: some View {
        switch state {
        case .idle:
            EmptyView()
        case .searching:
            CastleProgress(text: String(localized: "Checking \(address)…"))
        case let .notFound(host):
            Callout(tone: .warning, symbol: "questionmark.circle",
                    title: String(localized: "Nothing answered at \(host)"),
                    message: String(localized: "Check the address on the TV, and that the TV is on the same Wi-Fi as this phone."))
        case let .found(receivers):
            CastleSection(title: String(localized: "Found")) {
                ForEach(Array(receivers.enumerated()), id: \.element.id) { index, r in
                    Button {
                        dismiss()
                        model.select(r)
                    } label: {
                        CastleRow(title: r.name, detail: r.stateText) {
                            ReceiverGlyph(kind: r.kind, endpointProtocol: r.bestEndpoint?.endpointProtocol ?? .dlna)
                        } trailing: {
                            if let p = r.bestEndpoint?.endpointProtocol { CategoryBadge(endpointProtocol: p) }
                        }
                    }
                    .buttonStyle(.castleCard)
                    .staggeredReveal(index)
                    .accessibilityHint(String(localized: "Connects to this TV"))
                }
            }
        }
    }

    private var parsed: (host: String, port: Int?)? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":")
        if parts.count == 2, let port = Int(parts[1]), (1...65535).contains(port) {
            return (String(parts[0]), port)
        }
        guard parts.count == 1 else { return nil }
        return (trimmed, nil)
    }

    private func search() async {
        guard let target = parsed else { return }
        state = .searching
        let found = await model.add(host: target.host, port: target.port)
        state = found.isEmpty ? .notFound(target.host) : .found(found)
    }
}
