import Foundation
import NocthlyCore

/// The places of this Mac where the person's files can go.
public struct SystemStorage: StorageLocating {
    private let drives = CloudDrives()
    private let chosen: @Sendable () -> URL?

    /// - Parameter chosen: the general folder in use.
    public init(chosen: @escaping @Sendable () -> URL?) { self.chosen = chosen }

    public func locations() async -> [StorageLocation] {
        drives.locations(mac: URL.picturesDirectory, chosen: chosen())
    }

    public func isAvailable(_ folder: URL) async -> Bool {
        let folder = await settled(folder)
        return (try? await FolderAccess.run(in: folder, within: FolderAccess.questionLimit) { try FolderAccess.probe(folder) }) != nil
    }

    /// The folder with its real name on this Mac, which can only be read once the person chose it. See `CloudDrives`.
    public func settled(_ folder: URL) async -> URL {
        (try? await FolderAccess.run(in: folder, within: FolderAccess.questionLimit) { [drives] in drives.settled(folder) }) ?? folder
    }
}
