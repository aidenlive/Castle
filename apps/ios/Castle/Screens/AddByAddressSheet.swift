import SwiftUI
import CastleKit

/// Manual address entry (crp-v1.md #2 "QR / manual"): the Castle idle screen shows the address.
struct AddByAddressSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var state: SearchState = .idle
    @FocusState private var focused: Bool

    enum SearchState: Equatable {
        case idle, searching, notFound(String), found([Receiver])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.40", text: $address)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.URL)
                        .submitLabel(.search)
                        .focused($focused)
                        .onSubmit { Task { await search() } }
                        .accessibilityLabel("TV address")
                } header: {
                    Text("Address")
                } footer: {
                    Text("The Castle screen on your TV shows its address in small type. You can add a port after a colon.")
                }

                switch state {
                case .idle:
                    EmptyView()
                case .searching:
                    Section {
                        HStack(spacing: CastleMetrics.space3) {
                            ProgressView()
                            Text("Checking \(address)…")
                        }
                    }
                case let .notFound(host):
                    Section {
                        Callout(tone: .warning, symbol: "questionmark.circle",
                                title: String(localized: "Nothing answered at \(host)"),
                                message: String(localized: "Check the address on the TV, and that the TV is on the same Wi-Fi as this phone."))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                case let .found(receivers):
                    Section("Found") {
                        ForEach(receivers) { r in
                            Button {
                                dismiss()
                                model.select(r)
                            } label: {
                                HStack {
                                    ReceiverIcon(kind: r.kind, endpointProtocol: r.bestEndpoint?.endpointProtocol ?? .dlna)
                                    VStack(alignment: .leading) {
                                        Text(r.name).castleText(.labelLg)
                                        Text(r.stateText).castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add by address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { Task { await search() } }
                        .disabled(parsed == nil || state == .searching)
                }
            }
            .onAppear { focused = true }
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
