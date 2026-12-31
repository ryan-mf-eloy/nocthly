import Foundation
import NocthlyCore

/// What an unfinished meeting would lose in a crash. Its presence in the meeting's folder means "not finished yet".
struct MeetingJournal: Codable, Hashable, Sendable {
    /// Paragraphs that are not in the repository.
    var segments: [TranscriptSegment] = []
    /// Insights were already extracted up to this moment.
    var insightsThrough: TimeInterval = 0

    private static let fileName = "unfinished.json"

    static func load(from folder: URL) -> MeetingJournal? {
        guard let data = try? Data(contentsOf: folder.appending(path: fileName)) else { return nil }
        // An unreadable journal still says that the meeting was not finished.
        return (try? JSONDecoder().decode(MeetingJournal.self, from: data)) ?? MeetingJournal()
    }

    func write(to folder: URL) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(self).write(to: folder.appending(path: Self.fileName), options: .atomic)
    }

    static func remove(from folder: URL) {
        try? FileManager.default.removeItem(at: folder.appending(path: fileName))
    }
}
