import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import Testing
@testable import CaptureFeature

@Suite struct PickerKeyTests {
    @Test(arguments: [
        ("1", PickerKey.mode(.area)), ("2", .mode(.window)), ("3", .mode(.screen)), ("r", .switchPurpose),
        ("M", .toggleMicrophone), ("s", .toggleSystemAudio), ("t", .toggleCountdown),
    ])
    func letters(character: String, key: PickerKey) {
        #expect(PickerKey(KeyInput(characters: character)) == key)
        #expect(PickerKey(KeyInput(characters: character, modifiers: .command)) == nil)
    }

    @Test func otherKeys() {
        #expect(PickerKey(KeyInput(code: 36)) == .confirm)
        #expect(PickerKey(KeyInput(code: 76)) == .confirm)
        #expect(PickerKey(KeyInput(code: 53)) == .cancel)
        #expect(PickerKey(KeyInput(code: 49, characters: " ")) == .space)
        #expect(PickerKey(KeyInput(characters: "q")) == nil)
    }

    @Test func arrows() {
        #expect(PickerKey(KeyInput(code: 123)) == .arrow(dx: -1, dy: 0, resizes: false))
        #expect(PickerKey(KeyInput(code: 125, modifiers: .shift)) == .arrow(dx: 0, dy: 10, resizes: false))
        #expect(PickerKey(KeyInput(code: 126, modifiers: [.shift, .option])) == .arrow(dx: 0, dy: -10, resizes: true))
    }
}

@Suite struct MicrophoneMeterTests {
    @Test func decibelsBecomeALevel() {
        #expect(MicrophoneMeter.level(decibels: -.infinity) == 0)
        #expect(MicrophoneMeter.level(decibels: -120) == 0)
        #expect(MicrophoneMeter.level(decibels: 0) == 1)
        let speech = MicrophoneMeter.level(decibels: -28)
        #expect((0.3...0.8).contains(speech))
    }
}

@Suite struct PickerLayoutTests {
    private let size = CGSize(width: 1000, height: 600)

    @Test func shadeCoversEverythingButTheHole() {
        let hole = CGRect(x: 100, y: 50, width: 300, height: 200)
        let parts = PickerLayout.shade(around: hole, in: size)
        let area = parts.reduce(0) { $0 + $1.width * $1.height }
        #expect(area == size.width * size.height - hole.width * hole.height)
        for part in parts { #expect(part.intersection(hole).isEmpty) }
    }

    @Test func shadeWithoutAHoleOnThisDisplay() {
        let everything = CGRect(origin: .zero, size: size)
        #expect(PickerLayout.shade(around: nil, in: size).first == everything)
        #expect(PickerLayout.shade(around: CGRect(x: 2000, y: 0, width: 10, height: 10), in: size).first == everything)
    }

    @Test func crispEdgesFallOnPixels() {
        let rect = PickerLayout.crisp(CGRect(x: 10.3, y: 20.2, width: 30.4, height: 40.6), scale: 2)
        #expect(rect == CGRect(x: 10.5, y: 20, width: 30, height: 41))
    }

    @Test func labelStaysOnScreen() {
        let label = CGSize(width: 150, height: 28)
        let middle = PickerLayout.label(label, for: CGRect(x: 400, y: 200, width: 200, height: 100), in: size)
        #expect(middle.midX == 500)
        #expect(middle.minY == 308)
        let low = PickerLayout.label(label, for: CGRect(x: 400, y: 400, width: 200, height: 200), in: size)
        #expect(low.maxY == 392)
        let full = PickerLayout.label(label, for: CGRect(origin: .zero, size: size), in: size)
        #expect(CGRect(origin: .zero, size: size).contains(full))
        let corner = PickerLayout.label(label, for: CGRect(x: 0, y: 0, width: 20, height: 20), in: size)
        #expect(corner.minX == PickerLayout.gap)
    }

    /// Areas that end right over the bar, right under it, and everywhere.
    @Test(arguments: [
        CGRect(x: 300, y: 100, width: 400, height: 345), CGRect(x: 300, y: 2, width: 400, height: 445),
        CGRect(x: 200, y: 150, width: 600, height: 440), CGRect(x: 0, y: 0, width: 1000, height: 600),
    ])
    func labelIsNeverUnderTheBar(area: CGRect) {
        let bar = PickerLayout.barRect(PickerLayout.barEdge(avoiding: area, in: size), in: size)
        let label = PickerLayout.label(CGSize(width: 150, height: 28), for: area, in: size, avoiding: bar)
        #expect(!label.intersects(bar))
        #expect(CGRect(origin: .zero, size: size).contains(label))
    }

    @Test(arguments: [CGPoint(x: 5, y: 5), CGPoint(x: 995, y: 5), CGPoint(x: 5, y: 595), CGPoint(x: 995, y: 595), CGPoint(x: 500, y: 300)])
    func magnifierIsAlwaysWholeAndNeverUnderThePointer(pointer: CGPoint) {
        let rect = PickerLayout.magnifier(CGSize(width: 119, height: 119), at: pointer, in: size)
        #expect(CGRect(origin: .zero, size: size).contains(rect))
        #expect(!rect.contains(pointer))
    }

    @Test func barMovesAwayFromTheArea() {
        #expect(PickerLayout.barEdge(avoiding: nil, in: size) == .bottom)
        #expect(PickerLayout.barEdge(avoiding: CGRect(x: 300, y: 300, width: 400, height: 290), in: size) == .top)
        #expect(PickerLayout.barEdge(avoiding: CGRect(origin: .zero, size: size), in: size) == .bottom, "nowhere is free")
    }

    @Test func magnifiedPixelsNearTheEdge() throws {
        let area = CGRect(x: -8, y: -8, width: 17, height: 17)
        let part = try #require(PickerLayout.magnified(area, of: PixelSize(width: 100, height: 100), side: 170))
        #expect(part.source == CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(part.target == CGRect(x: 80, y: 80, width: 90, height: 90))
        #expect(PickerLayout.magnified(area.offsetBy(dx: -50, dy: 0), of: PixelSize(width: 100, height: 100), side: 170) == nil)
    }
}

@MainActor
@Suite struct RegionPickerModelTests {
    private static let main = CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 600), scale: 2)
    private static let side = CaptureDisplay(id: 2, frame: CGRect(x: 1000, y: 0, width: 800, height: 600), scale: 1)
    private static let window = CapturableWindow(
        id: 9, title: "Notas", appName: "Notas", bundleID: "notes", frame: CGRect(x: 400, y: 100, width: 300, height: 200)
    )

    /// A picker that remembers how it ended.
    @MainActor
    private final class Bench {
        let settings = SettingsStore(fileURL: nil)
        let model: RegionPickerModel
        var confirmed: [CaptureTarget] = []
        var cancels = 0

        init(_ mode: CaptureMode = .area, _ purpose: CapturePurpose = .screenshot, canRecord: Bool = true) {
            model = RegionPickerModel(
                displays: [main, side], windows: [window], mode: mode, purpose: purpose, pointer: CGPoint(x: 10, y: 10),
                canRecord: canRecord, settings: settings, defaults: UserDefaults(suiteName: "picker-\(UUID().uuidString)") ?? .standard
            )
            model.onConfirm = { [weak self] in self?.confirmed.append($0) }
            model.onCancel = { [weak self] in self?.cancels += 1 }
        }

        func drag(_ start: CGPoint, _ end: CGPoint, keepsArea: Bool = false) {
            model.pointer(.down, at: start)
            model.pointer(.dragged, at: end)
            model.pointer(.up, at: end, keepsArea: keepsArea)
        }
    }

    @Test func aScreenshotIsTakenOnRelease() {
        let bench = Bench()
        #expect(bench.model.isAiming(on: Self.main))
        #expect(!bench.model.isAiming(on: Self.side))
        bench.drag(CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 450))
        #expect(bench.confirmed == [.region(displayID: 1, rect: CGRect(x: 100, y: 300, width: 200, height: 150))])
    }

    @Test func theBarLeavesDuringTheDrag() {
        let bench = Bench()
        #expect(bench.model.showsBar)
        bench.model.pointer(.down, at: CGPoint(x: 100, y: 300))
        bench.model.pointer(.dragged, at: CGPoint(x: 200, y: 400))
        #expect(!bench.model.showsBar)
        #expect(bench.model.resultSize(on: Self.main) == PixelSize(width: 200, height: 200))
        #expect(bench.model.resultSize(on: Self.side) == nil)
    }

    @Test func optionKeepsTheAreaToBeAdjusted() {
        let bench = Bench()
        bench.drag(CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 450), keepsArea: true)
        #expect(bench.confirmed.isEmpty)
        #expect(bench.model.showsGrips)
        #expect(bench.model.showsConfirm)
        #expect(!bench.model.isAiming(on: Self.main))
        bench.model.press(.arrow(dx: 1, dy: 0, resizes: false))
        bench.model.press(.arrow(dx: 0, dy: 10, resizes: true))
        bench.model.press(.confirm)
        #expect(bench.confirmed == [.region(displayID: 1, rect: CGRect(x: 101, y: 300, width: 200, height: 160))])
    }

    @Test func aRecordingAlwaysWaits() {
        let bench = Bench(.area, .recording)
        bench.drag(CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 450))
        #expect(bench.confirmed.isEmpty)
        bench.model.confirm()
        #expect(bench.confirmed.count == 1)
    }

    @Test func aClickIsNotAnArea() {
        let bench = Bench()
        bench.drag(CGPoint(x: 100, y: 300), CGPoint(x: 101, y: 301))
        #expect(bench.confirmed.isEmpty)
        #expect(!bench.model.showsConfirm)
    }

    @Test func spaceSwitchesToWindowsAndBack() {
        let bench = Bench()
        bench.model.press(.space)
        #expect(bench.model.mode == .window)
        bench.model.press(.space, isRepeat: true)
        #expect(bench.model.mode == .window, "a held key does not flicker")
        bench.model.pointer(.moved, at: CGPoint(x: 500, y: 200))
        #expect(bench.model.bright(on: Self.main) == Self.window.frame)
        #expect(bench.model.resultSize(on: Self.main) == PixelSize(width: 600, height: 400))
        bench.model.pointer(.down, at: CGPoint(x: 500, y: 200))
        bench.model.pointer(.up, at: CGPoint(x: 500, y: 200))
        #expect(bench.confirmed == [.window(id: 9)])
        bench.model.press(.space)
        #expect(bench.model.mode == .area)
    }

    @Test func spaceMovesTheAreaWhileItIsDrawn() {
        let bench = Bench()
        bench.model.pointer(.down, at: CGPoint(x: 100, y: 300))
        bench.model.pointer(.dragged, at: CGPoint(x: 200, y: 400))
        bench.model.press(.space)
        bench.model.pointer(.dragged, at: CGPoint(x: 220, y: 430))
        #expect(bench.model.mode == .area)
        #expect(bench.model.bright(on: Self.main) == CGRect(x: 120, y: 330, width: 100, height: 100))
        bench.model.releaseSpace()
        bench.model.pointer(.dragged, at: CGPoint(x: 230, y: 430))
        #expect(bench.model.bright(on: Self.main) == CGRect(x: 120, y: 330, width: 110, height: 100))
    }

    @Test func theWholeScreenUnderThePointer() {
        let bench = Bench(.screen)
        bench.model.pointer(.moved, at: CGPoint(x: 1100, y: 100))
        #expect(bench.model.bright(on: Self.main) == nil)
        #expect(bench.model.bright(on: Self.side) == CGRect(x: 0, y: 0, width: 800, height: 600))
        #expect(bench.model.activeDisplay == 2)
        bench.model.pointer(.up, at: CGPoint(x: 1100, y: 100))
        #expect(bench.confirmed == [.display(id: 2)])
    }

    @Test func everythingWorksWithoutAPointer() {
        let bench = Bench()
        bench.model.press(.confirm)
        #expect(bench.confirmed.isEmpty)
        #expect(bench.model.bright(on: Self.main) == CGRect(x: 250, y: 150, width: 500, height: 300))
        bench.model.press(.arrow(dx: -10, dy: 0, resizes: false))
        bench.model.press(.confirm)
        #expect(bench.confirmed == [.region(displayID: 1, rect: CGRect(x: 240, y: 150, width: 500, height: 300))])
    }

    @Test func theAreaSurvivesASwitchToRecording() {
        let bench = Bench()
        bench.drag(CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 450), keepsArea: true)
        bench.model.press(.switchPurpose)
        #expect(bench.model.purpose == .recording)
        #expect(bench.model.showsConfirm)
        bench.model.press(.mode(.window))
        #expect(!bench.model.showsConfirm)
    }

    @Test func recordingOptionsAreRemembered() {
        let bench = Bench()
        bench.model.press(.toggleMicrophone)
        #expect(!bench.settings.settings.capture.recordsMicrophone, "a screenshot has no sound")
        bench.model.press(.switchPurpose)
        let (microphone, audio) = (bench.model.recordsMicrophone, bench.model.recordsSystemAudio)
        bench.model.press(.toggleMicrophone)
        bench.model.press(.toggleSystemAudio)
        bench.model.press(.toggleCountdown)
        #expect(bench.settings.settings.capture.recordsMicrophone == !microphone)
        #expect(bench.settings.settings.capture.recordsSystemAudio == !audio)
        #expect(bench.model.countsDown)
    }

    @Test func onlyOneRecordingAtATime() {
        let bench = Bench(canRecord: false)
        bench.model.press(.switchPurpose)
        #expect(bench.model.purpose == .screenshot)
    }

    @Test func nothingChangesDuringTheCountdownButCancel() {
        let bench = Bench(.area, .recording)
        let target = CaptureTarget.window(id: 9)
        bench.model.count(3, target: target)
        bench.model.press(.confirm)
        bench.drag(CGPoint(x: 0, y: 0), CGPoint(x: 90, y: 90))
        bench.model.press(.mode(.screen))
        #expect(bench.confirmed.isEmpty)
        #expect(bench.model.mode == .area)
        #expect(bench.model.bright(on: Self.main) == Self.window.frame)
        #expect(!bench.model.showsBar)
        bench.model.press(.cancel)
        #expect(bench.cancels == 1)
    }

    @Test func theRedButtonWaitsForSomethingToRecord() {
        let bench = Bench(.area, .recording)
        #expect(!bench.model.canStart)
        bench.drag(CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 450))
        #expect(bench.model.canStart)
        bench.model.choose(CaptureMode.window)
        #expect(!bench.model.canStart, "a click on the window records it")
        bench.model.choose(CaptureMode.screen)
        #expect(bench.model.canStart)
    }

    @Test func theHintsLeaveAfterAFewCaptures() {
        let defaults = UserDefaults(suiteName: "picker-\(UUID().uuidString)") ?? .standard
        func picker() -> RegionPickerModel {
            RegionPickerModel(
                displays: [Self.main], windows: [], mode: .area, purpose: .screenshot, pointer: .zero, settings: SettingsStore(fileURL: nil), defaults: defaults
            )
        }
        for _ in 0..<RegionPickerModel.hintedCaptures {
            #expect(picker().showsHints)
            picker().learn()
        }
        #expect(!picker().showsHints)
    }

    @Test func theLevelShowsOnlyWhileTheVoiceIsWanted() async {
        let settings = SettingsStore(fileURL: nil)
        settings.settings.capture.recordsMicrophone = true
        let model = RegionPickerModel(
            displays: [Self.main], windows: [], mode: .area, purpose: .screenshot, pointer: .zero, settings: settings,
            defaults: UserDefaults(suiteName: "picker-\(UUID().uuidString)") ?? .standard,
            microphone: { AsyncStream { $0.yield(0.5) } }
        )
        #expect(!model.wantsMicrophoneLevel, "a screenshot does not listen")
        await model.followMicrophone()
        #expect(model.microphoneLevel == nil)
        model.choose(CapturePurpose.recording)
        let listening = Task { await model.followMicrophone() }
        #expect(await eventually { model.microphoneLevel == 0.5 })
        model.recordsMicrophone = false
        #expect(!model.wantsMicrophoneLevel)
        listening.cancel()
        await listening.value
        #expect(model.microphoneLevel == nil)
    }
}
