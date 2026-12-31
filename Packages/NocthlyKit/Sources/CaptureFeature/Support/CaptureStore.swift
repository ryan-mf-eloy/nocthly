import AppKit
import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore

/// File and image work of the screens, off the main thread.
nonisolated enum CaptureStore {
    struct Saved: Sendable {
        var item: CaptureItem
        /// The chosen folder could not be used and the standard one was.
        var isElsewhere = false
    }

    /// Writes a still. A folder that is gone must not cost the person the capture.
    @concurrent static func save(
        _ image: CapturedImage, settings: AppSettings.Capture, files: CaptureFiles, recognizedText: String = ""
    ) async throws -> Saved {
        do {
            return Saved(item: try files.save(image, settings: settings, recognizedText: recognizedText))
        } catch CaptureError.folderUnavailable where settings.folder != nil {
            var standard = settings
            standard.folder = nil
            return Saved(item: try files.save(image, settings: standard, recognizedText: recognizedText), isElsewhere: true)
        }
    }

    @concurrent static func decode(_ data: Data) async throws -> CapturedImage { try CapturedImage(data: data) }

    @concurrent static func load(_ url: URL) async throws -> CapturedImage {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw CaptureFileError.missing }
        return try CapturedImage(data: data)
    }

    @concurrent static func png(_ image: CapturedImage) async throws -> Data { try image.data(as: .png) }

    /// A file of the same name that is there already stays as it is.
    @concurrent static func copy(_ files: [URL], to folder: URL) async throws -> [URL] {
        var copies: [URL] = []
        for file in files {
            guard exists(file) else { throw CaptureFileError.missing }
            let name = file.deletingPathExtension().lastPathComponent
            var target = folder.appending(path: file.lastPathComponent, directoryHint: .notDirectory)
            var number = 2
            while exists(target) {
                target = folder.appending(path: "\(name) \(number).\(file.pathExtension)", directoryHint: .notDirectory)
                number += 1
            }
            do { try FileManager.default.copyItem(at: file, to: target) } catch { throw CaptureError.saveFailed(error.localizedDescription) }
            copies.append(target)
        }
        return copies
    }

    /// Changes whenever the contents of a file do.
    @concurrent static func stamp(of url: URL) async -> Date? { modificationDate(of: url) }

    static func modificationDate(of url: URL) -> Date? {
        // A fresh URL: resource values are cached in the one that asked for them.
        let fresh = URL(filePath: url.path(percentEncoded: false))
        return try? fresh.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
}

extension AppSettings {
    /// What captures are made with. Without a folder of their own they go to the general one of the app.
    nonisolated var captureWithFolder: Capture {
        var capture = capture
        capture.folder = folder(for: .captures)
        return capture
    }
}

nonisolated enum CaptureFileError: Error, Hashable, Sendable, LocalizedError {
    case missing

    var errorDescription: String? {
        L("O arquivo não está mais na pasta. Talvez tenha sido movido ou apagado.",
          "The file is no longer in its folder. It may have been moved or deleted.")
    }
}

/// Which capture the clipboard holds, for as long as nobody copies anything else.
@MainActor
final class CaptureClipboard {
    static let shared = CaptureClipboard()

    private let changeCount: () -> Int
    private var held: (capture: UUID, change: Int)?

    init(changeCount: @escaping () -> Int = { NSPasteboard.general.changeCount }) { self.changeCount = changeCount }

    var change: Int { changeCount() }
    func holds(_ capture: UUID) -> Bool { held.map { $0.capture == capture && $0.change == change } ?? false }
    func keep(_ capture: UUID) { held = (capture, change) }
}

/// Puts captures on the clipboard: an image for a still, the file itself for a video.
struct CaptureCopier {
    var system: any SystemActions
    var clipboard = CaptureClipboard.shared
    var copyFiles: ([URL]) -> Void = { urls in
        NSPasteboard.general.clearContents()
        _ = NSPasteboard.general.writeObjects(urls.map { $0 as NSURL })
    }

    func copy(_ item: CaptureItem) async throws {
        guard CaptureStore.exists(item.fileURL) else { throw CaptureFileError.missing }
        switch item.kind {
        case .recording: copyFiles([item.fileURL])
        case .screenshot: try await copy(CaptureStore.load(item.fileURL), of: item.id)
        }
    }

    func copy(_ image: CapturedImage, of capture: UUID) async throws {
        copy(try await CaptureStore.png(image), of: capture)
    }

    func copy(_ png: Data, of capture: UUID) {
        system.copyImageToClipboard(png)
        clipboard.keep(capture)
    }

    func isOnClipboard(_ capture: UUID) -> Bool { clipboard.holds(capture) }
}
