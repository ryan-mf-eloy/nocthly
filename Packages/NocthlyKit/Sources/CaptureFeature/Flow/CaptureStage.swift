import AppKit
import NocthlyCapture
import NocthlyCore
import SwiftUI

/// The windows of the capture flow. The app shell implements it with `StealthWindowFactory`, the only place
/// allowed to create windows.
public protocol CaptureStage: AnyObject {
    /// The displays in use, the main one first.
    var displays: [CaptureDisplay] { get }
    /// The pointer in the shared coordinate system of `CaptureDisplay`.
    var pointer: CGPoint { get }

    /// Covers every display with one overlay and gives the keyboard to the one under the pointer. Content for a
    /// screen comes from `CaptureDisplay(screen:)`.
    func showOverlays(_ content: @escaping (CaptureDisplay) -> AnyView)
    func hideOverlays()

    /// Opens a floating window, or brings the one with the same id to the front. When the person closes it by
    /// other means, the shell calls `CaptureFlow.editorWindowClosed(_:)`.
    func openEditor(_ window: CaptureEditorWindow)
    func closeEditor(_ id: UUID)
}

extension CaptureStage {
    public var displays: [CaptureDisplay] { CaptureDisplay.active() }

    public var pointer: CGPoint {
        CaptureDisplay.flipped(NSEvent.mouseLocation, mainHeight: NSScreen.screens.first?.frame.height ?? 0)
    }
}

/// A window that edits one capture.
public struct CaptureEditorWindow: Identifiable {
    /// The id of the capture.
    public let id: UUID
    public let title: String
    public let size: CGSize
    public let minSize: CGSize
    public let content: AnyView
}

extension CaptureDisplay {
    /// The display behind an AppKit screen.
    public init?(screen: NSScreen) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let main = NSScreen.screens.first else { return nil }
        self.init(
            id: number.uint32Value, appKitFrame: screen.frame, mainHeight: main.frame.height,
            scale: screen.backingScaleFactor
        )
    }
}

/// What the flow uses beyond `CaptureService`: stills that were not encoded and decoded on the way, recordings that end by
/// themselves or were cut short, and the picker of macOS.
public nonisolated protocol DetailedCaptureService: CaptureService {
    var files: CaptureFiles { get }
    func still(_ target: CaptureTarget, showsCursor: Bool) async throws -> CapturedImage
    func recordingInterruptions() -> AsyncStream<RecordingInterruption>
    /// Videos of recordings that a crash cut short, saved now.
    func recoverRecordings(settings: AppSettings.Capture) async -> [CaptureItem]
    /// The person chooses in a window of macOS, which needs no permission. `nil` if they changed their mind.
    func pickWithSystem() async throws -> CaptureTarget?
    /// The app is quitting: recordings finish without the steps that only make them nicer.
    func hurry()
}

nonisolated extension ScreenCaptureService: DetailedCaptureService {}
