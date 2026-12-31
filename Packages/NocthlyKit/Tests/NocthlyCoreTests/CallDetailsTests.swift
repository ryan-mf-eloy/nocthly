import Foundation
import Testing
@testable import NocthlyCore

struct CallServiceNameTests {
    @Test func everyBrowserIsOne() {
        for id in ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "company.thebrowser.Browser", "com.microsoft.edgemac"] {
            #expect(DetectedMeeting(bundleID: id, appName: "").isInBrowser, "\(id)")
        }
        #expect(!DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom").isInBrowser && !DetectedMeeting(bundleID: "com.apple.FaceTime", appName: "FaceTime").isInBrowser)
    }

    @Test func onlyABrowserTakesTheNameOfTheEvent() {
        let event = CalendarEvent(id: "1", title: "Review", start: .now, end: .now, joinURL: URL(string: "https://meet.google.com/abc"))
        #expect(DetectedMeeting(bundleID: "com.apple.Safari", appName: "Safari").named(by: event).appName == "Google Meet")
        #expect(DetectedMeeting(bundleID: "com.apple.Safari", appName: "Zoom").named(by: event).appName == "Zoom")
        #expect(DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom").named(by: event).appName == "Zoom")
        #expect(DetectedMeeting(bundleID: "com.apple.Safari", appName: "Safari").named(by: nil).appName == "Safari")
    }

    @Test func aLinkIsKnownByItsHost() throws {
        #expect(MeetingLink.service(of: try #require(URL(string: "https://acme.zoom.us/j/1"))) == "Zoom")
        #expect(MeetingLink.service(of: try #require(URL(string: "https://zoom.us.example.com/j/1"))) == nil)
    }
}
