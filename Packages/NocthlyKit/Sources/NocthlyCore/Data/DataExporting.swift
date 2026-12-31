import Foundation

/// "Export my data": everything the app keeps, in files that other programs can read.
public protocol DataExporting: Sendable {
    /// Writes a new folder inside `folder`, which is the person's choice. Nothing that is there changes, and nothing is left
    /// behind when it fails or is cancelled. Secrets never go: neither the AI keys nor what gives access to a connection.
    /// - Returns: the new folder.
    func export(to folder: URL) async throws -> URL
}
