import SwiftUI
import CastleKit

/// Paired receivers, this phone, discovery details, about.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var forgetting: PairedReceiver?
    @State private var confirmForget = false
    @State private var confirmClearBrowser = false
    @State private var browserCleared = false

    var body: some View {
        List {
            Section {
                if model.paired.isEmpty {
                    Text("No paired TVs yet. Pairing happens the first time you choose a Castle TV.")
                        .castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                } else {
                    ForEach(model.paired) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).castleText(.labelLg)
                            Text(String(localized: "Paired \(p.pairedAt.formatted(date: .abbreviated, time: .omitted)) · \(p.host)"))
                                .castleText(.bodyXs).foregroundStyle(CastleColor.onSurface2)
                        }
                        .swipeActions {
                            Button("Forget", role: .destructive) { forgetting = p; confirmForget = true }
                        }
                        .accessibilityAction(named: "Forget") { forgetting = p; confirmForget = true }
                    }
                }
            } header: {
                Text("Paired TVs")
            } footer: {
                Text("Forgetting a TV removes its key from this phone and tells the TV, if it's on.")
            }

            Section("This phone") {
                LabeledContent("Name the TV shows", value: model.sender.senderName)
                LabeledContent("Platform", value: model.sender.platform == .ipados ? "iPadOS" : "iOS")
            }

            Section {
                LabeledContent("SSDP multicast", value: BuildConfig.multicastEnabled ? String(localized: "On") : String(localized: "Off in this build"))
                LabeledContent("Google Cast", value: CastAdapter.isAvailable ? String(localized: "Available") : String(localized: "Unavailable in this build"))
                LabeledContent("AirPlay", value: String(localized: "System picker"))
            } header: {
                Text("Discovery")
            } footer: {
                if BuildConfig.multicastEnabled {
                    Text("Castle finds TVs with Bonjour, SSDP, a scan of this network, QR codes and addresses.")
                } else {
                    Text("Castle finds TVs with Bonjour, direct SSDP queries, a scan of this network, QR codes and addresses. Some DLNA TVs only answer SSDP multicast, which needs an Apple entitlement this build doesn't have.")
                }
            }

            Section {
                Button("Clear browser data", role: .destructive) { confirmClearBrowser = true }
                    .disabled(browserCleared)
            } header: {
                Text("Find video")
            } footer: {
                Text(browserCleared
                     ? String(localized: "Cleared. Sites you signed in to in Find video will ask again.")
                     : String(localized: "Find video keeps cookies and sign-ins in Castle's own browser storage, apart from Safari. Clearing signs you out of every site there."))
            }

            Section("About") {
                LabeledContent("Version", value: BuildConfig.version)
                Text("Castle works only on your network. It has no account and sends nothing to any server.")
                    .castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
            }
        }
        .navigationTitle("Settings")
        .task { await model.reloadPaired() }
        .confirmationDialog(
            String(localized: "Forget \(forgetting?.name ?? "")?"),
            isPresented: $confirmForget,
            titleVisibility: .visible,
            presenting: forgetting
        ) { p in
            Button("Forget", role: .destructive) {
                Task { await model.forget(p) }
                forgetting = nil
            }
        } message: { _ in
            Text("You'll need the PIN or QR code to use it again.")
        }
        .confirmationDialog(String(localized: "Clear Find video's browser data?"), isPresented: $confirmClearBrowser, titleVisibility: .visible) {
            Button("Clear browser data", role: .destructive) {
                Task {
                    await BrowserStorage.clear()
                    browserCleared = true
                }
            }
        } message: {
            Text("Cookies, sign-ins and cached pages from Find video are removed.")
        }
    }
}
