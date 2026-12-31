import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDemo
import Testing
@testable import CaptureFeature

@MainActor
@Suite struct CaptureFlowTests {
    /// A flow with every neighbour replaced.
    @MainActor
    final class Bench {
        /// The general folder, and this Mac for when it is not there.
        let folder = TemporaryFolder(), mac = TemporaryFolder()
        let capture: FakeCapture
        let stage = FakeStage()
        let system = FakeSystem()
        let notch = NotchModel()
        let settings = SettingsStore(fileURL: nil)
        let captures = DemoCaptures()
        let permissions: FakePermissions
        let copied = MutexBox<[URL]>([])
        let pauses = MutexBox<[Duration]>([])
        let drafts = CaptureDrafts()
        let defaults = UserDefaults(suiteName: "capture-flow-\(UUID().uuidString)") ?? .standard
        let flow: CaptureFlow

        init(screen: PermissionStatus = .granted, repository: (any CapturesRepository)? = nil, holdsPauses: Bool = false, isInCall: Bool = false,
             recovered: [CaptureItem] = []) {
            capture = FakeCapture(mac: mac.url) { [reader = settings.reader] in reader().storageFolder }
            settings.settings.storage.folder = folder.url
            permissions = FakePermissions(screen: screen)
            var services = AppServices.demo()
            services.capture = capture
            services.system = system
            services.captures = repository ?? captures
            services.permissions = permissions
            services.meetingControl = FakeCall(isRunning: isInCall)
            capture.state.withLock { $0.recovered = recovered }
            var dependencies = CaptureFlow.Dependencies()
            let pauses = pauses
            dependencies.pause = { duration in
                pauses.withLock { $0.append(duration) }
                while holdsPauses, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            }
            let copied = copied
            dependencies.copyFiles = { urls in copied.withLock { $0 += urls } }
            dependencies.defaults = defaults
            dependencies.drafts = drafts
            dependencies.clipboard = system.makeClipboard()
            flow = CaptureFlow(services: services, settings: settings, notch: notch, stage: stage, dependencies: dependencies)
            flow.start()
        }

        var peek: Peek? { notch.state.peeks.last }
        var actions: [CapturePeeks.ActionID] { peek?.actions.compactMap { CapturePeeks.ActionID(rawValue: $0.id) } ?? [] }

        func choosing() async throws -> RegionPickerModel {
            #expect(await eventually { flow.phase == .choosing })
            return try #require(flow.picker)
        }

        func drawArea() async throws {
            let picker = try await choosing()
            picker.pointer(.down, at: CGPoint(x: 100, y: 100))
            picker.pointer(.dragged, at: CGPoint(x: 300, y: 250))
            picker.pointer(.up, at: CGPoint(x: 300, y: 250))
        }

        func startRecording() async throws {
            flow.beginRecording()
            try await drawArea()
            flow.picker?.confirm()
            #expect(await eventually { flow.isRecording })
        }

        /// Something in its place that no file can go into.
        func breakFolder(_ url: URL) throws {
            try FileManager.default.removeItem(at: url)
            try Data().write(to: url)
        }

        func press(_ id: CapturePeeks.ActionID) throws {
            let peek = try #require(peek)
            let action = try #require(peek.actions.first { $0.id == id.rawValue })
            #expect(flow.perform(action, on: peek))
        }
    }

    static let area = CaptureTarget.region(displayID: 1, rect: CGRect(x: 100, y: 100, width: 200, height: 150))

    // MARK: Screenshot

    @Test func aScreenshotIsSavedCopiedAndShown() async throws {
        let bench = Bench()
        bench.flow.beginScreenshot()
        try await bench.drawArea()

        #expect(await eventually { bench.peek != nil })
        #expect(bench.capture.state.withLock(\.stills).contains(Self.area))
        #expect(!bench.stage.showsOverlays)
        #expect(bench.flow.phase == .idle)
        #expect(bench.system.images.count == 1)
        #expect(bench.stage.editors.isEmpty)
        let item = try #require(bench.captures.captures(limit: 10).first)
        #expect(CaptureStore.exists(item.fileURL))
        #expect(bench.peek?.picture?.url == item.fileURL)
        #expect(bench.peek?.route == .captures(capture: item.id))
        #expect(bench.actions == [.open, .text, .ask])
        #expect(bench.peek?.actions.allSatisfy { $0.symbol != nil } == true)
        try bench.press(.open)
        #expect(bench.stage.editors == [item.id])
    }

    @Test func whoPrefersTheEditorGetsItInstead() async throws {
        let bench = Bench()
        bench.settings.settings.capture.opensEditor = true
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { !bench.stage.editors.isEmpty && !bench.system.images.isEmpty })
        #expect(bench.peek == nil, "the editor is the confirmation")
    }

    @Test func copyIsOfferedWhenItWasNotAutomatic() async throws {
        let bench = Bench()
        bench.settings.settings.capture.copiesToClipboard = false
        bench.flow.beginScreenshot()
        try await bench.drawArea()

        #expect(await eventually { bench.peek != nil })
        #expect(bench.system.images.isEmpty)
        #expect(bench.actions == [.copy, .open, .text, .ask])
        try bench.press(.copy)
        #expect(await eventually { bench.system.images.count == 1 })
    }

    @Test func theTextGoesStraightToTheClipboard() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.text = "Fatura de maio\nTotal 14.150" }
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        try bench.press(.text)
        #expect(await eventually { !bench.system.texts.isEmpty })
        #expect(bench.system.texts == ["Fatura de maio\nTotal 14.150"])
        #expect(await eventually { bench.peek?.message == "Fatura de maio Total 14.150" })
    }

    @Test func theNoticeHandsTheImageToTheAssistant() async throws {
        let bench = Bench()
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        try bench.press(.ask)
        #expect(await eventually { bench.notch.state.route == .assistant(conversation: nil) && bench.notch.state.isExpanded })
    }

    @Test func theLastWayToCaptureIsRemembered() async throws {
        let bench = Bench()
        #expect(CaptureStart.last(in: bench.defaults) == nil)
        bench.flow.beginScreenshot(.screen)
        try await bench.choosing().confirm()
        #expect(CaptureStart.last(in: bench.defaults) == .screen)
        #expect(CaptureStart.ordered(last: .screen) == [.screen, .area, .window, .record])
        #expect(bench.defaults.integer(forKey: RegionPickerModel.capturesKey) == 1)
    }

    @Test func windowAndScreenModes() async throws {
        let bench = Bench()
        let window = CapturableWindow(id: 7, title: "Notas", appName: "Notas", bundleID: "a", frame: CGRect(x: 100, y: 100, width: 300, height: 300))
        bench.capture.state.withLock { $0.windows = .success([window]) }
        bench.flow.beginScreenshot(.window)
        let picker = try await bench.choosing()
        picker.pointer(.moved, at: CGPoint(x: 200, y: 200))
        picker.pointer(.down, at: CGPoint(x: 200, y: 200))
        picker.pointer(.up, at: CGPoint(x: 200, y: 200))
        #expect(await eventually { bench.capture.state.withLock(\.stills).contains(.window(id: 7)) })
        #expect(await eventually { bench.flow.phase == .idle })

        bench.flow.beginScreenshot(.screen)
        let second = try await bench.choosing()
        second.confirm()
        #expect(await eventually { bench.captures.captures(limit: 10).count == 2 })
    }

    @Test func thePanelStepsAsideAndComesBackOnCancel() async throws {
        let bench = Bench()
        bench.notch.send(.open(.captures(capture: nil)))
        bench.notch.isPinned = true
        bench.flow.beginScreenshot()
        let picker = try await bench.choosing()
        #expect(!bench.notch.state.isExpanded)

        picker.press(.cancel)
        #expect(bench.flow.phase == .idle)
        #expect(!bench.stage.showsOverlays)
        #expect(bench.notch.state.phase == .expanded(.captures(capture: nil)))
        #expect(bench.notch.isPinned)
        #expect(bench.captures.captures(limit: 10).isEmpty)
    }

    @Test func thePanelComesBackAfterAScreenshot() async throws {
        let bench = Bench()
        bench.notch.send(.open(.assistant(conversation: nil)))
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.notch.state.isExpanded && bench.peek != nil })
        #expect(bench.notch.state.route == .assistant(conversation: nil))
        #expect(bench.notch.state.notice?.picture != nil, "the notice drops inside the panel")
    }

    @Test func theLibraryShowsTheNewPictureByItself() async throws {
        let bench = Bench()
        bench.notch.send(.open(.captures(capture: nil)))
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.notch.state.isExpanded && bench.system.images.count == 1 })
        #expect(bench.flow.phase == .idle)
        #expect(bench.peek == nil)
    }

    @Test func panicDoesNotBringThePanelBack() async throws {
        let bench = Bench()
        bench.notch.send(.open(.home))
        bench.flow.beginScreenshot()
        _ = try await bench.choosing()
        bench.notch.send(.panic)
        bench.flow.cancel(restoresPanel: false)
        #expect(bench.notch.state.phase == .disguised)
        #expect(!bench.stage.showsOverlays)
    }

    @Test func panicWhileThePictureIsTakenDoesNotBringThePanelBackEither() async throws {
        let bench = Bench()
        bench.settings.settings.capture.opensEditor = false
        bench.capture.state.withLock { $0.holdsStills = true }
        bench.notch.send(.open(.home))
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(bench.flow.phase == .capturing)
        bench.flow.cancel(restoresPanel: false)
        bench.capture.state.withLock { $0.holdsStills = false }
        #expect(await eventually { bench.flow.phase == .idle && bench.captures.captures(limit: 1).count == 1 })
        #expect(!bench.notch.state.isExpanded)
    }

    @Test func theShortcutTwiceCancelsAndTheOtherOneSwitches() async throws {
        let bench = Bench()
        bench.flow.beginScreenshot()
        let picker = try await bench.choosing()
        bench.flow.toggleRecording()
        #expect(picker.purpose == .recording)
        #expect(bench.flow.phase == .choosing)
        bench.flow.toggleRecording()
        #expect(bench.flow.phase == .idle)
    }

    @Test func aFailedCaptureSaysWhy() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.still = .failure(.windowUnavailable) }
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.peek?.message == CaptureError.windowUnavailable.errorDescription)
        #expect(bench.flow.phase == .idle)
        #expect(!bench.stage.showsOverlays)
    }

    @Test func aMissingFolderFallsBackToTheStandardOne() async throws {
        let bench = Bench()
        let file = bench.folder.url.appending(path: "not-a-folder")
        try Data().write(to: file)
        bench.settings.settings.capture.folder = file.appending(path: "inside")
        bench.settings.settings.capture.opensEditor = false
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        let item = try #require(bench.captures.captures(limit: 1).first)
        #expect(item.fileURL.path.contains(bench.folder.url.lastPathComponent))
        #expect(bench.actions == [.reveal])
        #expect(bench.capture.fallbacks.withLock { $0 } == 0, "the general folder is fine")
    }

    @Test func aDriveThatIsGoneIsToldOnce() async throws {
        let bench = Bench()
        try bench.breakFolder(bench.folder.url)
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.captures.captures(limit: 1).first?.fileURL.path.contains(bench.mac.url.lastPathComponent) == true)
        #expect(bench.capture.fallbacks.withLock { $0 } == 1)
        #expect(bench.actions == [.open, .text, .ask], "the app tells about the folder already")
    }

    @Test func capturesGoToTheGeneralFolderUnlessTheyHaveTheirOwn() async throws {
        let bench = Bench()
        let general = TemporaryFolder(), own = TemporaryFolder()
        bench.settings.settings.storage.folder = general.url
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.captures.captures(limit: 9).count == 1 })
        #expect(bench.captures.captures(limit: 1).first?.fileURL.path.contains(general.url.lastPathComponent) == true)
        #expect(await eventually { bench.flow.phase == .idle })

        bench.settings.settings.capture.folder = own.url
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.captures.captures(limit: 9).count == 2 })
        #expect(bench.captures.captures(limit: 9).contains { $0.fileURL.deletingLastPathComponent().lastPathComponent == own.url.lastPathComponent })
    }

    @Test func aMissingFolderDoesNotReopenThePanelLater() async throws {
        let bench = Bench()
        bench.notch.send(.open(.assistant(conversation: nil)))
        let file = bench.folder.url.appending(path: "not-a-folder")
        try Data().write(to: file)
        bench.settings.settings.capture.folder = file.appending(path: "inside")
        bench.settings.settings.capture.opensEditor = true
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        #expect(!bench.notch.state.isExpanded)

        bench.settings.settings.capture.folder = nil
        bench.settings.settings.capture.opensEditor = false
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.captures.captures(limit: 9).count == 2 && bench.actions.contains(.open) })
        #expect(!bench.notch.state.isExpanded, "the panel of the first capture is not remembered by the second")
    }

    @Test func thePanelStaysAwayFromTheNextCapture() async throws {
        // The first one is still being kept when the second begins.
        let slow = SlowCaptures()
        let bench = Bench(repository: slow)
        bench.notch.send(.open(.assistant(conversation: nil)))
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.flow.phase == .idle })
        bench.flow.beginScreenshot(.window)
        _ = try await bench.choosing()
        slow.isHeld.withLock { $0 = false }
        #expect(await eventually { bench.peek != nil })
        #expect(!bench.notch.state.isExpanded)
        #expect(bench.stage.showsOverlays)
        bench.flow.cancel()
        #expect(bench.notch.state.isExpanded, "and comes back after it")
    }

    @Test func aSlowPictureDoesNotKeepTheOverlayUp() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.holdsStills = true }
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { !bench.stage.showsOverlays })
        #expect(bench.flow.phase == .capturing)
        bench.capture.state.withLock { $0.holdsStills = false }
        #expect(await eventually { bench.captures.captures(limit: 1).count == 1 })
    }

    @Test func aPictureThatCannotBeSavedGoesToTheClipboard() async throws {
        let bench = Bench()
        try bench.breakFolder(bench.folder.url)
        try bench.breakFolder(bench.mac.url)
        bench.settings.settings.capture.copiesToClipboard = false
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.system.images.count == 1)
        #expect(bench.stage.editors.isEmpty)
        #expect(bench.captures.captures(limit: 10).isEmpty)
    }

    @Test func aBrokenHistoryDoesNotStopTheCapture() async throws {
        let bench = Bench(repository: FailingCaptures())
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.peek?.picture != nil })
        let files = try FileManager.default.subpathsOfDirectory(atPath: bench.folder.url.path(percentEncoded: false))
        #expect(files.count { $0.hasSuffix(".png") } == 1)
    }

    @Test func theWordsArriveLater() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.text = "Fatura de maio" }
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.captures.captures(limit: 1).first?.recognizedText == "Fatura de maio" })
    }

    // MARK: Permission and displays

    @Test(arguments: [PermissionStatus.denied, .notDetermined])
    func withoutPermissionItExplainsAndOffersSettings(status: PermissionStatus) async throws {
        let bench = Bench(screen: status)
        bench.notch.send(.open(.captures(capture: nil)))
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.stage.overlays == 0)
        #expect(bench.flow.phase == .idle)
        #expect(bench.actions == [.allowScreen, .pickWithSystem])
        guard case .peek = bench.notch.state.phase else {
            Issue.record("the notice must not hide behind the panel")
            return
        }
        try bench.press(.allowScreen)
        #expect(await eventually { bench.permissions.requested.withLock(\.count) == 1 })
        #expect(bench.permissions.requested.withLock(\.first) == .screenRecording)
    }

    // MARK: The picker of macOS

    @Test func withoutPermissionThePickerOfMacOSTakesTheScreenshot() async throws {
        let bench = Bench(screen: .denied)
        bench.capture.state.withLock { $0.picked = .success(.window(id: 7)) }
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.actions.contains(.pickWithSystem) })
        try bench.press(.pickWithSystem)
        #expect(await eventually { bench.captures.captures(limit: 9).count == 1 && bench.flow.phase == .idle })
        #expect(bench.capture.state.withLock(\.stills) == [.window(id: 7)])
        #expect(bench.permissions.requested.withLock(\.count) == 0)
        #expect(bench.stage.overlays == 0)
    }

    @Test func withoutPermissionThePickerOfMacOSRecords() async throws {
        let bench = Bench(screen: .denied)
        bench.capture.state.withLock { $0.picked = .success(.display(id: 1)) }
        bench.flow.beginRecording()
        #expect(await eventually { bench.actions.contains(.pickWithSystem) })
        try bench.press(.pickWithSystem)
        #expect(await eventually { bench.flow.isRecording && bench.flow.phase == .idle })
        #expect(bench.capture.state.withLock(\.started) == [.display(id: 1)])
    }

    @Test func choosingNothingInThePickerEndsThere() async throws {
        let bench = Bench(screen: .denied)
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.actions.contains(.pickWithSystem) })
        try bench.press(.pickWithSystem)
        #expect(await eventually { bench.capture.state.withLock(\.picks) == 1 && bench.flow.phase == .idle })
        #expect(bench.capture.state.withLock(\.stills) == [])
    }

    @Test func inAMeetingItWarnsBeforeThePickerShows() async throws {
        let bench = Bench(screen: .denied, isInCall: true)
        bench.capture.state.withLock { $0.picked = .success(.window(id: 7)) }
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.actions.contains(.pickWithSystem) })
        try bench.press(.pickWithSystem)
        #expect(await eventually { bench.actions == [.pickWithSystemAnyway] && bench.flow.phase == .idle })
        #expect(bench.capture.state.withLock(\.picks) == 0)
        try bench.press(.pickWithSystemAnyway)
        #expect(await eventually { bench.captures.captures(limit: 9).count == 1 })
    }

    @Test func aPickerThatDoesNotHelpIsNotOfferedAgain() async throws {
        let bench = Bench(screen: .denied)
        bench.capture.state.withLock {
            $0.picked = .success(.window(id: 7))
            $0.still = .failure(.screenPermissionDenied)
        }
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.actions.contains(.pickWithSystem) })
        try bench.press(.pickWithSystem)
        #expect(await eventually { bench.actions == [.allowScreen] && bench.flow.phase == .idle })
    }

    @Test func aPermissionRevokedMeanwhileIsNoticedToo() async throws {
        let bench = Bench(screen: .unknown)
        bench.capture.state.withLock { $0.windows = .failure(.screenPermissionDenied) }
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.actions.contains(.allowScreen))
    }

    @Test func theCaptureGoesOnOnceItIsAllowed() async throws {
        let bench = Bench(screen: .unknown)
        bench.capture.state.withLock { $0.windows = .failure(.screenPermissionDenied) }
        bench.flow.beginScreenshot(.window)
        #expect(await eventually { bench.actions.contains(.allowScreen) })
        bench.capture.state.withLock { $0.windows = .success([]) }
        try bench.press(.allowScreen)
        #expect(try await bench.choosing().mode == .window)
        #expect(bench.flow.picker?.purpose == .screenshot)
    }

    @Test func aRecordingGoesOnOnceTheScreenIsAllowed() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.start = .screenPermissionDenied }
        bench.flow.beginRecording()
        try await bench.drawArea()
        bench.flow.picker?.confirm()
        #expect(await eventually { bench.actions.contains(.allowScreen) && bench.flow.phase == .idle })
        try bench.press(.allowScreen)
        #expect(try await bench.choosing().purpose == .recording)
    }

    @Test func aRecordingGoesOnOnceTheMicrophoneIsAllowed() async throws {
        let bench = Bench()
        bench.settings.settings.capture.recordsMicrophone = true
        bench.capture.state.withLock { $0.start = .microphonePermissionDenied }
        bench.flow.beginRecording(.screen)
        _ = try await bench.choosing()
        bench.flow.picker?.confirm()
        #expect(await eventually { bench.actions.contains(.allowMicrophone) && bench.flow.phase == .idle })
        try bench.press(.allowMicrophone)
        let picker = try await bench.choosing()
        #expect(picker.purpose == .recording)
        #expect(picker.mode == .screen)
    }

    @Test func anAnswerDoesNotStopWhatThePersonBeganMeanwhile() async throws {
        let bench = Bench(screen: .unknown)
        bench.capture.state.withLock { $0.windows = .failure(.screenPermissionDenied) }
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.actions.contains(.allowScreen) })
        bench.capture.state.withLock { $0.windows = .success([]) }
        try bench.press(.allowScreen)
        bench.flow.beginScreenshot(.window)
        _ = try await bench.choosing()
        #expect(await eventually { bench.permissions.requested.withLock(\.count) == 1 })
        try await Task.sleep(for: .milliseconds(20))
        #expect(bench.flow.phase == .choosing)
        #expect(bench.flow.picker?.mode == .window)
    }

    @Test func anAreaCanBeCapturedWithoutTheListOfWindows() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.windows = .failure(.captureFailed("x")) }
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.captures.captures(limit: 1).count == 1 })
    }

    @Test func theOverlaysFollowTheDisplays() async throws {
        let bench = Bench()
        bench.notch.send(.open(.captures(capture: nil)))
        bench.flow.beginRecording(.window)
        _ = try await bench.choosing()
        bench.flow.displaysChanged()
        #expect(bench.stage.overlays == 1, "nothing changed")

        bench.stage.displays.append(CaptureDisplay(id: 2, frame: CGRect(x: 1000, y: 0, width: 800, height: 600), scale: 1))
        bench.flow.displaysChanged()
        let picker = try await bench.choosing()
        #expect(bench.stage.overlays == 2)
        #expect(picker.displays.count == 2)
        #expect(picker.mode == .window)
        #expect(picker.purpose == .recording)
        picker.press(.cancel)
        #expect(bench.notch.state.isExpanded, "the panel is still remembered")
    }

    @Test func withoutDisplaysItGivesUp() async throws {
        let bench = Bench()
        bench.stage.displays = []
        bench.flow.beginScreenshot()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.flow.phase == .idle)
        #expect(bench.stage.overlays == 0)
    }

    // MARK: Recording

    @Test func recordingWaitsForTheConfirmation() async throws {
        let bench = Bench()
        bench.settings.settings.capture.recordsMicrophone = true
        bench.flow.beginRecording()
        try await bench.drawArea()
        #expect(bench.flow.phase == .choosing)
        #expect(bench.capture.state.withLock(\.started).isEmpty)

        bench.flow.picker?.press(.confirm)
        #expect(await eventually { bench.flow.isRecording })
        #expect(bench.capture.state.withLock(\.started) == [Self.area])
        #expect(bench.capture.state.withLock(\.startSettings)?.recordsMicrophone == true)
        #expect(!bench.stage.showsOverlays)
        #expect(bench.flow.activity == .recording(startedAt: Date(timeIntervalSince1970: 1000)))
        #expect(await eventually { bench.flow.phase == .idle })
    }

    @Test func stoppingSavesTheVideoOnce() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        bench.capture.state.withLock { $0.stop = .success(item) }
        bench.flow.stopRecording()
        bench.flow.stopRecording()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.capture.state.withLock(\.stops) == 1)
        #expect(bench.captures.captures(limit: 10) == [item])
        #expect(bench.actions == [.open, .copy, .reveal])
        #expect(await eventually { !bench.flow.isRecording && !bench.flow.isFinishingRecording })
        #expect(bench.flow.activity == nil)

        try bench.press(.copy)
        #expect(await eventually { bench.copied.withLock(\.count) == 1 })
        try bench.press(.open)
        #expect(bench.notch.state.phase == .expanded(.captures(capture: item.id)))
    }

    @Test func theShortcutStopsTheRecording() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        bench.capture.state.withLock { $0.stop = .success(item) }
        bench.flow.toggleRecording()
        #expect(await eventually { bench.captures.captures(limit: 1).count == 1 })
    }

    @Test func aScreenshotCanBeTakenWhileRecording() async throws {
        let bench = Bench()
        try await bench.startRecording()
        #expect(await eventually { bench.flow.phase == .idle })
        bench.flow.beginScreenshot()
        let picker = try await bench.choosing()
        picker.choose(CapturePurpose.recording)
        #expect(picker.purpose == .screenshot, "only one recording at a time")
        try await bench.drawArea()
        #expect(await eventually { bench.captures.captures(limit: 1).count == 1 })
        #expect(bench.flow.isRecording)
    }

    @Test func theCountdownCanBeCancelled() async throws {
        let bench = Bench(holdsPauses: true)
        bench.flow.beginRecording()
        try await bench.drawArea()
        let picker = try #require(bench.flow.picker)
        picker.countsDown = true
        picker.confirm()
        #expect(await eventually { picker.step == .countdown(3, Self.area) })
        #expect(bench.flow.phase == .countdown)
        picker.press(.cancel)
        #expect(bench.flow.phase == .idle)
        #expect(!bench.stage.showsOverlays)
        try await Task.sleep(for: .milliseconds(30))
        #expect(bench.capture.state.withLock(\.started).isEmpty)
    }

    @Test func theCountdownLastsThreeSeconds() async throws {
        let bench = Bench()
        bench.flow.beginRecording()
        try await bench.drawArea()
        bench.flow.picker?.countsDown = true
        bench.flow.picker?.confirm()
        #expect(await eventually { bench.flow.isRecording })
        #expect(bench.pauses.withLock { $0 } == Array(repeating: .seconds(1), count: 3))
    }

    @Test func withoutTheMicrophoneItOffersToRecordAnyway() async throws {
        let bench = Bench()
        bench.settings.settings.capture.recordsMicrophone = true
        bench.capture.state.withLock { $0.start = .microphonePermissionDenied }
        bench.flow.beginRecording()
        try await bench.drawArea()
        bench.flow.picker?.confirm()
        #expect(await eventually { bench.peek != nil })
        #expect(bench.actions == [.recordWithoutMicrophone, .allowMicrophone])
        #expect(!bench.flow.isRecording)

        bench.capture.state.withLock { $0.start = nil }
        #expect(await eventually { bench.flow.phase == .idle })
        try bench.press(.recordWithoutMicrophone)
        #expect(await eventually { bench.flow.isRecording })
        #expect(bench.capture.state.withLock(\.startSettings)?.recordsMicrophone == false)
        #expect(bench.capture.state.withLock(\.started) == [Self.area, Self.area])
    }

    @Test func aRecordingStartsWithoutTheDrive() async throws {
        let bench = Bench()
        try bench.breakFolder(bench.folder.url)
        try await bench.startRecording()
        #expect(bench.capture.state.withLock(\.recordingFolder) == bench.mac.url)
        #expect(bench.capture.fallbacks.withLock { $0 } == 1)
        #expect(bench.peek == nil)
    }

    @Test func aRecordingStartsWithoutItsOwnFolder() async throws {
        let bench = Bench()
        let gone = bench.folder.url.appending(path: "not-a-folder")
        try Data().write(to: gone)
        bench.settings.settings.capture.folder = gone
        let item = try bench.folder.recording()
        try await bench.startRecording()
        #expect(bench.capture.state.withLock(\.recordingFolder)?.path.contains(bench.folder.url.lastPathComponent) == true)
        bench.capture.state.withLock { $0.stop = .success(item) }
        bench.flow.stopRecording()
        #expect(await eventually { bench.peek?.title == CapturePeeks.savedElsewhere(item).title && !bench.flow.isRecording })
        #expect(bench.settings.settings.capture.folder == gone, "it can come back")

        // The next one, with the folder back, has nothing to tell.
        try FileManager.default.removeItem(at: gone)
        try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        var next = try bench.folder.recording(named: "outra")
        next.fileURL = gone.appending(path: "outra.mp4")
        bench.capture.state.withLock { $0.stop = .success(next) }
        try await bench.startRecording()
        bench.flow.stopRecording()
        #expect(await eventually { bench.peek?.title == CapturePeeks.recording(next).title })
    }

    @Test func aFolderThatGoesAwayDuringTheRecordingIsTold() async throws {
        let bench = Bench()
        let own = bench.folder.url.appending(path: "own", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        bench.settings.settings.capture.folder = own
        try await bench.startRecording()
        let item = try bench.folder.recording()
        bench.capture.state.withLock { $0.stop = .success(item) }
        bench.flow.stopRecording()
        #expect(await eventually { bench.peek?.title == CapturePeeks.savedElsewhere(item).title })
    }

    @Test func whatACrashLeftIsKeptAndShown() async throws {
        let folder = TemporaryFolder()
        let items = [try folder.recording(named: "a"), try folder.recording(named: "b")]
        let bench = Bench(recovered: items)
        #expect(await eventually { bench.peek != nil })
        #expect(bench.peek?.title == CapturePeeks.recovered(items[1]).title)
        #expect(Set(bench.captures.captures(limit: 9).map(\.id)) == Set(items.map(\.id)))
        try bench.press(.open)
        #expect(bench.notch.state.phase == .expanded(.captures(capture: items[1].id)))
    }

    @Test func aRecordingThatEndsByItselfIsKeptAndExplained() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        let interruption = RecordingInterruption(reason: .sourceClosed, item: item)
        bench.capture.interruptions.send(interruption)
        #expect(await eventually { bench.peek != nil })
        #expect(bench.peek?.message == interruption.message)
        #expect(bench.captures.captures(limit: 10) == [item])

        // The person pressed stop in the same moment, and the service answers with the same video.
        bench.capture.state.withLock { $0.stop = .success(item) }
        bench.flow.stopRecording()
        #expect(await eventually { !bench.flow.isFinishingRecording })
        #expect(bench.notch.state.peeks.count == 1)
    }

    @Test func anInterruptionWithoutAVideoIsExplainedToo() async throws {
        let bench = Bench()
        try await bench.startRecording()
        bench.capture.interruptions.send(RecordingInterruption(reason: .permissionRevoked, item: nil))
        #expect(await eventually { bench.peek != nil })
        #expect(bench.actions.isEmpty)
        #expect(bench.captures.captures(limit: 10).isEmpty)
    }

    @Test func failuresToStartAndToStopAreTold() async throws {
        let bench = Bench()
        bench.capture.state.withLock { $0.start = .alreadyRecording }
        bench.flow.beginRecording()
        try await bench.drawArea()
        bench.flow.picker?.confirm()
        #expect(await eventually { bench.peek?.message == CaptureError.alreadyRecording.errorDescription })
        bench.capture.state.withLock { $0.start = nil }
        #expect(await eventually { bench.flow.phase == .idle })

        try await bench.startRecording()
        bench.capture.state.withLock { $0.stop = .failure(.emptyRecording) }
        bench.flow.stopRecording()
        #expect(await eventually { bench.peek?.message == CaptureError.emptyRecording.errorDescription })
    }

    @Test func quittingSavesTheRecording() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        bench.capture.state.withLock { $0.stop = .success(item) }
        await bench.flow.prepareToQuit()
        #expect(bench.captures.captures(limit: 10) == [item])
        let isHurried = bench.capture.state.withLock { $0.isHurried }
        #expect(isHurried, "macOS does not wait for the audio to be joined")
    }

    @Test func quittingWaitsForARecordingThatIsEndingByItself() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        bench.capture.states.send(.finishing)
        #expect(await eventually { bench.flow.recording == .finishing })
        #expect(bench.flow.isFinishingRecording, "the stop button has nothing to do any more")
        bench.capture.state.withLock { $0.stop = .success(item) }
        await bench.flow.prepareToQuit()
        #expect(bench.captures.captures(limit: 10) == [item])
    }

    @Test func anInterruptionIsExplainedOverTheHistoryToo() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        bench.notch.send(.open(.captures(capture: nil)))
        bench.capture.interruptions.send(RecordingInterruption(reason: .failed("x"), item: item))
        #expect(await eventually { bench.peek?.title == CapturePeeks.interrupted(.init(reason: .failed("x"), item: item)).title })
    }

    @Test func noNoticeOverTheHistory() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        try await bench.startRecording()
        bench.capture.state.withLock { $0.stop = .success(item) }
        bench.notch.send(.open(.captures(capture: nil)))
        bench.flow.stopRecording()
        #expect(await eventually { bench.captures.captures(limit: 1).count == 1 && !bench.flow.isFinishingRecording })
        #expect(bench.peek == nil)
    }

    // MARK: Editors and notices

    @Test func aClosedWindowLeavesADraft() async throws {
        let bench = Bench()
        bench.settings.settings.capture.opensEditor = true
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { !bench.stage.editors.isEmpty })
        let id = try #require(bench.stage.editors.first)
        let editor = try #require(bench.flow.editors[id])
        #expect(bench.flow.unsavedEditors == 0)
        editor.choose(.step)
        _ = editor.pointerDown(at: CGPoint(x: 10, y: 10))
        editor.pointerUp()
        #expect(bench.flow.unsavedEditors == 1)
        bench.flow.editorWindowClosed(id)
        #expect(bench.flow.editors.isEmpty)
        #expect(bench.drafts.contains(id))
        #expect(bench.flow.unsavedEditors == 1, "a draft is lost by quitting too")
        bench.flow.reviewDrafts()
        #expect(bench.notch.state.phase == .expanded(.captures(capture: id)))
    }

    @Test func quittingAsksAboutWhatIsOpenInThePanel() throws {
        let bench = Bench()
        let item = try bench.folder.screenshot(width: 400, height: 300)
        let model = AnnotationEditorModel(
            item: item, image: TestImage.captured(400, 300, scale: 1), services: .demo(), settings: bench.settings, notch: bench.notch,
            drafts: bench.drafts, memory: EditorMemory(defaults: nil)
        )
        bench.notch.send(.open(.captures(capture: item.id)))
        model.appear()
        #expect(bench.flow.unsavedEditors == 0)
        model.choose(.rectangle)
        _ = model.pointerDown(at: CGPoint(x: 50, y: 50))
        model.pointerDragged(to: CGPoint(x: 150, y: 120))
        model.pointerUp()
        #expect(bench.flow.unsavedEditors == 1)
        model.disappear()
        #expect(bench.flow.unsavedEditors == 1, "now it is a draft")
        bench.notch.send(.close)
        bench.flow.reviewDrafts()
        #expect(bench.notch.state.route == .captures(capture: item.id))
    }

    @Test func doneInTheWindowSaysThatTheImageIsReady() async throws {
        let bench = Bench()
        let item = try bench.folder.screenshot()
        bench.flow.openEditor(for: item)
        let editor = try #require(bench.flow.editors[item.id])
        await editor.load()
        await editor.finish()
        #expect(bench.stage.editors.isEmpty)
        #expect(bench.system.images.count == 1)
        #expect(bench.peek?.picture?.url == item.fileURL)
        #expect(bench.actions == [.text, .ask])
    }

    @Test func closingFromTheEditorClosesTheWindow() async throws {
        let bench = Bench()
        bench.settings.settings.capture.opensEditor = true
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { !bench.stage.editors.isEmpty })
        let id = try #require(bench.stage.editors.first)
        bench.flow.editors[id]?.close()
        #expect(bench.stage.editors.isEmpty)
        #expect(bench.flow.editors.isEmpty)
    }

    @Test func changesTakenBackInTheWindowLeaveNoDraft() async throws {
        let bench = Bench()
        let item = try bench.folder.screenshot()
        bench.flow.openEditor(for: item)
        let editor = try #require(bench.flow.editors[item.id])
        await editor.load()
        editor.choose(.step)
        _ = editor.pointerDown(at: CGPoint(x: 10, y: 10))
        editor.pointerUp()
        // The panel left this one when it handed the capture over to the window.
        editor.keepDraft()
        #expect(bench.drafts.contains(item.id))
        editor.undo()
        editor.close()
        #expect(bench.stage.editors.isEmpty)
        #expect(!bench.drafts.contains(item.id))
    }

    @Test func savingABlurDoesNotLeaveTheOriginalOnTheClipboard() async throws {
        let bench = Bench()
        bench.settings.settings.capture.opensEditor = true
        bench.flow.beginScreenshot()
        try await bench.drawArea()
        #expect(await eventually { bench.system.images.count == 1 && !bench.stage.editors.isEmpty })
        let editor = try #require(bench.stage.editors.first.flatMap { bench.flow.editors[$0] })
        func blur() {
            editor.choose(.blur)
            _ = editor.pointerDown(at: CGPoint(x: 5, y: 5))
            editor.pointerDragged(to: CGPoint(x: 35, y: 25))
            editor.pointerUp()
        }
        blur()
        await editor.save()
        #expect(bench.system.images.count == 2)
        let saved = try TestImage.pixels(Data(contentsOf: editor.item.fileURL))
        #expect(try TestImage.pixels(#require(bench.system.images.last)) == saved)
        #expect(try TestImage.pixels(#require(bench.system.images.first)) != saved)

        bench.system.copyToClipboard("something else")
        editor.undo()
        await editor.save()
        #expect(bench.system.images.count == 2, "what the person copied later stays")
    }

    /// It comes from the screen of the video, after the panel closed.
    @Test func theNoticeOfACutWorks() async throws {
        let bench = Bench()
        let item = try bench.folder.recording()
        bench.captures.save(item)
        bench.notch.send(.show(CapturePeeks.cut(item)))
        try bench.press(.copy)
        #expect(await eventually { bench.copied.withLock { $0 } == [item.fileURL] })
        bench.notch.send(.show(CapturePeeks.cut(item)))
        try bench.press(.reveal)
        #expect(await eventually { bench.system.revealed == [item.fileURL] })
        bench.notch.send(.show(CapturePeeks.cut(item)))
        try bench.press(.open)
        #expect(await eventually { bench.notch.state.isExpanded && bench.notch.state.route == .captures(capture: item.id) })
    }

    @Test func otherNoticesAreNotItsBusiness() {
        let bench = Bench()
        #expect(!bench.flow.perform(Peek.Action(id: "meeting.join", title: "Entrar"), on: Peek(symbol: "video", title: "Reunião")))
    }
}
