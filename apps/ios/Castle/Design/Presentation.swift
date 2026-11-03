import SwiftUI
import CastleKit

// How receivers, states and reasons are shown: SF Symbols, one-word kinds, plain sentences.
// Every user-facing string goes through the String Catalog.

extension ReceiverKind {
    var symbol: String {
        switch self {
        case .roku: "tv.and.mediabox"
        case .chromecast: "tv.badge.wifi"
        case .appletv: "appletv"
        case .tv: "tv"
        case .other: "hifispeaker"
        }
    }

    /// One word, shown under the name (spec F1).
    var word: String {
        switch self {
        case .roku: String(localized: "Roku")
        case .chromecast: String(localized: "Chromecast")
        case .appletv: String(localized: "Apple TV")
        case .tv: String(localized: "TV")
        case .other: String(localized: "Speaker")
        }
    }
}

extension EndpointProtocol {
    var displayName: String {
        switch self {
        case .crp: String(localized: "Castle")
        case .cast: String(localized: "Google Cast")
        case .airplay: String(localized: "AirPlay")
        case .dlna: String(localized: "DLNA")
        case .ecp: String(localized: "Roku")
        }
    }
}

extension Receiver {
    /// The row's state line (spec F1).
    var stateText: String {
        guard let best = bestEndpoint else { return String(localized: "Unavailable") }
        switch best.endpointProtocol {
        case .crp:
            return best.pairing == .required ? String(localized: "Tap to pair") : String(localized: "Ready")
        case .ecp:
            return String(localized: "Castle isn't open on this Roku")
        case .cast:
            return CastAdapter.isAvailable ? String(localized: "Ready") : String(localized: "Google Cast unavailable in this build")
        case .airplay, .dlna:
            return String(localized: "Ready")
        }
    }

    var accessibilitySummary: String {
        "\(name), \(kind.word), \(stateText)"
    }
}

extension IncompatibilityReason {
    /// Localized refusal sentence.
    var localized: String {
        switch self {
        case let .kind(kind):
            switch kind {
            case .video: String(localized: "This TV can't play videos from Castle.")
            case .audio: String(localized: "This TV can't play music from Castle.")
            case .image: String(localized: "This TV can't show photos from Castle.")
            }
        case let .format(f): String(localized: "This TV can't play \(IncompatibilityReason.displayName(f)) streams.")
        case let .container(c): String(localized: "This TV can't play \(IncompatibilityReason.displayName(c)) files.")
        case .videoCodec, .audioCodec:
            // Codec names with bit depth are composed in CastleKit; they are product names, not prose.
            message
        case let .resolution(height, max): String(localized: "This video is \(height)p and this TV shows at most \(max)p.")
        case .requestHeaders: String(localized: "This video needs sign-in details this TV can't send.")
        case .protected: String(localized: "This item is copy-protected. Castle doesn't cast protected media.")
        case .liveNotSupported: String(localized: "This TV can't play live streams from Castle.")
        }
    }
}

extension PlaybackState {
    var spoken: String {
        switch self {
        case .idle: String(localized: "Nothing playing")
        case .loading: String(localized: "Loading")
        case .buffering: String(localized: "Buffering")
        case .playing: String(localized: "Playing")
        case .paused: String(localized: "Paused")
        case .ended: String(localized: "Finished")
        case .error: String(localized: "Couldn't play")
        }
    }
}

enum TimeText {
    /// 1:05 or 1:02:05.
    static func clock(_ ms: Int) -> String {
        let total = max(0, ms) / 1000
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        let ss = s < 10 ? "0\(s)" : "\(s)"
        if h > 0 { return "\(h):" + (m < 10 ? "0\(m)" : "\(m)") + ":" + ss }
        return "\(m):" + ss
    }

    /// "1 minute, 5 seconds" for VoiceOver.
    static func spoken(_ ms: Int) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = ms >= 3_600_000 ? [.hour, .minute, .second] : [.minute, .second]
        return f.string(from: TimeInterval(max(0, ms)) / 1000) ?? clock(ms)
    }
}

/// A coloured callout for offline, permission and hand-off states.
struct Callout: View {
    enum Tone { case info, warning, error }
    let tone: Tone
    let symbol: String
    let title: String
    let message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: CastleMetrics.space3) {
            Image(systemName: symbol)
                .foregroundStyle(foreground)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CastleMetrics.space1) {
                Text(title).castleText(.labelLg).foregroundStyle(CastleColor.onSurface)
                if let message {
                    Text(message).castleText(.bodySm).foregroundStyle(CastleColor.onSurface2)
                }
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .castleText(.labelMd)
                        .tint(CastleColor.primary)
                        .padding(.top, CastleMetrics.space1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(CastleMetrics.space4)
        .background(background, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var foreground: Color {
        switch tone {
        case .info: CastleColor.info
        case .warning: CastleColor.warning
        case .error: CastleColor.error
        }
    }

    private var background: Color {
        switch tone {
        case .info: CastleColor.infoSurface
        case .warning: CastleColor.warningSurface
        case .error: CastleColor.errorSurface
        }
    }
}

/// The receiver's icon in its category colour.
struct ReceiverIcon: View {
    let kind: ReceiverKind
    let endpointProtocol: EndpointProtocol
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = CGFloat(CastleSize.target)

    var body: some View {
        let c = CastleColor.category(endpointProtocol)
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.45, weight: .medium))
            .foregroundStyle(c.fg)
            .frame(width: size, height: size)
            .background(c.bg, in: RoundedRectangle(cornerRadius: CastleMetrics.radiusSm, style: .continuous))
            .accessibilityHidden(true)
    }
}
