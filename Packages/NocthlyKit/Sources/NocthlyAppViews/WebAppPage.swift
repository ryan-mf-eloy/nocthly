import AppKit
import NocthlyCore
import NocthlyMCP
import WebKit

/// A web view with an address of its own that can load one document and go nowhere else.
final class WebAppPage: NSObject, AppPage {
    var onEvent: ((AppPageEvent) -> Void)?
    var view: NSView { webView }

    private let webView: PanelWebView
    private let document: URL
    private let source: DocumentSource
    private let mailbox = Mailbox()
    private var menuWatch: (any NSObjectProtocol)?
    private var rules: Task<Void, Never>?
    private var hasLoaded = false
    private var isUnloaded = false

    override init() {
        // A scheme per view: no view shares an origin, and nothing outside this web view can reach it.
        let scheme = "nocthly-app-" + UUID().uuidString.lowercased()
        // A plain scheme and host always make a URL.
        document = URL(string: "\(scheme)://view/")!
        source = DocumentSource(document: document)
        webView = PanelWebView(frame: .zero, configuration: Self.configuration(scheme: scheme, source: source, mailbox: mailbox))
        super.init()
        mailbox.deliver = { [weak self] message in self?.receive(message) }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.onTouch = { [weak self] in self?.onEvent?(.touched) }
    }

    private static func configuration(scheme: String, source: DocumentSource, mailbox: Mailbox) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(source, forURLScheme: scheme)
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsInlinePredictions = false
        configuration.writingToolsBehavior = .none
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.preferences.tabFocusesLinks = true

        let content = configuration.userContentController
        let controls = WKContentWorld.world(name: "nocthly")
        content.add(mailbox, contentWorld: .page, name: MCPAppPage.messageHandlerName)
        content.add(mailbox, contentWorld: controls, name: AppScripts.controlsHandlerName)
        content.addUserScript(WKUserScript(
            source: AppScripts.controls, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: controls
        ))
        content.addUserScript(WKUserScript(
            source: MCPAppPage.bootstrapScript, injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        content.addUserScript(WKUserScript(
            source: AppScripts.lockdown, injectionTime: .atDocumentStart, forMainFrameOnly: false
        ))
        return configuration
    }

    // MARK: AppPage

    func load(_ resource: AppResource) {
        source.serve(resource)
        watchMenus()
        rules = Task { [weak self] in
            // Without the second wall the policy of the page still holds.
            let list = try? await WKContentRuleListStore.default()?.compileContentRuleList(
                forIdentifier: "nocthly-app", encodedContentRuleList: AppPolicy.contentRules(for: resource)
            )
            guard let self, !isUnloaded else { return }
            if let list { webView.configuration.userContentController.add(list) }
            webView.load(URLRequest(url: document))
        }
    }

    func run(_ script: String, completion: @escaping @MainActor () -> Void) {
        webView.evaluateJavaScript(script) { _, _ in completion() }
    }

    func unload() {
        guard !isUnloaded else { return }
        isUnloaded = true
        onEvent = nil
        rules?.cancel()
        if let menuWatch { NotificationCenter.default.removeObserver(menuWatch) }
        menuWatch = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.closeAllMediaPresentations(completionHandler: nil)
        webView.stopLoading()
        let content = webView.configuration.userContentController
        content.removeAllUserScripts()
        content.removeAllScriptMessageHandlers()
        webView.removeFromSuperview()
    }

    /// The last resort: any system menu that starts while an app is on screen came from it, since Nocthly has none of
    /// its own, and would be drawn in a window that captures see.
    private func watchMenus() {
        guard menuWatch == nil else { return }
        menuWatch = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { [weak self] notification in
            // Unsafe only in name: menus track on the main thread, and an observer without a queue runs in place.
            nonisolated(unsafe) let menu = notification.object as? NSMenu
            MainActor.assumeIsolated {
                if self?.webView.window != nil { menu?.cancelTrackingWithoutAnimation() }
            }
        }
    }

    // MARK: Messages

    private func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String else { return }
        if message.name == MCPAppPage.messageHandlerName {
            onEvent?(.message(text))
        } else if message.name == AppScripts.controlsHandlerName, let notice = AppNotice(json: text) {
            if case .scrolls(let scrolls) = notice { webView.scrollsInside = scrolls }
            onEvent?(.notice(notice))
        }
    }

    private func decide(_ navigation: AppPolicy.Navigation) -> Bool {
        switch AppPolicy.verdict(for: navigation, document: document, hasLoaded: hasLoaded) {
        case .allow: return true
        case .cancel: return false
        case .ask(let url):
            onEvent?(.link(url))
            return false
        }
    }
}

// MARK: - Navigation

extension WebAppPage: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        let isAllowed = decide(AppPolicy.Navigation(
            url: navigationAction.request.url, isMainFrame: navigationAction.targetFrame?.isMainFrame ?? false,
            isLink: navigationAction.navigationType == .linkActivated, isDownload: navigationAction.shouldPerformDownload
        ))
        decisionHandler(isAllowed ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        let isOwn = navigationResponse.isForMainFrame && navigationResponse.canShowMIMEType
            && navigationResponse.response.url?.scheme == document.scheme
        hasLoaded = hasLoaded || isOwn
        decisionHandler(isOwn ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onEvent?(.loaded) }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        onEvent?(.failed(error.localizedDescription))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        onEvent?(.failed(error.localizedDescription))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onEvent?(.stopped) }

    func webView(
        _ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // Certificates are checked as always. A page never gets to ask for a name and a password.
        let isTrust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(isTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.cancel() }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.cancel()
    }
}

// MARK: - Windows and dialogs

extension WebAppPage: WKUIDelegate {
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let link = navigationAction.request.url.flatMap({ AppPolicy.link($0.absoluteString) }) { onEvent?(.link(link)) }
        return nil
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) { completionHandler() }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) { completionHandler(false) }

    func webView(
        _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) { completionHandler(nil) }

    func webView(
        _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
    ) { completionHandler(nil) }

    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) { decisionHandler(.deny) }
}

// MARK: - Pieces

/// The configuration keeps its message handlers forever, so it gets this one instead of the page.
private final class Mailbox: NSObject, WKScriptMessageHandler {
    var deliver: ((WKScriptMessage) -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        deliver?(message)
    }
}

/// Serves the one document of a view, with its headers, and the letters of the interface.
private final class DocumentSource: NSObject, WKURLSchemeHandler {
    private let document: URL
    private var body = Data()
    private var headers: [String: String] = [:]

    init(document: URL) { self.document = document }

    func serve(_ resource: AppResource) {
        var styled = resource
        styled.html = AppTheme.baseStyle + resource.html
        body = Data(MCPAppPage.html(for: styled).utf8)
        headers = AppPolicy.headers(for: resource)
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.query == nil, let answer = answer(for: url.path),
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: answer.headers)
        else { return urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist)) }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(answer.body)
        urlSchemeTask.didFinish()
    }

    private func answer(for path: String) -> (headers: [String: String], body: Data)? {
        if path == document.path { return (headers, body) }
        guard let font = AppTheme.fonts[path], let data = try? Data(contentsOf: font, options: .mappedIfSafe) else { return nil }
        return (["Content-Type": "font/ttf", "X-Content-Type-Options": "nosniff"], data)
    }

    /// Everything is sent at once, so there is never anything to stop.
    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
