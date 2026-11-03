import SwiftUI
import CastleKit

/// Pairing with a Castle receiver: four PIN cells that fill as you type (spec F2).
struct PairingSheet: View {
    @Bindable var flow: PairingFlow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: CastleMetrics.space6) {
                    content
                }
                .padding(CastleMetrics.space6)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(CastleColor.background)
            .navigationTitle(flow.receiver.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch flow.step {
        case .launching:
            progress(String(localized: "Opening Castle on \(flow.receiver.name)…"))
        case .starting:
            progress(String(localized: "Asking the TV for a PIN…"))
        case .enterPin, .confirming:
            pinEntry
        case .paired:
            VStack(spacing: CastleMetrics.space3) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: CastleMetrics.fab))
                    .foregroundStyle(CastleColor.success)
                    .accessibilityHidden(true)
                Text("Paired").castleText(.headlineSm)
            }
            .accessibilityElement(children: .combine)
        case let .failed(failure):
            failureView(failure)
        }
    }

    private func progress(_ text: String) -> some View {
        VStack(spacing: CastleMetrics.space4) {
            ProgressView().controlSize(.large)
            Text(text).castleText(.bodyMd).multilineTextAlignment(.center).foregroundStyle(CastleColor.onSurface2)
        }
        .padding(.top, CastleMetrics.space8)
    }

    private var pinEntry: some View {
        VStack(spacing: CastleMetrics.space5) {
            Text("Enter the PIN shown on the TV").castleText(.headlineXs).multilineTextAlignment(.center)
            PinCells(pin: $flow.pin, shakes: flow.mismatchCount, isError: flow.pinMessage != nil && !flow.pinExpired,
                     isBusy: flow.step == .confirming) {
                Task { await flow.submit() }
            }
            if let message = flow.pinMessage {
                Text(message)
                    .castleText(.bodySm)
                    .foregroundStyle(flow.pinExpired ? CastleColor.onSurface2 : CastleColor.error)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if flow.pinExpired {
                Button("New PIN") { Task { await flow.requestNewPin() } }
                    .buttonStyle(.castlePrimary)
            } else if let expiresAt = flow.expiresAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(expiresAt.timeIntervalSince(context.date)))
                    Text("PIN expires in \(left) s")
                        .castleText(.bodyXs)
                        .foregroundStyle(CastleColor.onSurface3)
                        .monospacedDigit()
                }
            }
            Text("Or scan the QR code on the TV with the Camera app.")
                .castleText(.bodyXs)
                .foregroundStyle(CastleColor.onSurface3)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func failureView(_ failure: PairingFlow.Failure) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            switch failure {
            case .limitedMode:
                Text("The TV didn't let Castle open").castleText(.headlineXs)
                Text("Roku TVs block other apps from opening channels when “Control by mobile apps” is set to Limited.")
                    .castleText(.bodyMd)
                Text("On the TV: Settings › System › Advanced system settings › Control by mobile apps › Network access, then choose a setting other than Limited.")
                    .castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                openOnTV
            case .notInstalled:
                Text("Get Castle for Roku").castleText(.headlineXs)
                Text("Castle isn't installed on this Roku. On the TV, open the Roku Channel Store, search for Castle and add it. Then open it and come back here.")
                    .castleText(.bodyMd)
                openOnTV
            case .didNotStart:
                Text("Castle didn't open on the TV").castleText(.headlineXs)
                Text("The TV didn't answer within 15 seconds.").castleText(.bodyMd)
                openOnTV
            case .locked:
                Text("Too many wrong PINs").castleText(.headlineXs)
                Text("Get a new PIN on the TV and try again.").castleText(.bodyMd)
                Button("New PIN") { Task { await flow.begin() } }.buttonStyle(.castlePrimary)
            case .unreachable:
                Text("Castle can't reach the TV").castleText(.headlineXs)
                Text("Check that the TV is on and on the same Wi-Fi as this phone.").castleText(.bodyMd)
                Button("Try again") { Task { await flow.begin() } }.buttonStyle(.castlePrimary)
            case let .other(message):
                Text("Pairing didn't finish").castleText(.headlineXs)
                Text(message).castleText(.bodyMd)
                Button("Try again") { Task { await flow.begin() } }.buttonStyle(.castlePrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var openOnTV: some View {
        VStack(spacing: CastleMetrics.space3) {
            Text("Open Castle on your TV instead. It shows a QR code you can scan, or a PIN.")
                .castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("I opened it") { Task { await flow.retryAfterManualOpen() } }
                .buttonStyle(.castlePrimary)
        }
    }
}

/// Four digit cells over one hidden field: typing fills the next cell, Delete clears the last.
/// The value is kept on a wrong PIN; the cells shake (or, with Reduce Motion, just turn red).
struct PinCells: View {
    @Binding var pin: String
    let shakes: Int
    let isError: Bool
    let isBusy: Bool
    let onComplete: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var cell: CGFloat = 56
    @State private var shakeOffset: CGFloat = 0

    var body: some View {
        ZStack {
            TextField("", text: $pin)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .opacity(0.02)
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
                .onChange(of: pin) { _, new in
                    let digits = String(new.filter(\.isNumber).prefix(4))
                    if digits != new { pin = digits }
                    if digits.count == 4 { onComplete() }
                }
            HStack(spacing: CastleMetrics.space3) {
                ForEach(0..<4, id: \.self) { i in
                    cellView(i)
                }
            }
            .offset(x: shakeOffset)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
        }
        .onAppear { focused = true }
        .onChange(of: shakes) { _, _ in shake() }
        .disabled(isBusy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PIN")
        .accessibilityValue(pin.isEmpty ? String(localized: "Empty") : String(localized: "\(pin.count) of 4 digits entered"))
        .accessibilityHint("Double-tap to type the 4-digit PIN shown on the TV")
        .accessibilityAction { focused = true }
    }

    private func cellView(_ i: Int) -> some View {
        let chars = Array(pin)
        let digit = i < chars.count ? String(chars[i]) : ""
        let active = focused && i == min(chars.count, 3)
        let stroke: Color = isError ? CastleColor.error : (active ? CastleColor.focusField : CastleColor.outlineStrong)
        return Text(digit)
            .castleText(.headlineMd)
            .monospacedDigit()
            .frame(width: cell, height: cell * 1.15)
            .background(CastleColor.surface, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusSm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CastleMetrics.radiusSm, style: .continuous)
                    .strokeBorder(stroke, lineWidth: active || isError ? CastleMetrics.focusRing : 1)
            )
            .overlay(alignment: .center) {
                if isBusy && i == 3 { ProgressView() }
            }
    }

    private func shake() {
        guard !reduceMotion else { return }
        let step = CastleMetrics.space2
        withAnimation(.linear(duration: 0.06)) { shakeOffset = step }
        Task { @MainActor in
            for x in [-step, step * 0.6, -step * 0.6, 0] {
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(.linear(duration: 0.06)) { shakeOffset = x }
            }
        }
    }
}
