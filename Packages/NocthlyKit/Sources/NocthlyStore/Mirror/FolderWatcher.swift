import Foundation
#if canImport(Darwin)
import Darwin
import Dispatch

/// Reports changes to folders and files. Each path costs one file descriptor and no CPU while nothing changes.
///
/// A folder only reports items that were added, removed or renamed; files edited in place have to be watched themselves.
final class FolderWatcher {
    private struct Watched {
        var source: any DispatchSourceFileSystemObject
        /// A file replaced by an atomic save is a different file at the same path.
        var fileNumber: UInt64
    }

    private let queue = DispatchQueue(label: "app.nocthly.mirror", qos: .utility)
    private let onChange: @Sendable () -> Void
    private var watched: [String: Watched] = [:]

    init(onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }

    deinit {
        for item in watched.values { item.source.cancel() }
    }

    /// Replaces the set of watched paths. Paths that cannot be opened are skipped.
    func watch(_ paths: Set<String>) {
        for (path, item) in watched where !paths.contains(path) || Self.fileNumber(at: path) != item.fileNumber {
            item.source.cancel()
            watched[path] = nil
        }
        for path in paths where watched[path] == nil {
            guard let number = Self.fileNumber(at: path) else { continue }
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: [.write, .extend, .rename, .delete], queue: queue
            )
            let onChange = onChange
            source.setEventHandler { @Sendable in onChange() }
            source.setCancelHandler { @Sendable in close(descriptor) }
            source.activate()
            watched[path] = Watched(source: source, fileNumber: number)
        }
    }

    private static func fileNumber(at path: String) -> UInt64? {
        ((try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? NSNumber)?.uint64Value
    }
}
#else
/// Folders are only watched on Apple platforms. Elsewhere `NotesMirror.sync()` is called directly.
final class FolderWatcher {
    init(onChange: @escaping @Sendable () -> Void) {}
    func watch(_ paths: Set<String>) {}
}
#endif
