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

    private static func event(_ id: String, _ title: String, day: Double = 1, with people: [String] = []) -> CalendarEvent {
        CalendarEvent(
            id: id, title: title, start: .day(day), end: .day(day + 0.02), calendarName: "Trabalho", colorHex: "#33B679", attendees: people
        )
    }

    @Test func aMeetingGoesWithAnotherEventOrWithNone() async throws {
        let first = Self.event("e1", "Planejamento", with: ["Ana"]), second = Self.event("e2", "Orçamento", with: ["Theo"])
        var copy = Meeting(title: "Planejamento", appName: "Zoom", attendees: ["Ana"], event: LinkedEvent(first))
        try await store.save(copy)
        try await store.link(copy.id, to: second)
        var stored = try #require(try await store.record(id: copy.id)?.meeting)
        #expect(stored.event == LinkedEvent(second) && stored.title == "Orçamento" && stored.attendees == ["Theo"])
        // A copy from before does not undo it.
        copy.summary = "Tudo certo"
        try await store.save(copy)
        stored = try #require(try await store.record(id: copy.id)?.meeting)
        #expect(stored.event?.id == "e2" && stored.summary == "Tudo certo")

        copy.title = "Meu nome"
        try await store.save(copy)
        try await store.link(copy.id, to: nil)
        stored = try #require(try await store.record(id: copy.id)?.meeting)
        #expect(stored.event == nil && stored.title == "Meu nome" && stored.attendees.isEmpty)
    }

    @Test func findsTheEarlierOnesOfASeries() async throws {
        for (day, id) in [(1.0, "semanal@1"), (8, "semanal@8"), (9, "semanal2@9"), (10, "outra@10")] {
            try await store.save(Meeting(title: id, appName: "", startedAt: .day(day), event: LinkedEvent(Self.event(id, id, day: day))))
        }
        try await store.save(Meeting(title: "solta", appName: ""))
        #expect(try await store.meetings(inSeries: "semanal", limit: 5).map(\.title) == ["semanal@8", "semanal@1"])
        #expect(try await store.meetings(inSeries: "semanal", limit: 1).map(\.title) == ["semanal@8"])
        #expect(try await store.meetings(inSeries: "nada", limit: 5).isEmpty)
    }

    @Test func savesTheWholeRecord() async throws {
        var meeting = Meeting(title: "Revisão", appName: "Zoom", startedAt: .day(1), attendees: ["Ana", "Zé \"Z\""], event: LinkedEvent(Self.event("e1", "Revisão")), language: "pt-BR")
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

    @Test func deletesAnInsight() async throws {
        let meeting = Meeting(title: "a", appName: "Meet"), other = Meeting(title: "b", appName: "Meet")
        try await store.save(meeting)
        try await store.save(other)
        let kept = MeetingInsight(kind: .decision, text: "Fica", time: 1), gone = MeetingInsight(kind: .actionItem, text: "Sai", time: 2)
        for insight in [kept, gone] { try await store.save(insight, in: meeting.id) }

        let changes = store.changes()
        try await store.deleteInsight(id: gone.id, from: meeting.id)
        #expect(await receivesChange(changes))
        #expect(try await store.record(id: meeting.id)?.insights == [kept])
        // Neither one that is not there nor one of another meeting.
        try await store.deleteInsight(id: gone.id, from: meeting.id)
        try await store.deleteInsight(id: kept.id, from: other.id)
        #expect(try await store.record(id: meeting.id)?.insights == [kept])
        try await store.save(gone, in: meeting.id)
        #expect(try await store.record(id: meeting.id)?.insights == [kept, gone])
    }

    @Test func aDigestSaysWhatTheRecordSays() async throws {
        let invited = Meeting(title: "a", appName: "Meet", attendees: ["Ana", "Rui"]), heard = Meeting(title: "b", appName: "Meet")
        let silent = Meeting(title: "c", appName: "Meet")
        for meeting in [invited, heard, silent] { try await store.save(meeting) }
        func line(_ speaker: String?, at start: TimeInterval, _ source: AudioSource = .others) -> TranscriptSegment {
            TranscriptSegment(source: source, speaker: speaker, text: "x", start: start, end: start + 1)
        }
        let lines = [line("Zé", at: 5), line("Ana", at: 9), line(" Zé ", at: 7), line(nil, at: 1), line("", at: 2), line("Bia", at: 3, .me), line("Caio", at: 4), line("Zé", at: 20)]
        try await store.append(lines, to: heard.id)
        try await store.append([line("Outra", at: 1)], to: invited.id)
        for (kind, isDone) in [(MeetingInsight.Kind.actionItem, false), (.actionItem, true), (.actionItem, false), (.decision, false), (.decision, true), (.question, false)] {
            try await store.save(MeetingInsight(kind: kind, text: "x", time: 0, isDone: isDone), in: heard.id)
        }

        let digests = try await store.digests(of: [invited.id, heard.id, silent.id, UUID()])
        #expect(digests == [
            invited.id: MeetingDigest(people: ["Ana", "Rui"]), heard.id: MeetingDigest(openTasks: 2, decisions: 1, people: ["Caio", "Zé", "Ana"]),
            silent.id: MeetingDigest(),
        ])
        for (id, digest) in digests { #expect(try await store.record(id: id).map(MeetingDigest.init) == digest) }
        #expect(try await store.digests(of: []).isEmpty)
    }

    /// Hours of transcript are not read to show a line of a list.
    @Test func aDigestOnlyReadsIndexes() async throws {
        let counts = try await database.plan(MeetingStore.digests(count: 2), [UUID(), UUID()])
        let voices = try await database.plan(MeetingStore.voices(count: 2), [UUID(), UUID()])
        #expect(counts.contains("SEARCH insight USING COVERING INDEX insight_open") && !counts.contains("SCAN"))
        #expect(voices.contains("SEARCH segment USING COVERING INDEX segment_voice") && !voices.contains("SCAN"))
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
