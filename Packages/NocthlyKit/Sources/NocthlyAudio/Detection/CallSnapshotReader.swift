import AppKit
import CoreGraphics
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

    /// The meeting's name, when the person already allowed Screen Recording. Never asks for it.
    static func title(of meeting: DetectedMeeting) -> String? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: meeting.bundleID).map(\.processIdentifier))
        guard !pids.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                  as? [[String: Any]]
        else { return nil }
        let titles = windows.compactMap { window -> String? in
            guard let pid = window[kCGWindowOwnerPID as String] as? Int32, pids.contains(pid),
                  window[kCGWindowLayer as String] as? Int == 0
            else { return nil }
            return window[kCGWindowName as String] as? String
        }
        return MeetingTitle.find(
            in: titles, appName: meeting.appName,
            isBrowser: MeetingApps.browsers.contains { $0.bundleID == meeting.bundleID }
        )
    }
}
