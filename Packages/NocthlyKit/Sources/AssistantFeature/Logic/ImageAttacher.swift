import AppKit
import ImageIO
import NocthlyCore
import Observation
import UniformTypeIdentifiers

/// Brings pictures into the composer: a file, the screen, a window or the clipboard.
@Observable
final class ImageAttacher {
    enum Problem: Equatable {
        case noPermission
        case failed(String)
    }

    private(set) var windows: [CapturableWindow] = []
    private(set) var isBusy = false
    var problem: Problem?
    /// The system's file window shows in screen sharing, so it asks first during a meeting.
    var confirmsPicker = false

    @ObservationIgnored private let services: AppServices

    init(services: AppServices) { self.services = services }

    /// Kept fresh ahead of the menu. Without the permission it stays quiet, because listing windows would ask for it.
    func refreshWindows() async {
        guard await services.permissions.status(of: .screenRecording) == .granted,
              let found = try? await services.capture.windows() else { return }
        windows = Array(found.filter { !$0.title.isEmpty }.prefix(8))
    }

    func chooseFile(for thread: AssistantThread) async {
        for await meeting in services.meetingControl.live() {
            if meeting != nil { confirmsPicker = true } else { await openPicker(for: thread) }
            return
        }
    }

    func openPicker(for thread: AssistantThread) async {
        guard let file = await services.system.pickImage() else { return }
        await attach(to: thread) { try await ImageCodec.attachment(from: file) }
    }

    func capture(_ target: CaptureTarget, for thread: AssistantThread) async {
        var status = await services.permissions.status(of: .screenRecording)
        if status == .notDetermined { status = await services.permissions.request(.screenRecording) }
        guard status != .denied else {
            problem = .noPermission
            return
        }
        await attach(to: thread) { [capture = services.capture] in
            ImageAttachment(data: try await capture.screenshot(target, showsCursor: false), mimeType: "image/png")
        }
    }

    func openPermission() async {
        problem = nil
        await services.permissions.openSettings(for: .screenRecording)
    }

    private func attach(to thread: AssistantThread, _ load: () async throws -> ImageAttachment) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        problem = nil
        do {
            thread.draft.images.append(AttachedImage(try await load()))
        } catch {
            problem = .failed(error.localizedDescription)
        }
    }

    /// The screen under the pointer: the one with the panel, since the person has just clicked in it.
    static var currentDisplay: UInt32? {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        return (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

nonisolated enum ImageCodec {
    struct Unreadable: LocalizedError {
        var errorDescription: String? { L("Não foi possível abrir esta imagem.", "This image could not be opened.") }
    }

    private static let maximumBytes = 60 * 1024 * 1024
    private static let longestSide = 2000

    /// PNG and JPEG files as they are, anything else as JPEG.
    @concurrent
    static func attachment(from file: URL) async throws -> ImageAttachment {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumBytes else { throw Unreadable() }
        let data = try Data(contentsOf: file)
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return ImageAttachment(data: data, mimeType: "image/png") }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return ImageAttachment(data: data, mimeType: "image/jpeg") }
        let output = NSMutableData()
        guard let image = scaled(data, pixels: longestSide),
              let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Unreadable() }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Unreadable() }
        return ImageAttachment(data: output as Data, mimeType: "image/jpeg")
    }

    @concurrent
    static func thumbnail(of data: Data, pixels: Int) async -> NSImage? {
        scaled(data, pixels: pixels).map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) }
    }

    private static func scaled(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
