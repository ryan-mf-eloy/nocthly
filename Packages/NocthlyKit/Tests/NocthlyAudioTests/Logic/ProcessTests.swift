import NocthlyCore
import Testing
@testable import NocthlyAudio

private func process(
    _ id: UInt32, _ bundleID: String?, owner: String? = nil, input: Bool = false, output: Bool = false
) -> AudioProcess {
    AudioProcess(id: id, pid: Int32(id) + 1_000, bundleID: bundleID, owner: owner, isRunningInput: input, isRunningOutput: output)
}

struct TapPlannerTests {
    private let ownPID: Int32 = 1_099

    @Test func hearsTheAppItsHelpersAndItsChildren() {
        let processes = [
            process(1, "com.google.Chrome"),
            process(2, "com.google.Chrome.helper"),
            process(3, "com.google.ChromeCanary"),
            process(4, "com.apple.WebKit.GPU", owner: "com.google.Chrome"),
            process(5, nil, owner: "com.google.Chrome.helper"),
            process(6, "com.spotify.client"),
        ]
        let planner = TapPlanner(app: "com.google.Chrome", ownPID: ownPID)
        #expect(planner.plan(for: processes) == .processes([1, 2, 4, 5]))
    }

    @Test func hearsTheDaemonThatCarriesFaceTime() {
        let processes = [process(1, "com.apple.FaceTime"), process(2, "com.apple.avconferenced")]
        #expect(TapPlanner(app: "com.apple.FaceTime", ownPID: ownPID).plan(for: processes) == .processes([1, 2]))
        #expect(TapPlanner(app: "us.zoom.xos", ownPID: ownPID).plan(for: processes) == .wait)
    }

    @Test func withoutAnAppHearsEverythingButItself() {
        let processes = [process(1, "us.zoom.xos"), process(99, "app.nocthly")]
        let planner = TapPlanner(app: nil, ownPID: ownPID)
        #expect(planner.plan(for: processes) == .everythingExcept([99]))
        #expect(planner.plan(for: []) == .everythingExcept([]))
    }

    @Test func ownSoundDoesNotCountAsPlaying() {
        let planner = TapPlanner(app: nil, ownPID: ownPID)
        #expect(!planner.isPlaying([process(99, "app.nocthly", output: true)]))
        #expect(planner.isPlaying([process(1, "com.spotify.client", output: true)]))
    }

    @Test func playingOnlyLeavesIdleHelpersOut() {
        var planner = TapPlanner(app: "com.google.Chrome", ownPID: ownPID)
        planner.onlyPlaying = true
        let helpers = [process(1, "com.google.Chrome"), process(2, "com.google.Chrome.helper", output: true)]
        #expect(planner.plan(for: helpers) == .processes([2]))
        #expect(planner.plan(for: [process(1, "com.google.Chrome")]) == .wait)
    }

    @Test func rebuildsOnlyForProcessesNotYetHeard() {
        #expect(TapPlanner.needsRebuild(from: .processes([1, 2]), to: .processes([1, 3])))
        #expect(!TapPlanner.needsRebuild(from: .processes([1, 2]), to: .processes([2])))
        #expect(!TapPlanner.needsRebuild(from: .processes([1]), to: .wait))
        #expect(TapPlanner.needsRebuild(from: .everythingExcept([]), to: .everythingExcept([99])))
        #expect(!TapPlanner.needsRebuild(from: .everythingExcept([99]), to: .everythingExcept([99])))
    }
}

struct CallFinderTests {
    private func snapshot(
        _ processes: [AudioProcess] = [], _ assertions: [CallSnapshot.Assertion] = []
    ) -> CallSnapshot {
        CallSnapshot(processes: processes, assertions: assertions, ownPID: 1_099, ownBundleID: "app.nocthly")
    }

    private func connection(_ bundleID: String, _ name: String? = nil) -> CallSnapshot.Assertion {
        .init(bundleID: bundleID, appName: name, name: CallFinder.peerConnectionAssertion)
    }

    @Test func nothingIsACall() {
        #expect(CallFinder.find(in: snapshot()) == nil)
        #expect(CallFinder.find(in: snapshot([process(1, "us.zoom.xos", output: true)])) == nil)
    }

    @Test func meetingAppWithTheMicrophoneIsACall() {
        let found = CallFinder.find(in: snapshot([process(1, "us.zoom.caphost", input: true)]))
        #expect(found == DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"))
    }

    @Test func voiceMessageIsNotACall() {
        let recording = process(1, "net.whatsapp.WhatsApp", input: true)
        #expect(CallFinder.find(in: snapshot([recording])) == nil)
        let call = process(1, "net.whatsapp.WhatsApp", input: true, output: true)
        #expect(CallFinder.find(in: snapshot([call]))?.appName == "WhatsApp")
    }

    @Test func browserNeedsAPeerConnection() {
        let microphone = process(1, "com.google.Chrome.helper", input: true)
        #expect(CallFinder.find(in: snapshot([microphone])) == nil)
        let found = CallFinder.find(in: snapshot([microphone], [connection("com.google.Chrome")]))
        #expect(found?.bundleID == "com.google.Chrome")
        let video = CallSnapshot.Assertion(bundleID: "com.google.Chrome", appName: nil, name: "Playing audio")
        #expect(CallFinder.find(in: snapshot([microphone], [video])) == nil)
    }

    @Test func safariIsFoundThroughItsMediaProcess() {
        let media = process(1, "com.apple.WebKit.GPU", owner: "com.apple.Safari", input: true)
        #expect(CallFinder.find(in: snapshot([media]))?.bundleID == "com.apple.Safari")
        let other = process(1, "com.apple.WebKit.GPU", owner: "com.example.reader", input: true)
        #expect(CallFinder.find(in: snapshot([other])) == nil)
    }

    @Test func faceTimeIsFoundThroughItsDaemon() {
        let daemon = process(1, "com.apple.avconferenced", input: true, output: true)
        #expect(CallFinder.find(in: snapshot([daemon]))?.bundleID == "com.apple.FaceTime")
    }

    @Test func ignoresItselfDictationAndRecorders() {
        let processes = [
            process(99, "us.zoom.xos", input: true),
            process(1, "com.superduper.superwhisper", input: true, output: true),
            process(2, "com.apple.corespeechd", input: true),
            process(3, "com.obsproject.obs-studio", input: true),
        ]
        let assertions = [connection("app.nocthly"), connection("com.loom.desktop.helper")]
        #expect(CallFinder.find(in: snapshot(processes, assertions)) == nil)
    }

    @Test func unknownAppWithAPeerConnectionIsACall() {
        let found = CallFinder.find(in: snapshot([], [connection("com.example.huddle", "Huddle")]))
        #expect(found == DetectedMeeting(bundleID: "com.example.huddle", appName: "Huddle"))
    }

    @Test func runningCallWinsOverANewOne() {
        let current = DetectedMeeting(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", title: "Design")
        let processes = [
            process(1, "us.zoom.xos", input: true),
            process(2, "com.tinyspeck.slackmacgap.helper", input: true, output: true),
        ]
        #expect(CallFinder.find(in: snapshot(processes), current: current) == current)
    }

    @Test func mutedCallGoesOnWhileTheOthersAreHeard() {
        let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")
        #expect(CallFinder.find(in: snapshot([process(1, "us.zoom.xos", output: true)]), current: zoom) == zoom)
        #expect(CallFinder.find(in: snapshot([process(1, "us.zoom.xos")]), current: zoom) == nil)
        // In a browser the sound may come from another tab.
        let safari = DetectedMeeting(bundleID: "com.apple.Safari", appName: "Safari")
        let video = process(1, "com.apple.WebKit.GPU", owner: "com.apple.Safari", output: true)
        #expect(CallFinder.find(in: snapshot([video]), current: safari) == nil)
    }
}

struct CallDebouncerTests {
    private let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")
    private let slack = DetectedMeeting(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack")

    @Test func startsAfterTwoSeconds() {
        var debouncer = CallDebouncer()
        #expect(debouncer.update(zoom, at: 0) == [])
        #expect(debouncer.nextDeadline(after: 0) == 2)
        #expect(debouncer.update(zoom, at: 1) == [])
        #expect(debouncer.update(zoom, at: 2) == [.started(zoom)])
        #expect(debouncer.update(zoom, at: 3) == [])
        #expect(debouncer.nextDeadline(after: 3) == nil)
    }

    @Test func shortUseOfTheMicrophoneIsNotAnnounced() {
        var debouncer = CallDebouncer()
        _ = debouncer.update(zoom, at: 0)
        #expect(debouncer.update(nil, at: 1) == [])
        #expect(debouncer.update(zoom, at: 2) == [])
        #expect(debouncer.update(zoom, at: 3) == [])
        #expect(debouncer.update(zoom, at: 4) == [.started(zoom)])
    }

    @Test func endsAfterSixSecondsAway() {
        var debouncer = CallDebouncer()
        _ = debouncer.update(zoom, at: 0)
        _ = debouncer.update(zoom, at: 2)
        #expect(debouncer.update(nil, at: 10) == [])
        #expect(debouncer.nextDeadline(after: 12) == 4)
        #expect(debouncer.update(zoom, at: 14) == [])
        #expect(debouncer.update(nil, at: 20) == [])
        #expect(debouncer.update(nil, at: 26) == [.ended])
        #expect(debouncer.current == nil)
    }

    @Test func switchingAppsEndsOneAndStartsTheOther() {
        var debouncer = CallDebouncer()
        _ = debouncer.update(zoom, at: 0)
        _ = debouncer.update(zoom, at: 2)
        #expect(debouncer.update(slack, at: 10) == [])
        #expect(debouncer.update(slack, at: 16) == [.ended, .started(slack)])
    }
}

struct CallPaceTests {
    private func snapshot(_ processes: AudioProcess...) -> CallSnapshot {
        CallSnapshot(processes: processes, ownPID: 1_099, ownBundleID: "app.nocthly")
    }

    @Test func sleepsWhileNothingHappens() {
        var pace = CallPace()
        #expect(pace.pause(at: 0, isLikely: false, deadline: nil) == 3)
        #expect(pace.pause(at: 9, isLikely: false, deadline: nil) == nil)
        pace.somethingChanged(at: 100)
        #expect(pace.pause(at: 100, isLikely: false, deadline: nil) == 3)
        #expect(pace.pause(at: 109, isLikely: false, deadline: nil) == nil)
    }

    @Test func looksOftenDuringACall() {
        let pace = CallPace()
        #expect(pace.pause(at: 500, isLikely: true, deadline: nil) == 3)
        #expect(pace.pause(at: 500, isLikely: true, deadline: 2) == 2)
        #expect(pace.pause(at: 500, isLikely: false, deadline: 4) == 4)
    }

    /// The browser's own word about the call comes later, and nothing announces it.
    @Test func aMicrophoneInUseMayBecomeACall() {
        #expect(CallFinder.mayStart(in: snapshot(process(1, "com.google.Chrome.helper", input: true))))
        #expect(!CallFinder.mayStart(in: snapshot(process(1, "com.google.Chrome.helper", output: true))))
        #expect(!CallFinder.mayStart(in: snapshot(process(1, "com.apple.corespeechd", input: true), process(99, "app.nocthly", input: true))))
    }

    @Test func aCallIsFollowedUntilItsEndIsKnown() {
        let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")
        var debouncer = CallDebouncer()
        #expect(!debouncer.isFollowing)
        _ = debouncer.update(zoom, at: 0)
        #expect(debouncer.isFollowing)
        _ = debouncer.update(zoom, at: 2)
        _ = debouncer.update(nil, at: 3)
        #expect(debouncer.isFollowing)
        _ = debouncer.update(nil, at: 9)
        #expect(!debouncer.isFollowing)
    }
}

struct MeetingTitleTests {
    @Test(arguments: [
        ("Weekly sync | Microsoft Teams", "Microsoft Teams", "Weekly sync"),
        ("Revisão do roadmap - Zoom", "Zoom", "Revisão do roadmap"),
        ("Design – Huddle", "Slack", "Design"),
    ])
    func dropsTheAppName(title: String, app: String, expected: String) {
        #expect(MeetingTitle.find(in: [title], appName: app, isBrowser: false) == expected)
    }

    @Test func skipsWindowsThatNameNoMeeting() {
        #expect(MeetingTitle.find(in: ["Zoom Meeting", "Zoom Workplace", ""], appName: "Zoom", isBrowser: false) == nil)
        #expect(MeetingTitle.find(in: ["Zoom Workplace", "Planning"], appName: "Zoom", isBrowser: false) == "Planning")
    }

    @Test func browserWindowNeedsAMeetingService() {
        let titles = ["Inbox (3) - person@example.com - Gmail", "Meet - Planning Q1 - Google Chrome"]
        #expect(MeetingTitle.find(in: titles, appName: "Google Chrome", isBrowser: true) == "Planning Q1")
        #expect(MeetingTitle.find(in: [titles[0]], appName: "Google Chrome", isBrowser: true) == nil)
        #expect(MeetingTitle.find(in: ["Meet - abc-defg-hij"], appName: "Google Chrome", isBrowser: true) == nil)
        #expect(MeetingTitle.find(in: ["Team meetings: a guide"], appName: "Safari", isBrowser: true) == nil)
    }

    @Test(arguments: [
        ("Meet - abc-defg-hij - Google Chrome", "Google Meet"), ("Weekly – Google Meet", "Google Meet"), ("Weekly | Microsoft Teams", "Microsoft Teams"),
        ("Weekly - Zoom", "Zoom"), ("Meet the team - Example", nil), ("Notes about Zoom - Google Docs", nil), ("", nil),
    ])
    func aBrowserHasTheNameOfTheService(title: String, service: String?) {
        #expect(MeetingTitle.service(in: ["Inbox - Gmail", title]) == service)
    }
}

struct ProcessOwnerTests {
    /// Safari (10) with a web page, Zoom (20) with a helper, a terminal (30) with a shell and a program.
    private func owner(responsible: [Int32: Int32]? = [12: 10]) -> ProcessOwner {
        let paths: [Int32: String] = [
            10: "/Applications/Safari.app", 12: "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.GPU.xpc",
            20: "/Applications/zoom.us.app", 21: "/Applications/zoom.us.app/Contents/Frameworks/caphost.app",
            30: "/System/Applications/Utilities/Terminal.app", 31: "/bin/zsh", 32: "/opt/homebrew/bin/ffmpeg",
        ]
        let apps: [Int32: String] = [10: "com.apple.Safari", 20: "us.zoom.xos", 30: "com.apple.Terminal"]
        let bundles = [
            "/Applications/Safari.app": "com.apple.Safari", "/Applications/zoom.us.app": "us.zoom.xos",
            "/System/Applications/Utilities/Terminal.app": "com.apple.Terminal",
        ]
        let parents: [Int32: Int32] = [10: 1, 12: 1, 20: 1, 21: 1, 30: 1, 31: 30, 32: 31]
        var owner = ProcessOwner(path: { paths[$0] }, bundleID: { bundles[$0] }, parent: { parents[$0] }, app: { apps[$0] })
        if let responsible { owner.responsible = { responsible[$0] } }
        return owner
    }

    @Test func documentedWaysNameTheAppOfHelpersAndChildren() {
        let owner = owner(responsible: [:])
        #expect(owner.find(for: 20, "us.zoom.xos") == "us.zoom.xos")
        #expect(owner.find(for: 21, "us.zoom.caphost") == "us.zoom.xos")
        #expect(owner.find(for: 32, nil) == "com.apple.Terminal")
        #expect(owner.find(for: 12, "com.apple.WebKit.GPU") == nil)
    }

    @Test func theServiceOfAWebPageIsAskedOfMacOS() {
        #expect(owner().find(for: 12, "com.apple.WebKit.GPU") == "com.apple.Safari")
    }

    @Test func whenMacOSNoLongerTellsAWebPageIsSafaris() {
        #expect(owner(responsible: nil).find(for: 12, "com.apple.WebKit.GPU") == "com.apple.Safari")
        #expect(owner(responsible: nil).find(for: 99, "com.apple.audio.something") == nil)
    }

    @Test func theOutermostAppCounts() {
        #expect(ProcessOwner.outermostApp(of: "/Applications/A.app/Contents/Frameworks/B.app/Contents/MacOS/B") == "/Applications/A.app")
        #expect(ProcessOwner.outermostApp(of: "/usr/libexec/avconferenced") == nil)
    }
}
