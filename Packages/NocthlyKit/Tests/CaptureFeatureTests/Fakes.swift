import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI
@testable import CaptureFeature

enum TestImage {
    /// Plain images are all the same: one of each size is enough.
    private static let made = MutexBox<[PixelSize: CGImage]>([:])

    static func make(_ width: Int = 40, _ height: Int = 30) -> CGImage {
        let size = PixelSize(width: width, height: height)
        if let image = made.withLock({ $0[size] }) { return image }
        let image = draw(width, height)
        made.withLock { $0[size] = image }
        return image
    }

    private static func draw(_ width: Int, _ height: Int) -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { fatalError("no bitmap") }
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { fatalError("no image") }
        return image
    }

    /// Encoded files of the same picture may differ.
    static func pixels(_ data: Data) throws -> [UInt8] {
        let image = try CapturedImage(data: data).image
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw CaptureError.unreadableImage }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let start = context.data else { throw CaptureError.unreadableImage }
        return (0..<image.height).flatMap { row in
            [UInt8](UnsafeRawBufferPointer(start: start + row * context.bytesPerRow, count: image.width * 4))
        }
    }

    static func captured(_ width: Int = 40, _ height: Int = 30, scale: CGFloat = 2) -> CapturedImage {
        CapturedImage(image: make(width, height), scale: scale)
    }
}

/// A folder that goes away with the test.
final class TemporaryFolder: Sendable {
    let url: URL

    init() {
        url = FileManager.default.temporaryDirectory.appending(path: "nocthly-capture-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func screenshot(named name: String = "Captura", width: Int = 40, height: Int = 30, text: String = "") throws -> CaptureItem {
        let file = url.appending(path: "\(name).png")
        try TestImage.captured(width, height).data(as: .png).write(to: file)
        return CaptureItem(kind: .screenshot, fileURL: file, pixelWidth: width, pixelHeight: height, recognizedText: text)
    }

    func recording(named name: String = "Gravação", duration: TimeInterval = 10) throws -> CaptureItem {
        let file = url.appending(path: "\(name).mp4")
        try Data("video".utf8).write(to: file)
        return CaptureItem(kind: .recording, fileURL: file, pixelWidth: 1920, pixelHeight: 1080, duration: duration)
    }
}

final class FakeCapture: DetailedCaptureService {
    struct State: Sendable {
        var windows: Result<[CapturableWindow], CaptureError> = .success([])
        var still: Result<CapturedImage, CaptureError> = .success(TestImage.captured())
        var start: CaptureError?
        var stop: Result<CaptureItem, CaptureError> = .failure(.notRecording)
        var text = ""
        /// macOS has not delivered the picture yet.
        var holdsStills = false
        var stills: [CaptureTarget] = []
        var started: [CaptureTarget] = []
        var startSettings: AppSettings.Capture?
        /// Where the recording goes.
        var recordingFolder: URL?
        var stops = 0
        var isHurried = false
        /// What a crash left.
        var recovered: [CaptureItem] = []
        /// What the person chooses in the picker of macOS.
        var picked: Result<CaptureTarget?, CaptureError> = .success(nil)
        var picks = 0
    }

    let files: CaptureFiles
    /// How many times the general folder gave way to this Mac.
    let fallbacks = MutexBox(0)
    let state = MutexBox(State())
    let states = ChangeBroadcaster<RecordingState>()
    let interruptions = ChangeBroadcaster<RecordingInterruption>()

    /// - Parameters:
    ///   - mac: where files go when nothing else takes them.
    ///   - root: the general folder.
    init(mac: URL, root: @escaping @Sendable () -> URL?) {
        files = CaptureFiles(root: root, fallback: mac) { [fallbacks] in fallbacks.withLock { $0 += 1 } }
    }

    func windows() async throws -> [CapturableWindow] { try state.withLock(\.windows).get() }

    func still(_ target: CaptureTarget, showsCursor: Bool) async throws -> CapturedImage {
        while state.withLock(\.holdsStills) { try await Task.sleep(for: .milliseconds(1)) }
        return try state.withLock { state in
            state.stills.append(target)
            return state.still
        }.get()
    }

    func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data { try await still(target, showsCursor: showsCursor).data(as: .png) }

    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {
        let failure = state.withLock { state in
            state.started.append(target)
            state.startSettings = settings
            return state.start
        }
        if let failure { throw failure }
        let folder = try files.folder(for: settings)
        state.withLock { $0.recordingFolder = folder }
        states.send(.recording(startedAt: Date(timeIntervalSince1970: 1000)))
    }

    func stopRecording() async throws -> CaptureItem {
        let result = state.withLock { state in
            state.stops += 1
            return state.stop
        }
        states.send(.idle)
        return try result.get()
    }

    func recordingState() -> AsyncStream<RecordingState> { states.stream(startingWith: .idle) }
    func recordingInterruptions() -> AsyncStream<RecordingInterruption> { interruptions.stream() }
    func recoverRecordings(settings: AppSettings.Capture) async -> [CaptureItem] {
        state.withLock { state in
            defer { state.recovered = [] }
            return state.recovered
        }
    }
    func pickWithSystem() async throws -> CaptureTarget? {
        try state.withLock { state in
            state.picks += 1
            return state.picked
        }.get()
    }
    func hurry() { state.withLock { $0.isHurried = true } }
    func recognizeText(in imageData: Data) async throws -> String { state.withLock(\.text) }
}

struct FakePermissions: PermissionsService {
    var screen: PermissionStatus = .granted
    let requested = MutexBox<[PermissionKind]>([])

    func status(of kind: PermissionKind) async -> PermissionStatus { screen }
    func request(_ kind: PermissionKind) async -> PermissionStatus {
        requested.withLock { $0.append(kind) }
        return .granted
    }
    func openSettings(for kind: PermissionKind) async {}
}

@MainActor
final class FakeSystem: SystemActions {
    var images: [Data] = [] { didSet { changes += 1 } }
    var texts: [String] = [] { didSet { changes += 1 } }
    /// What the clipboard counts.
    var changes = 0
    var revealed: [URL] = []
    var opened: [URL] = []

    nonisolated init() {}
    func open(_ url: URL) { opened.append(url) }
    func copyToClipboard(_ text: String) { texts.append(text) }
    func copyImageToClipboard(_ png: Data) { images.append(png) }
    var folder: URL?
    func pickFolder(prompt: String) async -> URL? { folder }
    func pickImage() async -> URL? { nil }
    func revealInFinder(_ url: URL) { revealed.append(url) }
    func beginScreenshot() {}
    func beginRecording() {}
    func setLaunchAtLogin(_ enabled: Bool) throws {}
    func runStealthProbe() async -> StealthStatus { .hidden }
    var stealthStatus: StealthStatus { .hidden }
    func quit() {}
}

@MainActor
final class FakeStage: CaptureStage {
    var displays = [CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 600), scale: 2)]
    var pointer = CGPoint(x: 200, y: 200)
    var overlays = 0
    var showsOverlays = false
    var editors: [UUID] = []
    var windows: [CaptureEditorWindow] = []

    func showOverlays(_ content: @escaping (CaptureDisplay) -> AnyView) {
        overlays += 1
        showsOverlays = true
    }
    func hideOverlays() { showsOverlays = false }
    func openEditor(_ window: CaptureEditorWindow) {
        windows.append(window)
        if !editors.contains(window.id) { editors.append(window.id) }
    }
    func closeEditor(_ id: UUID) { editors.removeAll { $0 == id } }
}

extension FakeSystem {
    func makeClipboard() -> CaptureClipboard { CaptureClipboard { [weak self] in self?.changes ?? 0 } }
}

struct FailingCaptures: CapturesRepository {
    func captures(limit: Int) async throws -> [CaptureItem] { throw CocoaError(.fileReadCorruptFile) }
    func save(_ item: CaptureItem) async throws { throw CocoaError(.fileWriteUnknown) }
    func delete(id: UUID, deletingFile: Bool) async throws { throw CocoaError(.fileWriteUnknown) }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

/// Takes a capture only once it is let to.
final class SlowCaptures: CapturesRepository {
    let isHeld = MutexBox(true)
    private let captures = DemoCaptures()

    func captures(limit: Int) async throws -> [CaptureItem] { captures.captures(limit: limit) }
    func save(_ item: CaptureItem) async throws {
        while isHeld.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(1)) }
        captures.save(item)
    }
    func delete(id: UUID, deletingFile: Bool) async throws { captures.delete(id: id, deletingFile: deletingFile) }
    func changes() -> AsyncStream<Void> { captures.changes() }
}

/// Waits for work the code under test started by itself.
@MainActor
func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<5_000 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await condition()
}

/// Only says whether somebody may be seeing the screen.
struct FakeCall: MeetingControlling {
    var isRunning: Bool
    func isInCall() async -> Bool { isRunning }
    func live() -> AsyncStream<LiveMeeting?> { AsyncStream { $0.finish() } }
    func mentions() -> AsyncStream<MeetingMention> { AsyncStream { $0.finish() } }
    func detected() -> AsyncStream<DetectedMeeting?> { AsyncStream { $0.finish() } }
    func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) async throws -> UUID { UUID() }
    func stop() async {}
    func takeShot() async throws {}
    func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish() } }
    func summarize(meetingID: UUID) async throws {}
}
