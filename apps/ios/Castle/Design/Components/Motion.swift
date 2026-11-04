import SwiftUI

// Motion, in every look (spec › Appearance): TVs appear with a short stagger as they are found; the chosen
// TV expands into Now Playing; light haptics on cast and pair. Reduce Motion turns all of it into cross-fades.

extension Animation {
    /// The standard spring, or a short cross-fade with Reduce Motion.
    static func castle(_ reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: CastleMetrics.durationFast) : .spring(response: 0.42, dampingFraction: 0.82)
    }
}

/// A view that rises and fades in after `index` steps of the stagger.
private struct StaggeredReveal: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : CastleMetrics.space4)
            .scaleEffect(shown || reduceMotion ? 1 : 0.96)
            .onAppear {
                guard !shown else { return }
                let delay = reduceMotion ? 0 : Double(min(index, 8)) * 0.055
                withAnimation(Animation.castle(reduceMotion).delay(delay)) { shown = true }
            }
    }
}

extension View {
    /// Discovery reveal: each newly found TV appears a beat after the one before it.
    func staggeredReveal(_ index: Int) -> some View { modifier(StaggeredReveal(index: index)) }
}

// MARK: - Zoom into Now Playing (iOS 18)

/// Which view Now Playing grows out of (a TV card, or the mini player), and the namespace they share.
@MainActor @Observable
final class NowPlayingTransition {
    var sourceID: String = "now-playing.mini"
    nonisolated static let miniPlayerID = "now-playing.mini"
    nonisolated static func receiverID(_ id: String) -> String { "now-playing.tv.\(id)" }
}

private struct ZoomNamespaceKey: EnvironmentKey {
    static var defaultValue: Namespace.ID? { nil }
}

extension EnvironmentValues {
    /// Set by the root when the zoom transition is in use (iOS 18 and later, Reduce Motion off).
    var zoomNamespace: Namespace.ID? {
        get { self[ZoomNamespaceKey.self] }
        set { self[ZoomNamespaceKey.self] = newValue }
    }
}

private struct ZoomSource: ViewModifier {
    let id: String
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace {
            if #available(iOS 18.0, *) {
                content.matchedTransitionSource(id: id, in: namespace)
            } else {
                content
            }
        } else {
            content
        }
    }
}

private struct ZoomDestination: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            if #available(iOS 18.0, *) {
                content.navigationTransition(.zoom(sourceID: id, in: namespace))
            } else {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    /// Marks a TV card (or the mini player) as where Now Playing grows from.
    func zoomSource(_ id: String) -> some View { modifier(ZoomSource(id: id)) }

    /// Now Playing's side of the zoom.
    func zoomDestination(_ id: String, in namespace: Namespace.ID?) -> some View {
        modifier(ZoomDestination(id: id, namespace: namespace))
    }
}

/// True when the system zoom transition is available (and so provides interactive dismissal).
var zoomTransitionAvailable: Bool {
    if #available(iOS 18.0, *) { return true }
    return false
}
