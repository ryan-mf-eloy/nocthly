import NocthlyCore

/// What the system says at one moment.
struct CallSnapshot: Sendable {
    struct Assertion: Hashable, Sendable {
        /// The app holding the power assertion.
        var bundleID: String
        var appName: String?
        var name: String
    }

    var processes: [AudioProcess] = []
    var assertions: [Assertion] = []
    var ownPID: Int32 = 0
    var ownBundleID: String?
}

/// Recognises a running call. Knows nothing about time; `CallDebouncer` does.
enum CallFinder {
    /// Chromium's name for "a page has a call open", in every browser and app built on it.
    static let peerConnectionAssertion = "WebRTC has active PeerConnections"

    /// - Parameter current: the call already announced. It wins while it lasts, and needs less evidence to go on.
    static func find(in snapshot: CallSnapshot, current: DetectedMeeting? = nil) -> DetectedMeeting? {
        let processes = relevant(in: snapshot)
        let connected = snapshot.assertions.filter { assertion in
            assertion.name.contains(peerConnectionAssertion)
                && assertion.bundleID != snapshot.ownBundleID && !MeetingApps.isIgnored(assertion.bundleID)
        }
        if let current, continues(current, processes: processes, connected: connected) { return current }

        for app in MeetingApps.native + MeetingApps.browsers where isInCall(app, processes: processes, connected: connected) {
            return DetectedMeeting(bundleID: app.bundleID, appName: app.name)
        }
        // Any other app built on Chromium that opens a peer connection.
        if let other = connected.first(where: { MeetingApps.app(for: $0.bundleID) == nil }) {
            return DetectedMeeting(bundleID: other.bundleID, appName: other.appName ?? other.bundleID)
        }
        return nil
    }

    /// Whether an app that may hold a call has the microphone. The rest of what makes it a call comes without notice.
    static func mayStart(in snapshot: CallSnapshot) -> Bool { relevant(in: snapshot).contains(where: \.isRunningInput) }

    private static func relevant(in snapshot: CallSnapshot) -> [AudioProcess] {
        snapshot.processes.filter { process in
            process.pid != snapshot.ownPID && !(process.bundleID.map(MeetingApps.isIgnored) ?? false)
        }
    }

    private static func isInCall(
        _ app: MeetingApp, processes: [AudioProcess], connected: [CallSnapshot.Assertion]
    ) -> Bool {
        if connected.contains(where: { app.includes($0.bundleID) }) { return true }
        let members = processes.filter { includes(app, $0) }
        guard members.contains(where: \.isRunningInput) else { return false }
        return switch app.signal {
        case .microphone: true
        case .microphoneAndSound: members.contains(where: \.isRunningOutput)
        case .peerConnection: false
        }
    }

    private static func continues(
        _ meeting: DetectedMeeting, processes: [AudioProcess], connected: [CallSnapshot.Assertion]
    ) -> Bool {
        guard let app = MeetingApps.app(for: meeting.bundleID) else {
            return connected.contains { $0.bundleID == meeting.bundleID }
        }
        if isInCall(app, processes: processes, connected: connected) { return true }
        // Some apps let go of the microphone while the person is muted; the others are still heard.
        // Not for browsers, where the sound may be any other tab.
        return MeetingApps.native.contains(app)
            && processes.contains { includes(app, $0) && ($0.isRunningInput || $0.isRunningOutput) }
    }

    private static func includes(_ app: MeetingApp, _ process: AudioProcess) -> Bool {
        [process.bundleID, process.owner].contains { $0.map(app.includes) ?? false }
    }
}
