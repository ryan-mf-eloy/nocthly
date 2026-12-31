import AppKit
import Foundation
import IOKit
import IOKit.pwr_mgt
import NocthlyCore

/// Reads what the system knows about running calls.
struct CallSnapshotReader: Sendable {
    private var processes = ProcessReader()

    mutating func read() -> CallSnapshot {
        CallSnapshot(
            processes: processes.read(), assertions: Self.peerConnections(),
            ownPID: ProcessInfo.processInfo.processIdentifier, ownBundleID: Bundle.main.bundleIdentifier
        )
    }

    /// Apps keeping the Mac awake because of a call.
    private static func peerConnections() -> [CallSnapshot.Assertion] {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let list = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return [] }
        return list.compactMap { pid, assertions in
            let names = assertions.compactMap { $0["AssertName"] as? String }
            guard let name = names.first(where: { $0.contains(CallFinder.peerConnectionAssertion) }),
                  let app = NSRunningApplication(processIdentifier: pid.int32Value),
                  let bundleID = app.bundleIdentifier
            else { return nil }
            return CallSnapshot.Assertion(bundleID: bundleID, appName: app.localizedName, name: name)
        }
    }

    /// The meeting with its name, and in a browser with its service in place of the browser, when the person already
    /// allowed Screen Recording. Never asks for it.
    static func named(_ meeting: DetectedMeeting) -> DetectedMeeting {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: meeting.bundleID).map(\.processIdentifier))
        // Without the permission the titles are simply not there.
        let titles = ScreenWindow.onScreen().filter { $0.layer == 0 && pids.contains($0.owner) }.map(\.title).filter { !$0.isEmpty }
        let isBrowser = MeetingApps.browsers.contains { $0.bundleID == meeting.bundleID }
        var named = meeting
        named.title = MeetingTitle.find(in: titles, appName: meeting.appName, isBrowser: isBrowser)
        if isBrowser, let service = MeetingTitle.service(in: titles) { named.appName = service }
        return named
    }
}
