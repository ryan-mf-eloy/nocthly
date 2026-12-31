import Foundation

/// What is known of a call that was noticed, besides the app it is in.
public struct CallDetails: Hashable, Sendable {
    /// In a browser, with the name of the service in place of the browser when the calendar tells which one it is.
    public var call: DetectedMeeting
    /// The event of the calendar the call belongs to. `nil` when nothing says so for sure.
    public var event: CalendarEvent?
    /// The same call dropped and came back, so the person already knows of it.
    public var isReturning: Bool

    public init(call: DetectedMeeting, event: CalendarEvent? = nil, isReturning: Bool = false) {
        self.call = call
        self.event = event
        self.isReturning = isReturning
    }
}

extension DetectedMeeting {
    /// The call is in a page, and the app says nothing about whose service it is.
    public var isInBrowser: Bool {
        let bundle = bundleID.lowercased()
        return Self.browsers.contains { bundle.hasPrefix($0) }
    }

    /// How their bundle ids start.
    private static let browsers = [
        "com.apple.safari", "org.mozilla.", "com.google.chrome", "com.microsoft.edgemac", "com.brave.browser", "company.thebrowser.",
        "com.vivaldi.vivaldi", "com.operasoftware.opera", "org.chromium.",
    ]

    /// The same call with the service its event leads to in place of the browser. The detector does the same when it can
    /// read the titles of the windows, and then it knows better.
    public func named(by event: CalendarEvent?) -> DetectedMeeting {
        guard isInBrowser, !MeetingLink.isService(appName), let service = event?.joinURL.flatMap({ MeetingLink.service(of: $0) }) else { return self }
        var call = self
        call.appName = service
        return call
    }
}
