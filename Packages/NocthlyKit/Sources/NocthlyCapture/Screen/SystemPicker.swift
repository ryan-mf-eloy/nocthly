import CoreGraphics
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// A window or a display chosen in the picker of macOS. The choice is the permission, for as long as this exists.
///
/// `@unchecked Sendable`: `SCContentFilter` is not marked as Sendable, but nobody changes it.
final class PickedContent: @unchecked Sendable {
    let filter: SCContentFilter
    let target: CaptureTarget
    private let use: SystemPicker.Use

    fileprivate init(_ filter: SCContentFilter, _ use: SystemPicker.Use) {
        self.filter = filter
        self.use = use
        target = if let window = filter.includedWindows.first {
            .window(id: window.windowID)
        } else {
            .display(id: filter.includedDisplays.first?.displayID ?? CGMainDisplayID())
        }
    }
}

/// One question to `SCContentSharingPicker`.
final class SystemPicker: NSObject, SCContentSharingPickerObserver, Sendable {
    /// Keeps the picker active, as it has to be while something chosen in it is captured.
    final class Use: Sendable {
        private static let count = MutexBox(0)

        init() { Self.count.withLock { $0 += 1 } }

        deinit {
            Self.count.withLock { $0 -= 1 }
            Task { @MainActor in
                if Self.count.withLock({ $0 == 0 }) { SCContentSharingPicker.shared.isActive = false }
            }
        }
    }

    private let use = Use()
    private let answer = Promise<Result<PickedContent?, CaptureError>>()

    @MainActor static func pick() async throws -> PickedContent? {
        let picker = SCContentSharingPicker.shared, question = SystemPicker()
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = [.singleWindow, .singleDisplay]
        // Nobody follows a change of mind once the capture runs.
        configuration.allowsChangingSelectedContent = false
        configuration.excludedBundleIDs = [Bundle.main.bundleIdentifier].compactMap(\.self)
        picker.defaultConfiguration = configuration
        picker.add(question)
        defer { picker.remove(question) }
        picker.isActive = true
        picker.present()
        return try await question.answer.value()?.get() ?? nil
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        answer.fulfill(.success(PickedContent(filter, use)))
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        answer.fulfill(.success(nil))
    }

    func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        answer.fulfill(.failure(CaptureError(screenCapture: error)))
    }
}
