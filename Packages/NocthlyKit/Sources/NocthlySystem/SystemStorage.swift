import Foundation
import NocthlyCore

/// The cloud drives of this Mac, by the folders their apps keep in the usual places.
public struct SystemStorage: StorageLocating {
    public init() {}

    public func locations() async -> [StorageLocation] {
        [StorageLocation(id: StorageLocation.macID, name: L("Este Mac", "This Mac"), root: URL.picturesDirectory)]
    }

    public func isAvailable(_ folder: URL) async -> Bool {
        FileManager.default.isWritableFile(atPath: folder.path)
    }
}
