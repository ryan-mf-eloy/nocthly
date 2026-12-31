import Foundation
import GRDB
import NocthlyCore
import Testing
@testable import NocthlyStore

struct MeetingStoreTests {
    let folder: TemporaryFolder
    let database: NocthlyDatabase
    let store: MeetingStore

    init() throws {
        folder = try TemporaryFolder()
        database = try .inMemory(folder: folder.url)
        store = MeetingStore(database: database)
    }

    private func segment(_ text: String, at start: TimeInterval, _ source: AudioSource = .others) -> TranscriptSegment {
        TranscriptSegment(source: source, text: text, start: start, end: start + 2)
    }

    @Test func savesTheWholeRecord() async throws {
        var meeting = Meeting(title: "Revisão", appName: "Zoom", startedAt: .day(1), attendees: ["Ana", "Zé \"Z\""], calendarEventID: "e1")
        try await store.save(meeting)
        let late = TranscriptSegment(source: .me, text: "segundo", start: 5, end: 6)
        let early = TranscriptSegment(source: .others, speaker: "Ana", text: "primeiro", start: 1, end: 4)
        try await store.append([late], to: meeting.id)
        try await store.append([early], to: meeting.id)
        try await store.append([], to: UUID())
        var insight = MeetingInsight(kind: .actionItem, text: "Enviar", detail: "até sexta", owner: "Ana", time: 3, sources: ["Notion: Plano"])
        try await store.save(insight, in: meeting.id)
        var shot = MeetingShot(fileName: "1.png", time: 2)
        try await store.save(shot, in: meeting.id)

        meeting.endedAt = .day(1.1)
        meeting.summary = "# Resumo"
        try await store.save(meeting)
        insight.isDone = true
        try await store.save(insight, in: meeting.id)
        shot.recognizedText = "slide"
        try await store.save(shot, in: meeting.id)

        #expect(try await store.record(id: meeting.id) == MeetingRecord(meeting: meeting, segments: [early, late], insights: [insight], shots: [shot]))
        #expect(try await store.record(id: UUID()) == nil)
    }

    @Test func listsRecentFirst() async throws {
        let old = Meeting(title: "a", appName: "Meet", startedAt: .day(1)), recent = Meeting(title: "b", appName: "Meet", startedAt: .day(2))
        try await store.save(recent)
        try await store.save(old)
        #expect(try await store.meetings(limit: 5) == [recent, old])
        #expect(try await store.meetings(limit: 1) == [recent])
    }

    @Test func appendingAgainDoesNotDuplicate() async throws {
        let meeting = Meeting(title: "a", appName: "Meet")
        try await store.save(meeting)
        var item = segment("rascunho", at: 0)
        try await store.append([item], to: meeting.id)
        item.text = "final"
        try await store.append([item], to: meeting.id)
        #expect(try await store.record(id: meeting.id)?.segments == [item])
        #expect(try await store.search("rascunho", limit: 5).isEmpty)
        #expect(try await store.search("final", limit: 5).count == 1)
    }

    @Test func refusesUnknownMeetings() async throws {
        let id = UUID()
        await #expect(throws: StoreError.meetingNotFound) { try await store.append([segment("x", at: 0)], to: id) }
        await #expect(throws: StoreError.meetingNotFound) { try await store.save(MeetingInsight(kind: .fact, text: "x", time: 0), in: id) }
        await #expect(throws: StoreError.meetingNotFound) { try await store.save(MeetingShot(fileName: "x", time: 0), in: id) }
    }

    @Test func deletesTheFilesToo() async throws {
        let meeting = Meeting(title: "a", appName: "Meet")
        try await store.save(meeting)
        try await store.append([segment("orçamento", at: 0)], to: meeting.id)
        let note = Note(body: "resumo", meetingID: meeting.id)
        try await NoteStore(database: database).save(note)
        let images = try store.folder(for: meeting.id)
        #expect(images.path.hasSuffix("/Meetings/\(meeting.id.uuidString)"))
        #expect(try permissions(of: images) == 0o700)
        try pngBytes.write(to: images.appending(path: "1.png"))

        let changes = store.changes()
        try await store.delete(id: meeting.id)
        #expect(await receivesChange(changes))
        #expect(!FileManager.default.fileExists(atPath: images.path))
        #expect(try await store.meetings(limit: 5).isEmpty)
        #expect(try await store.search("orçamento", limit: 5).isEmpty)
        #expect(try await NoteStore(database: database).note(id: note.id)?.meetingID == nil)
        try await database.write([]) { db in
            try db.execute(sql: "INSERT INTO segment_search(segment_search, rank) VALUES ('integrity-check', 1)")
        }
        try await store.delete(id: meeting.id)
    }

    @Test func deletingAnImageTakesItsFileToo() async throws {
        let meeting = Meeting(title: "a", appName: "Meet")
        try await store.save(meeting)
        let kept = MeetingShot(fileName: "1.png", time: 1), removed = MeetingShot(fileName: "2.png", time: 2)
        let images = try store.folder(for: meeting.id)
        for shot in [kept, removed] {
            try pngBytes.write(to: images.appending(path: shot.fileName))
            try await store.save(shot, in: meeting.id)
        }

        try await store.deleteShot(id: removed.id, from: meeting.id)
        try await store.deleteShot(id: UUID(), from: meeting.id)
        #expect(try await store.record(id: meeting.id)?.shots == [kept])
        #expect(try FileManager.default.contentsOfDirectory(atPath: images.path) == ["1.png"])
    }

    @Test func searchesTranscripts() async throws {
        let old = Meeting(title: "Antiga", appName: "Meet", startedAt: .day(1)), recent = Meeting(title: "Nova", appName: "Meet", startedAt: .day(2))
        try await store.save(old)
        try await store.save(recent)
        try await store.append([segment("vamos rever o orçamento hoje", at: 9), segment("nada a ver", at: 1)], to: old.id)
        try await store.append([segment("vamos rever o orçamento hoje", at: 9), segment("vamos rever o orçamento hoje", at: 4), segment("foi ótimo 🎉", at: 20)], to: recent.id)

        let hits = try await store.search("ORCAM rever", limit: 10)
        #expect(hits.map(\.meeting) == [recent, recent, old])
        #expect(hits.map(\.segment.start) == [4, 9, 9])
        #expect(try await store.search("orçamento", limit: 1).count == 1)
        #expect(try await store.search("🎉", limit: 5).map(\.segment.start) == [20])
        #expect(try await store.search("ótimo 🎉", limit: 5).count == 1)
        for query in ["", "\"", "orçamento NOT", "*", "rever\" OR \"nada"] {
            #expect(try await store.search(query, limit: 5).isEmpty, "\(query)")
        }
    }
}
