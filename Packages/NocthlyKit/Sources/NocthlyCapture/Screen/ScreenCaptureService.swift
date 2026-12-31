import CoreGraphics
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// Screenshots, recordings and text recognition with the frameworks of macOS.
public final class ScreenCaptureService: CaptureService {
    public let files: CaptureFiles
    private let recorder: RecordingCoordinator
    private let haste = Promise<Void>()

    public init(files: CaptureFiles = CaptureFiles()) {
        self.files = files
        recorder = RecordingCoordinator { [haste] target, settings in
            try await StreamRecording(target, settings: settings, files: files, haste: haste)
        }
    }

    // MARK: Windows

    /// Windows a person would recognise, front to back.
    public func windows() async throws -> [CapturableWindow] {
        let content = try await CaptureSource.content(onScreenWindowsOnly: true)
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let windows = content.windows.compactMap { window -> CapturableWindow? in
            guard window.isOnScreen, window.windowLayer == 0, let app = window.owningApplication, app.processID != ownProcess
            else { return nil }
            return CapturableWindow(
                id: window.windowID, title: window.title ?? "", appName: app.applicationName,
                bundleID: app.bundleIdentifier, frame: window.frame
            )
        }
        return WindowList.arranged(windows, frontToBack: Self.windowOrder())
    }

    /// ScreenCaptureKit does not promise an order; the window server does.
    private static func windowOrder() -> [UInt32] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let entries = list as? [[String: Any]] ?? []
        return entries.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
    }

    // MARK: Stills

    /// At the full pixel density of the display.
    public func still(_ target: CaptureTarget, showsCursor: Bool) async throws -> CapturedImage {
        let source = try await CaptureSource(target)
        let configuration = try source.stillConfiguration(showsCursor: showsCursor)
        do {
            let image = try await SCScreenshotManager.captureImage(contentFilter: source.filter, configuration: configuration)
            return CapturedImage(image: image, scale: source.scale)
        } catch {
            throw CaptureError(screenCapture: error)
        }
    }

    public func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data {
        try await still(target, showsCursor: showsCursor).data(as: .png)
    }

    // MARK: Recording

    public func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {
        try await recorder.start(target, settings: settings)
    }

    public func stopRecording() async throws -> CaptureItem {
        try await recorder.stop()
    }

    /// The app is quitting and macOS gives it a few seconds: from now on the audio tracks of a recording stay apart,
    /// because joining them takes longer the longer the recording is.
    public func hurry() { haste.fulfill(()) }

    public func recordingState() -> AsyncStream<RecordingState> { recorder.stateStream() }

    /// Recordings that ended by themselves, with whatever could be saved. The app stores the item and tells the person.
    public func recordingInterruptions() -> AsyncStream<RecordingInterruption> { recorder.interruptionStream() }

    // MARK: Text

    public func recognizeText(in imageData: Data) async throws -> String {
        try await TextRecognizer().text(in: CapturedImage(data: imageData).image)
    }
}
