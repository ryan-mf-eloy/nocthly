import CoreGraphics
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// Screenshots, recordings and text recognition with the frameworks of macOS.
public final class ScreenCaptureService: CaptureService {
    public let files: CaptureFiles
    private let recorder: RecordingCoordinator
    private let shelf: RecordingShelf
    private let keeper: RecordingKeeper
    private let haste = Promise<Void>()
    /// What the person chose in the picker of macOS, until it is captured.
    private let choice = MutexBox<PickedContent?>(nil)

    public convenience init(files: CaptureFiles = CaptureFiles()) { self.init(files: files, shelf: .standard) }

    init(files: CaptureFiles, shelf: RecordingShelf) {
        self.files = files
        self.shelf = shelf
        let keeper = RecordingKeeper(files: files, haste: haste)
        self.keeper = keeper
        recorder = RecordingCoordinator { [choice] target, settings in
            try await StreamRecording(target, settings: settings, shelf: shelf, keeper: keeper) { try await Self.source($0, choice) }
        }
    }

    /// The chosen one counts once, and only for what was chosen.
    private static func source(_ target: CaptureTarget, _ choice: MutexBox<PickedContent?>) async throws -> CaptureSource {
        let chosen = choice.withLock { choice -> PickedContent? in
            defer { if choice?.target == target { choice = nil } }
            return choice?.target == target ? choice : nil
        }
        return if let chosen { try CaptureSource(chosen) } else { try await CaptureSource(target) }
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

    /// Whether a window or a display is still there. Asks nobody for permission.
    static func exists(_ target: CaptureTarget) -> Bool {
        switch target {
        case .window(let id):
            let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
            return list.contains { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
        case .display(let id), .region(let id, _): return CGDisplayIsOnline(id) != 0
        }
    }

    // MARK: The picker of macOS

    /// Lets the person choose a window or a display in the picker of macOS, which needs no Screen Recording permission. It is
    /// a window of the system: whoever sees the screen sees it.
    /// - Returns: what to capture next, or `nil` if nothing was chosen.
    public func pickWithSystem() async throws -> CaptureTarget? {
        choice.withLock { $0 = nil }
        guard let picked = try await SystemPicker.pick() else { return nil }
        choice.withLock { $0 = picked }
        // The question about the microphone may come in between, and the person may leave it at that. The picker would stay
        // active for good. A capture that took the choice keeps it on its own.
        Task { [choice, weak picked] in
            try? await Task.sleep(for: .seconds(120))
            choice.withLock { if $0 === picked { $0 = nil } }
        }
        return picked.target
    }

    // MARK: Stills

    /// At the full pixel density of the display.
    public func still(_ target: CaptureTarget, showsCursor: Bool) async throws -> CapturedImage {
        let source = try await Self.source(target, choice)
        let configuration = try source.stillConfiguration(showsCursor: showsCursor)
        do {
            let image = try await SCScreenshotManager.captureImage(contentFilter: source.filter, configuration: configuration)
            return withExtendedLifetime(source.choice) { CapturedImage(image: image, scale: source.scale) }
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

    /// Videos of recordings that were cut short because the app or the Mac went down, up to the last seconds. Each is returned
    /// once; what no folder takes now waits for the next time.
    public func recoverRecordings(settings: AppSettings.Capture) async -> [CaptureItem] {
        var items: [CaptureItem] = []
        for (slot, startedAt) in shelf.abandoned() {
            do {
                items.append(try await keeper.keep(slot, startedAt: startedAt, settings: settings))
            } catch CaptureError.unreadableVideo {
                // It ended before the first fragment. The bin, because nobody saw it.
                if (try? FileManager.default.trashItem(at: slot.movie, resultingItemURL: nil)) != nil { slot.remove() }
            } catch {}
        }
        return items
    }

    /// Removes the ones that wait for `recoverRecordings`, for when the person erases everything.
    public func forgetRecordings() throws { try shelf.forgetAbandoned() }

    // MARK: Text

    public func recognizeText(in imageData: Data) async throws -> String {
        try await TextRecognizer().text(in: CapturedImage(data: imageData).image)
    }
}
