import SwiftUI
import CastleKit

/// Pairing with a Castle receiver (spec F2): four big PIN cells that fill as you type, then a moment
/// that says it worked. A success haptic on pairing, an error haptic on a wrong PIN.
struct PairingSheet: View {
    @Bindable var flow: PairingFlow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pinWindow: TimeInterval?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(eyebrow: String(localized: "Pair with"), title: flow.receiver.name, closeLabel: String(localized: "Cancel")) { dismiss() }
            ScrollView {
                VStack(spacing: CastleMetrics.space6) {
                    content
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                }
                .padding(.horizontal, LookMetrics.screenPadding)
                .padding(.bottom, CastleMetrics.space8)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .castleScreenBackground()
        .animation(.castle(reduceMotion), value: flow.step)
        .sensoryFeedback(.success, trigger: flow.step == .paired) { _, new in new }
        .sensoryFeedback(.error, trigger: flow.mismatchCount)
        .onChange(of: flow.expiresAt, initial: true) { _, at in
            pinWindow = at.map { $0.timeIntervalSinceNow }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch flow.step {
        case .launching:
            PairingPulse(text: String(localized: "Opening Castle on \(flow.receiver.name)…"))
        case .starting:
            PairingPulse(text: String(localized: "Asking the TV for a PIN…"))
        case .enterPin, .confirming:
            pinEntry
        case .paired:
            PairedMoment(name: flow.receiver.name)
        case let .failed(failure):
            failureView(failure)
        }
    }

    private var pinEntry: some View {
        VStack(spacing: CastleMetrics.space5) {
            Text("Enter the PIN shown on the TV")
                .castleText(.headlineXs)
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, CastleMetrics.space4)
            PinCells(pin: $flow.pin, shakes: flow.mismatchCount, isError: flow.pinMessage != nil && !flow.pinExpired,
                     isBusy: flow.step == .confirming) {
                Task { await flow.submit() }
            }
            if let message = flow.pinMessage {
                Text(message)
                    .castleText(.bodySm)
                    .foregroundStyle(flow.pinExpired ? theme.textSecondary : theme.errorText)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if flow.pinExpired {
                Button("New PIN") { Task { await flow.requestNewPin() } }
                    .buttonStyle(.castlePrimary)
            } else if let expiresAt = flow.expiresAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, expiresAt.timeIntervalSince(context.date))
                    VStack(spacing: CastleMetrics.space2) {
                        CastleProgressBar(fraction: pinWindow.map { $0 > 0 ? left / $0 : 0 } ?? 1)
                            .frame(maxWidth: 220)
                            .accessibilityHidden(true)
                        Text("PIN expires in \(Int(left)) s")
                            .castleText(.bodyXs)
                            .monospacedDigit()
                            .foregroundStyle(theme.quiet)
                    }
                }
            }
            Text("Or scan the QR code on the TV with the Camera app.")
                .castleText(.bodyXs)
                .foregroundStyle(theme.quiet)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func failureView(_ failure: PairingFlow.Failure) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space4) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: CastleMetrics.iconXl))
                .foregroundStyle(theme.warningText)
                .accessibilityHidden(true)
            switch failure {
            case .limitedMode:
                failureText(String(localized: "The TV didn't let Castle open"),
                            String(localized: "Roku TVs block other apps from opening channels when “Control by mobile apps” is set to Limited."))
                Text("On the TV: Settings › System › Advanced system settings › Control by mobile apps › Network access, then choose a setting other than Limited.")
                    .castleText(.bodySm).foregroundStyle(theme.textSecondary)
                openOnTV
            case .notInstalled:
                failureText(String(localized: "Get Castle for Roku"),
                            String(localized: "Castle isn't installed on this Roku. On the TV, open the Roku Channel Store, search for Castle and add it. Then open it and come back here."))
                openOnTV
            case .didNotStart:
                failureText(String(localized: "Castle didn't open on the TV"), String(localized: "The TV didn't answer within 15 seconds."))
                openOnTV
            case .locked:
                failureText(String(localized: "Too many wrong PINs"), String(localized: "Get a new PIN on the TV and try again."))
                Button("New PIN") { Task { await flow.begin() } }.buttonStyle(.castlePrimary)
            case .unreachable:
                failureText(String(localized: "Castle can't reach the TV"), String(localized: "Check that the TV is on and on the same Wi-Fi as this phone."))
                Button("Try again") { Task { await flow.begin() } }.buttonStyle(.castlePrimary)
            case let .other(message):
                failureText(String(localized: "Pairing didn't finish"), message)
                Button("Try again") { Task { await flow.begin() } }.buttonStyle(.castlePrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, CastleMetrics.space4)
    }

    private func failureText(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space2) {
            Text(title).castleText(.headlineSm).foregroundStyle(theme.text).accessibilityAddTraits(.isHeader)
            Text(body).castleText(.bodyMd).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var openOnTV: some View {
        VStack(alignment: .leading, spacing: CastleMetrics.space3) {
            Text("Open Castle on your TV instead. It shows a QR code you can scan, or a PIN.")
                .castleText(.bodySm).foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("I opened it") { Task { await flow.retryAfterManualOpen() } }
                .buttonStyle(.castlePrimary)
        }
    }
}

/// The mark with rings spreading from it while the TV gets ready.
private struct PairingPulse: View {
    let text: String
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spread = false

    var body: some View {
        VStack(spacing: CastleMetrics.space6) {
            ZStack {
                ForEach(0..<3) { i in
                    Circle()
                        .stroke(theme.primary.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 72, height: 72)
                        .scaleEffect(spread ? 2.4 : 1)
                        .opacity(spread ? 0 : 0.8)
                        .animation(reduceMotion ? nil : .easeOut(duration: 2.1).repeatForever(autoreverses: false).delay(Double(i) * 0.7), value: spread)
                }
                CastleMark(size: CastleMetrics.space10)
            }
            .frame(height: 180)
            .accessibilityHidden(true)
            Text(text)
                .castleText(.bodyMd)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, CastleMetrics.space6)
        .onAppear { spread = true }
        .accessibilityElement(children: .combine)
    }
}

/// "Paired": a primary disc with a check and one burst of rings.
private struct PairedMoment: View {
    let name: String
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(spacing: CastleMetrics.space5) {
            ZStack {
                ForEach(0..<2) { i in
                    Circle()
                        .stroke(theme.primary, lineWidth: 2)
                        .frame(width: 96, height: 96)
                        .scaleEffect(shown && !reduceMotion ? 1.9 + Double(i) * 0.5 : 1)
                        .opacity(shown ? 0 : 0.7)
                        .animation(.easeOut(duration: 0.9).delay(0.1 + Double(i) * 0.12), value: shown)
                }
                Circle()
                    .fill(theme.primary)
                    .frame(width: 96, height: 96)
                    .shadow(color: theme.glow.opacity(theme.reduceTransparency ? 0 : 0.6), radius: 30)
                Image(systemName: "checkmark")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(theme.onPrimary)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.4)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(response: 0.4, dampingFraction: 0.55), value: shown)
            }
            .frame(height: 200)
            .accessibilityHidden(true)
            VStack(spacing: CastleMetrics.space2) {
                Text("Paired with \(name)").castleText(.headlineSm).foregroundStyle(theme.text).multilineTextAlignment(.center)
                Text("Choose what to play next.").castleText(.bodyMd).foregroundStyle(theme.textSecondary)
            }
        }
        .padding(.top, CastleMetrics.space4)
        .onAppear { shown = true }
        .accessibilityElement(children: .combine)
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
    @Environment(\.castleTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var cell: CGFloat = 64
    @State private var shakeOffset: CGFloat = 0
    @State private var caret = false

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
            HStack(spacing: theme.look == .gallery ? CastleMetrics.space4 : CastleMetrics.space3) {
                ForEach(0..<4, id: \.self) { i in
                    cellView(i)
                }
            }
            .offset(x: shakeOffset)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
        }
        .onAppear {
            focused = true
            guard !reduceMotion else { caret = true; return }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { caret = true }
        }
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
        let active = focused && i == min(chars.count, 3) && !isBusy
        let stroke: Color = isError ? theme.error : (active ? theme.primary : (digit.isEmpty ? theme.hairline : theme.borderStrong))
        let width = theme.look == .gallery ? cell * 0.85 : cell
        let height = theme.look == .signal ? cell : cell * 1.25
        return ZStack {
            switch theme.look {
            case .cinema:
                RoundedRectangle(cornerRadius: CastleMetrics.radiusMd + 2, style: .continuous)
                    .fill(theme.surface2)
                    .overlay(RoundedRectangle(cornerRadius: CastleMetrics.radiusMd + 2, style: .continuous)
                        .strokeBorder(stroke, lineWidth: active || isError ? CastleMetrics.focusRing : CastleMetrics.hairline))
                    .shadow(color: active ? theme.glow.opacity(0.45) : .clear, radius: 16)
            case .signal:
                Circle()
                    .strokeBorder(stroke, lineWidth: active || isError ? CastleMetrics.focusRing : CastleMetrics.hairline)
                    .background(Circle().fill(active ? theme.primary.opacity(0.1) : Color.clear))
            case .gallery:
                Rectangle()
                    .fill(isError ? theme.error : (active ? theme.primary : theme.text))
                    .frame(height: active || isError ? 3 : CastleMetrics.focusRing)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            if digit.isEmpty {
                if active {
                    Rectangle().fill(theme.primary).frame(width: 2, height: cell * 0.42).opacity(caret ? 1 : 0.15)
                }
            } else {
                Text(digit)
                    .castleFont(theme.look == .gallery ? 52 : 38, weight: .medium, relativeTo: .largeTitle)
                    .monospacedDigit()
                    .foregroundStyle(theme.text)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
            if isBusy && i == 3 { ProgressView().tint(theme.primary) }
        }
        .frame(width: width, height: height)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: digit)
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
