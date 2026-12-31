import Foundation
import NocthlyCore

/// Where captures are written and what the files are called.
public struct CaptureFiles: Sendable {
    /// On this Mac, where writing always works.
    public static var standardFolder: URL { StorageArea.captures.folder(in: AppSettings.standardStorageFolder) }

    private let root: @Sendable () -> URL?
    private let fallback: URL
    private let onFallback: @Sendable () -> Void

    /// Always the same folder.
    public init(defaultFolder: URL = CaptureFiles.standardFolder) {
        self.init(root: { nil }, fallback: defaultFolder)
    }

    /// - Parameters:
    ///   - root: the app's general folder, read for each capture. It can be in a drive that is not there right now.
    ///   - fallback: where files go then, so that no capture is lost.
    ///   - onFallback: called each time that happens, on any thread.
    public init(
        root: @escaping @Sendable () -> URL?, fallback: URL = CaptureFiles.standardFolder, onFallback: @escaping @Sendable () -> Void = {}
    ) {
        self.root = root
        self.fallback = fallback
        self.onFallback = onFallback
    }

    /// The folder to write to, created on demand. One chosen only for captures is used or refused; the general one
    /// gives way to this Mac. A drive that does not answer costs a few seconds, so not on the main thread.
    public func folder(for settings: AppSettings.Capture) throws -> URL {
        if let own = settings.folder { return try Self.open(own) { own } }
        guard let root = root() else { return try fallbackFolder() }
        if let folder = try? Self.open(root, { StorageArea.captures.folder(in: root) }) { return folder }
        return try fallbackFolder(tells: true)
    }

    private static func open(_ root: URL, _ find: @escaping @Sendable () -> URL) throws -> URL {
        do {
            return try FolderAccess.wait(in: root) {
                let folder = find()
                try FolderAccess.prepare(folder)
                try FolderAccess.probe(folder)
                return folder
            }
        } catch {
            throw CaptureError.folderUnavailable(path: root.path(percentEncoded: false))
        }
    }

    private func fallbackFolder(tells: Bool = false) throws -> URL {
        do {
            try FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
            try FolderAccess.probe(fallback)
        } catch {
            throw CaptureError.folderUnavailable(path: fallback.path(percentEncoded: false))
        }
        if tells { onFallback() }
        return fallback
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
        let url = try write(data, named: name, extension: format.fileExtension, in: folder, isGeneral: settings.folder == nil)
        return CaptureItem(
            kind: .screenshot, fileURL: url, createdAt: createdAt,
            pixelWidth: image.image.width, pixelHeight: image.image.height, recognizedText: recognizedText
        )
    }

    /// A drive can take the folder and still refuse the file, when it is full for example.
    private func write(_ data: Data, named name: String, extension fileExtension: String, in folder: URL, isGeneral: Bool) throws -> URL {
        do {
            return try FolderAccess.wait(in: folder) { try Self.write(data, named: name, extension: fileExtension, in: folder) }
        } catch where isGeneral && folder != fallback {
            return try Self.write(data, named: name, extension: fileExtension, in: fallbackFolder(tells: true))
        } catch let problem as FolderAccess.Problem {
            throw CaptureError.saveFailed(problem.localizedDescription)
        }
    }

    /// Puts a copy of a finished video where captures go. When the folder does not take it, because its drive is gone, full or
    /// too slow, the next one does: the one for captures, the general one, this Mac.
    /// - Parameter isUrgent: gives a drive only a few seconds.
    func keep(_ video: URL, named name: String, settings: AppSettings.Capture, isUrgent: Bool = false) async throws -> URL {
        var general = settings
        general.folder = nil
        for settings in settings.folder == nil ? [general] : [settings, general] {
            guard let folder = try? folder(for: settings) else { continue }
            if let url = try? await Self.copy(video, named: name, to: folder, isUrgent: isUrgent) { return url }
            // Nothing after this Mac.
            if folder == fallback { break }
        }
        do {
            return try await Self.copy(video, named: name, to: fallbackFolder(tells: root() != nil), isUrgent: false)
        } catch {
            throw error as? CaptureError ?? CaptureError.saveFailed(error.localizedDescription)
        }
    }

    /// Under another name until all of it is there, so that nobody finds half a video.
    private static func copy(_ video: URL, named name: String, to folder: URL, isUrgent: Bool) async throws -> URL {
        let size = try video.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        // As slow as a drive over a poor network can be.
        let limit = isUrgent ? 10 : 60 + size / 1_000_000
        let isLate = MutexBox(false)
        do {
            return try await FolderAccess.run(in: folder, within: .seconds(limit)) {
                let part = folder.appending(path: ".\(UUID().uuidString).part", directoryHint: .notDirectory)
                defer { try? FileManager.default.removeItem(at: part) }
                try FileManager.default.copyItem(at: video, to: part)
                let copied = try part.resourceValues(forKeys: [.fileSizeKey]).fileSize
                guard copied == size, !isLate.withLock({ $0 }) else { throw CocoaError(.fileWriteUnknown) }
                while true {
                    let url = unusedURL(named: name, extension: video.pathExtension, in: folder)
                    do {
                        try FileManager.default.moveItem(at: part, to: url)
                        return url
                    } catch let error as CocoaError where error.code == .fileWriteFileExists { continue }
                }
            }
        } catch {
            isLate.withLock { $0 = true }
            throw error
        }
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
