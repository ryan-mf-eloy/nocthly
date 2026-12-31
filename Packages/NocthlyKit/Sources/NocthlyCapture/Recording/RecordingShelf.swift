import Foundation

/// Where a recording is written until it is whole: always on this Mac, whatever happens to the drive it is for. Each has a
/// folder of its own, so what a crash left is told from what is being recorded.
struct RecordingShelf: Sendable {
    static let standard = RecordingShelf(folder: URL.applicationSupportDirectory.appending(path: "Nocthly/Recordings", directoryHint: .isDirectory))

    let folder: URL

    /// One recording, taken for as long as this exists.
    final class Slot: Sendable {
        let folder: URL
        var movie: URL { folder.appending(path: "recording.mov", directoryHint: .notDirectory) }
        /// The system lets go of it when the app ends, however it ends.
        private let lock: Int32

        /// `nil` when somebody has it, such as another copy of the app.
        fileprivate init?(_ folder: URL) {
            let path = folder.appending(path: "lock", directoryHint: .notDirectory).path(percentEncoded: false)
            // Not for the programs this app starts, which may outlive it.
            let file = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
            guard file >= 0 else { return nil }
            guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
                close(file)
                return nil
            }
            self.folder = folder
            lock = file
        }

        deinit { close(lock) }

        func remove() { try? FileManager.default.removeItem(at: folder) }
    }

    func add() throws -> Slot {
        let own = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        } catch {
            throw CaptureError.folderUnavailable(path: folder.path(percentEncoded: false))
        }
        guard let slot = Slot(own) else { throw CaptureError.folderUnavailable(path: folder.path(percentEncoded: false)) }
        return slot
    }

    /// Removes what a crash left. The one being made now stays.
    func forgetAbandoned() throws {
        for (slot, _) in abandoned() { try FileManager.default.removeItem(at: slot.folder) }
    }

    /// Recordings that nobody is making any more, the oldest first.
    func abandoned() -> [(slot: Slot, startedAt: Date)] {
        let folders = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (folders ?? []).compactMap { url -> (slot: Slot, startedAt: Date)? in
            guard let slot = Slot(url) else { return nil }
            let values = try? slot.movie.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
            // Not even a beginning.
            guard let values, values.fileSize ?? 0 > 0 else {
                slot.remove()
                return nil
            }
            return (slot, values.creationDate ?? Date())
        }
        .sorted { $0.startedAt < $1.startedAt }
    }
}
