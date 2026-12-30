import Foundation
import NocthlyCore

/// Where captures are written and what the files are called.
public struct CaptureFiles: Sendable {
    /// `~/Pictures/Nocthly`
    public static var standardFolder: URL { URL.picturesDirectory.appending(path: "Nocthly", directoryHint: .isDirectory) }

    public var defaultFolder: URL

    public init(defaultFolder: URL = CaptureFiles.standardFolder) {
        self.defaultFolder = defaultFolder
    }

    /// The folder chosen in the settings, created on demand.
    public func folder(for settings: AppSettings.Capture) throws -> URL {
        let folder = settings.folder ?? defaultFolder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw CaptureError.folderUnavailable(path: folder.path(percentEncoded: false))
        }
        guard FileManager.default.isWritableFile(atPath: folder.path(percentEncoded: false)) else {
            throw CaptureError.folderUnavailable(path: folder.path(percentEncoded: false))
        }
        return folder
    }

    /// Writes a still in the format of the settings and describes it.
    public func save(
        _ image: CapturedImage, settings: AppSettings.Capture, recognizedText: String = "", createdAt: Date = Date()
    ) throws -> CaptureItem {
        let folder = try folder(for: settings)
        var format = settings.imageFormat
        let data: Data
        do {
            data = try image.data(as: format)
        } catch where format == .heic {
            // Some Macs cannot encode HEIC. Losing the capture would be worse than another format.
            format = .png
            data = try image.data(as: format)
        }
        let name = Self.baseName(for: .screenshot, at: createdAt)
        let url = try Self.write(data, named: name, extension: format.fileExtension, in: folder)
        return CaptureItem(
            kind: .screenshot, fileURL: url, createdAt: createdAt,
            pixelWidth: image.image.width, pixelHeight: image.image.height, recognizedText: recognizedText
        )
    }

    /// "Captura 2026-07-30 às 14.32.10". The date sorts, and nothing in the name needs escaping.
    static func baseName(
        for kind: CaptureItem.Kind, at date: Date, language: AppLanguage = .current, timeZone: TimeZone = .current
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func padded(_ value: Int?, _ length: Int = 2) -> String {
            let digits = String(value ?? 0)
            return String(repeating: "0", count: max(0, length - digits.count)) + digits
        }
        let day = "\(padded(parts.year, 4))-\(padded(parts.month))-\(padded(parts.day))"
        let time = "\(padded(parts.hour)).\(padded(parts.minute)).\(padded(parts.second))"
        return switch (kind, language) {
        case (.screenshot, .portuguese): "Captura \(day) às \(time)"
        case (.screenshot, .english): "Screenshot \(day) at \(time)"
        case (.recording, .portuguese): "Gravação \(day) às \(time)"
        case (.recording, .english): "Recording \(day) at \(time)"
        }
    }

    /// A URL that no file uses yet: "Name.png", "Name 2.png", "Name 3.png"…
    static func unusedURL(named name: String, extension fileExtension: String, in folder: URL) -> URL {
        var attempt = 1
        while true {
            let url = candidate(attempt, name, fileExtension, folder)
            if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
            attempt += 1
        }
    }

    /// Never replaces a file, even if another process creates the same name at the same moment.
    static func write(_ data: Data, named name: String, extension fileExtension: String, in folder: URL) throws -> URL {
        var attempt = 1
        while true {
            let url = candidate(attempt, name, fileExtension, folder)
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                attempt += 1
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw CaptureError.saveFailed(error.localizedDescription)
            }
        }
    }

    private static func candidate(_ attempt: Int, _ name: String, _ fileExtension: String, _ folder: URL) -> URL {
        folder.appending(path: attempt == 1 ? "\(name).\(fileExtension)" : "\(name) \(attempt).\(fileExtension)", directoryHint: .notDirectory)
    }
}

extension AppSettings.Capture.ImageFormat {
    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        }
    }
}
