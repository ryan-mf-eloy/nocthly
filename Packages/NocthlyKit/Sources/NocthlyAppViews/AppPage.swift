import AppKit
import Foundation
import NocthlyCore

/// The web page an app lives in. A protocol so that the conversation with the app can be tested without WebKit.
protocol AppPage: AnyObject {
    var view: NSView { get }
    /// Where everything that happens in the page arrives.
    var onEvent: ((AppPageEvent) -> Void)? { get set }
    func load(_ resource: AppResource)
    /// Runs a script in the page's own world. `completion` is only called when the page is alive and well.
    func run(_ script: String, completion: @escaping @MainActor () -> Void)
    /// Ends the page for good. May be called more than once.
    func unload()
}

enum AppPageEvent: Equatable {
    /// From the app itself: JSON in a string, for the bridge.
    case message(String)
    /// From the script that keeps the page inside the panel.
    case notice(AppNotice)
    /// The page tried to go somewhere else.
    case link(URL)
    /// A click reached the page.
    case touched
    case loaded
    case failed(String)
    /// The process that ran the page is gone.
    case stopped
}

/// What the script in the isolated world tells: things only the page's own document knows.
nonisolated enum AppNotice: Equatable {
    /// The person clicked or typed inside the page.
    case attended
    case link(URL)
    /// The bottom edge of a list that is open over the page, 0 when it closes.
    case floating(Double)
    /// How tall the content is, for apps that never tell.
    case content(Double)
    /// Whether what is under the pointer scrolls up and down by itself.
    case scrolls(Bool)

    init?(json: String) {
        guard json.utf8.count < 16_384, let value = try? JSONValue(parsing: json) else { return nil }
        if value["attended"]?.boolValue == true {
            self = .attended
        } else if let text = value["link"]?.stringValue, let url = AppPolicy.link(text) {
            self = .link(url)
        } else if let height = value["floating"]?.doubleValue, height.isFinite, height >= 0 {
            self = .floating(height)
        } else if let height = value["content"]?.doubleValue, height.isFinite, height > 0 {
            self = .content(height)
        } else if let scrolls = value["scrolls"]?.boolValue {
            self = .scrolls(scrolls)
        } else {
            return nil
        }
    }
}

/// How long to wait before saying that something is wrong.
struct AppTiming: Sendable {
    /// For the page to show up at all.
    var load = Duration.seconds(12)
    /// A page that loaded but never introduced itself is shown as it is.
    var introduction = Duration.seconds(1.5)
    /// For an answer from a page that is already on screen.
    var answer = Duration.seconds(6)
    /// For the goodbye.
    var farewell = Duration.seconds(1)
}
