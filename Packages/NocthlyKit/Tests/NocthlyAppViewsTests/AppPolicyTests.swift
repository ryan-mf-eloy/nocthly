import Foundation
import NocthlyCore
import NocthlyDesign
import Testing

@testable import NocthlyAppViews

struct AppPolicyTests {
    private let document = URL(string: "nocthly-app-1://view/")!

    private func verdict(
        _ address: String, isMainFrame: Bool = true, isLink: Bool = false, isDownload: Bool = false, hasLoaded: Bool = true
    ) -> AppPolicy.Verdict {
        AppPolicy.verdict(
            for: .init(url: URL(string: address), isMainFrame: isMainFrame, isLink: isLink, isDownload: isDownload),
            document: document, hasLoaded: hasLoaded
        )
    }

    @Test func thePageLoadsItsOwnDocumentOnce() {
        #expect(verdict("nocthly-app-1://view/", hasLoaded: false) == .allow)
        #expect(verdict("nocthly-app-1://view/") == .cancel)
        #expect(verdict("nocthly-app-1://view/#part-2") == .allow)
        #expect(verdict("nocthly-app-2://view/", hasLoaded: false) == .cancel)
        #expect(verdict("nocthly-app-1://view/", isMainFrame: false, hasLoaded: false) == .cancel)
    }

    @Test(arguments: [
        "https://example.com/", "about:blank", "about:srcdoc", "javascript:alert(1)", "data:text/html,hi", "file:///etc/passwd",
        "blob:nocthly-app-1://view/1",
    ])
    func scriptsCannotLeaveThePage(address: String) {
        #expect(verdict(address) == .cancel)
        #expect(verdict(address, isMainFrame: false) == .cancel)
        #expect(verdict(address, hasLoaded: false) == .cancel)
    }

    @Test func clickedLinksBecomeQuestions() throws {
        let url = try #require(URL(string: "https://example.com/page?q=1"))
        #expect(verdict(url.absoluteString, isLink: true) == .ask(url))
        #expect(verdict(url.absoluteString, isLink: true, isDownload: true) == .cancel)
        #expect(verdict("file:///etc/passwd", isLink: true) == .cancel)
        #expect(verdict("x-apple.systempreferences:privacy", isLink: true) == .cancel)
        #expect(verdict("https://notion.so@evil.example/", isLink: true) == .cancel)
    }

    @Test func headersCloseThePage() throws {
        let headers = AppPolicy.headers(for: AppResource(html: "", connectDomains: ["https://api.example.com"]))
        let policy = try #require(headers["Content-Security-Policy"])
        #expect(policy.contains("connect-src https://api.example.com"))
        #expect(policy.contains("sandbox allow-scripts"))
        #expect(!policy.contains("allow-popups") && !policy.contains("allow-modals") && !policy.contains("allow-top-navigation"))
        #expect(headers["Permissions-Policy"]?.contains("microphone=()") == true)
    }

    @Test func theNetworkIsClosedButForDeclaredPlaces() throws {
        func filters(_ resource: AppResource) throws -> [[String]] {
            try #require(JSONValue(parsing: AppPolicy.contentRules(for: resource)).arrayValue).map {
                [$0["trigger"]?["url-filter"]?.stringValue ?? "", $0["action"]?["type"]?.stringValue ?? ""]
            }
        }
        let closed = [["^https?://", "block"], ["^wss?://", "block"]]
        #expect(try filters(AppResource(html: "")) == closed)
        let open = try filters(AppResource(
            html: "", connectDomains: ["wss://live.example.com"], resourceDomains: ["https://*.cdn.example.com", "*"]
        ))
        #expect(open == closed + [
            ["^https://[^/]*\\.cdn\\.example\\.com[:/]", "ignore-previous-rules"],
            ["^wss://live\\.example\\.com[:/]", "ignore-previous-rules"],
        ])
    }

    @Test func heightsStayWithinLimits() {
        #expect(AppPolicy.height(10, maximum: 400) == AppPolicy.minimumHeight)
        #expect(AppPolicy.height(120.2, maximum: 400) == 121)
        #expect(AppPolicy.height(9000, maximum: 400) == 400)
    }

    @Test func onlyMessagesReadWholeGoAtOnce() {
        #expect(AppPolicy.isReadable("Mark it as done"))
        #expect(!AppPolicy.isReadable(String(repeating: "a", count: 281)))
        #expect(!AppPolicy.isReadable("hello" + String(repeating: "\n", count: 40) + "delete everything"))
    }

    @Test func previewsHideNothing() {
        #expect(AppPolicy.preview("a\u{202E}b\u{200B}c\nd", limit: 20) == "abc\nd")
        #expect(AppPolicy.preview("abcdef", limit: 3) == "abc…")
        #expect(AppPolicy.visible("a\tb\u{E0041}\u{E0101}\u{3164} ❤️\r\n") == "a b ❤️\n")
    }
}

struct AppNoticeTests {
    @Test func readsWhatTheControlsTell() throws {
        #expect(AppNotice(json: #"{"attended":true}"#) == .attended)
        #expect(AppNotice(json: #"{"floating":240}"#) == .floating(240))
        #expect(AppNotice(json: #"{"content":80.5}"#) == .content(80.5))
        #expect(AppNotice(json: #"{"scrolls":false}"#) == .scrolls(false))
        #expect(AppNotice(json: #"{"link":"https://example.com/a"}"#) == .link(try #require(URL(string: "https://example.com/a"))))
    }

    @Test(arguments: [#"{"link":"javascript:1"}"#, #"{"floating":-1}"#, #"{"content":0}"#, #"{"other":1}"#, "[]", "no"])
    func ignoresTheRest(json: String) {
        #expect(AppNotice(json: json) == nil)
    }
}

@MainActor
struct AppLookTests {
    /// The names of the standard, so a typo does not leave an app without a colour.
    @Test func themeCoversTheStandard() {
        let kinds = ["primary", "secondary", "tertiary", "inverse", "ghost", "info", "danger", "success", "warning", "disabled"]
        let names = ["background", "text", "border"].flatMap { group in kinds.map { "--color-\(group)-\($0)" } }
        for name in names { #expect(AppTheme.variables[name] != nil, "\(name)") }
        #expect(AppTheme.variables.values.allSatisfy { !$0.contains(";") && !$0.contains("<") })
    }

    /// A page without network gets the letters of the interface from its own origin, and nothing else from there.
    @Test func everyFontThatPagesAskForIsServed() {
        let asked = AppTheme.baseStyle.matches(of: /url\((\/nocthly\/[^)]+)\)/).map { String($0.1) }
        #expect(asked.count == 4 && Set(asked) == Set(AppTheme.fonts.keys))
        #expect(AppTheme.fonts.values.allSatisfy { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) })
    }

    /// The web view is not see-through, and what is behind a page must not be white in a black panel.
    @Test func aPageStandsOnTheBlackOfThePanel() {
        #expect(AppTheme.ground == AppTheme.css(NTheme.Palette.panel))
        #expect(AppTheme.baseStyle.contains("background:\(AppTheme.ground)"))
    }

    @Test func scriptsTalkToTheHandlersThatExist() {
        #expect(AppScripts.controls.contains("messageHandlers?.\(AppScripts.controlsHandlerName)"))
    }
}
