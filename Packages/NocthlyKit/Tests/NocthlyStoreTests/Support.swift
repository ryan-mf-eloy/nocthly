import Foundation
import GRDB
import NocthlyCore
@testable import NocthlyStore

/// A folder that disappears with the test.
final class TemporaryFolder: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "nocthly-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// Paths relative to the folder, hidden files included.
    var files: [String] {
        let all = (FileManager.default.enumerator(atPath: url.path)?.allObjects as? [String]) ?? []
        return all.filter { !isDirectory($0) }.sorted()
    }

    private func isDirectory(_ path: String) -> Bool {
        var result: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.appending(path: path).path, isDirectory: &result) && result.boolValue
    }

    func read(_ path: String) throws -> String {
        try String(contentsOf: url.appending(path: path), encoding: .utf8)
    }

    /// - Parameter age: seconds before now.
    func write(_ text: String, to path: String, age: TimeInterval = 0) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: file.path)
    }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: path).path) }
}

func permissions(of url: URL) throws -> Int? {
    (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
}

/// Whether the stream delivers a change soon.
func receivesChange(_ stream: AsyncStream<Void>) async -> Bool {
    await withTaskGroup(of: Bool.self) { group in
        group.addTask {
            for await _ in stream { return true }
            return false
        }
        group.addTask {
            try? await Task.sleep(for: .milliseconds(50))
            return false
        }
        defer { group.cancelAll() }
        return await group.next() ?? false
    }
}

extension NocthlyDatabase {
    /// How SQLite answers a question: with which index, or reading everything.
    func plan(_ sql: String, _ arguments: StatementArguments = []) async throws -> String {
        try await read { try Row.fetchAll($0, sql: "EXPLAIN QUERY PLAN " + sql, arguments: arguments).map { $0["detail"] as String } }.joined(separator: ", ")
    }
}

extension Date {
    static func day(_ offset: Double) -> Date { Date(timeIntervalSinceReferenceDate: 800_000_000 + offset * 86_400) }
}

let pngBytes = Data([0x89, 0x50, 0x4E, 0x47])
