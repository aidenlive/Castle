import SwiftUI
import WebKit
import CastleKit

/// The Find video browser: a `WKWebView` on Castle's own data store, with `FindVideoScript` injected at
/// document start into every frame. WebKit's delegate and message-handler protocols are main-actor
/// isolated, and so is the coordinator, so script messages reach `FindVideoModel` without leaving the
/// main actor: `WKScriptMessage.body` is read there and only a Sendable `FindVideoMessage` goes on.
struct FindVideoWebView: UIViewRepresentable {
    let model: FindVideoModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = BrowserStorage.shared
        configuration.allowsInlineMediaPlayback = true
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: FindVideoScript.source, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .page))
        controller.add(context.coordinator, contentWorld: .page, name: FindVideoScript.handlerName)
        configuration.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.observe(webView)
        model.attach(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        // The controller holds its handler strongly; release the coordinator (and the model with it).
        webView.configuration.userContentController.removeScriptMessageHandler(forName: FindVideoScript.handlerName, contentWorld: .page)
        coordinator.stopObserving()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        private let model: FindVideoModel
        private var observations: [NSKeyValueObservation] = []

        init(model: FindVideoModel) {
            self.model = model
        }

        func observe(_ webView: WKWebView) {
            watch(webView, \.isLoading)
            watch(webView, \.estimatedProgress)
            watch(webView, \.canGoBack)
            watch(webView, \.title)
        }

        /// KVO callbacks are not main-actor isolated: hop, then read the web view on the main actor.
        private func watch<Value>(_ webView: WKWebView, _ keyPath: KeyPath<WKWebView, Value>) {
            observations.append(webView.observe(keyPath, options: [.new]) { @Sendable [weak self, weak webView] _, _ in
                Task { @MainActor in
                    guard let self, let webView else { return }
                    self.model.sync(from: webView, addressToo: false)
                }
            })
        }

        func stopObserving() {
            observations.forEach { $0.invalidate() }
            observations = []
        }

        // MARK: WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == FindVideoScript.handlerName, let parsed = FindVideoMessage(body: message.body) else { return }
            model.receive(parsed)
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.sync(from: webView, addressToo: false)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            model.mainFrameCommitted(webView.url)
            model.sync(from: webView, addressToo: true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.sync(from: webView, addressToo: true)
            model.pageFinished(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            model.sync(from: webView, addressToo: false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            model.sync(from: webView, addressToo: false)
        }

        // MARK: WKUIDelegate

        /// `target="_blank"` and `window.open`: stay in this one view, so the script and the list follow.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
