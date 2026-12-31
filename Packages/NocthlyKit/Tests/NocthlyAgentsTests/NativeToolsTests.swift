import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents
#if canImport(CoreGraphics)
import CoreGraphics
#endif

private final class Notes: NotesRepository {
    let items: MutexBox<[Note]>
    init(_ notes: [Note]) { items = MutexBox(notes) }
    func notes(in projectID: UUID?) async throws -> [Note] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == projectID }
    }
    func note(id: UUID) async throws -> Note? { items.withLock { $0.first { $0.id == id } } }
    func save(_ note: Note) async throws { items.withLock { list in list.removeAll { $0.id == note.id }; list.append(note) } }
    func delete(id: UUID) async throws { items.withLock { $0.removeAll { $0.id == id } } }
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [NoteSearchHit] {
        Array(try await notes(in: projectID).filter { $0.body.localizedCaseInsensitiveContains(query) }.map { NoteSearchHit(note: $0, snippet: "…\(query)…") }.prefix(limit))
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct Meetings: MeetingsRepository {
    var records: [MeetingRecord]
    func meetings(in projectID: UUID?, limit: Int) async throws -> [Meeting] {
        Array(records.map(\.meeting).filter { projectID == nil || $0.projectID == projectID }.prefix(limit))
    }
    func record(id: UUID) async throws -> MeetingRecord? { records.first { $0.meeting.id == id } }
    func save(_ meeting: Meeting) async throws {}
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) async throws {}
    func save(_ insight: MeetingInsight, in meetingID: UUID) async throws {}
    func save(_ shot: MeetingShot, in meetingID: UUID) async throws {}
    func deleteInsight(id: UUID, from meetingID: UUID) async throws {}
    func delete(id: UUID) async throws {}
    func deleteShot(id: UUID, from meetingID: UUID) async throws {}
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)] {
        Array(records.filter { projectID == nil || $0.meeting.projectID == projectID }.flatMap { record in
            record.segments.filter { $0.text.localizedCaseInsensitiveContains(query) }.map { (meeting: record.meeting, segment: $0) }
        }.prefix(limit))
    }
    func folder(for meetingID: UUID) throws -> URL { URL(filePath: "/") }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private final class Calendar: CalendarService {
    let list: [CalendarEvent]
    let ranges = MutexBox<[ClosedRange<Date>]>([])
    let reminders = MutexBox<[String]>([])
    let known: [CalendarAccount]
    init(_ list: [CalendarEvent] = [], accounts: [CalendarAccount] = []) {
        self.list = list
        known = accounts
    }
    func accounts() -> [CalendarAccount] { known }
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent] {
        ranges.withLock { $0.append(start...end) }
        return list
    }
    let drafts = MutexBox<[(CalendarDraft, String?)]>([])
    let failure = MutexBox<CalendarFailure?>(nil)
    func create(_ draft: CalendarDraft, in place: String?) async throws -> CalendarEvent {
        if let failure = failure.withLock({ $0 }) { throw failure }
        drafts.withLock { $0.append((draft, place)) }
        return CalendarEvent(
            id: "new", title: draft.title, start: draft.start, end: draft.end, isAllDay: draft.isAllDay, calendarName: "Work",
            joinURL: draft.wantsCall ? URL(string: "https://meet.google.com/abc") : nil
        )
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func addReminder(title: String, notes: String?, due: Date?) async throws {
        reminders.withLock { $0.append("\(title)|\(notes ?? "-")|\(due.map { "\(Int($0.timeIntervalSince1970))" } ?? "-")") }
    }
}

private final class Capture: CaptureService {
    let targets = MutexBox<[CaptureTarget]>([])
    func windows() async throws -> [CapturableWindow] {
        [
            CapturableWindow(id: 7, title: "Roadmap", appName: "Safari", bundleID: "com.apple.Safari", frame: .zero),
            CapturableWindow(id: 9, title: "Safari tips", appName: "Notes", bundleID: "com.apple.Notes", frame: .zero),
        ]
    }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data {
        targets.withLock { $0.append(target) }
        return Data([1])
    }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {}
    func stopRecording() async throws -> CaptureItem { throw AgentError.overloaded }
    func recordingState() -> AsyncStream<RecordingState> { AsyncStream { _ in } }
    func recognizeText(in imageData: Data) async throws -> String { "" }
}

@Suite struct NativeToolsTests {
    /// 2026-12-30 12:00 in São Paulo.
    private static let noon = Date(timeIntervalSince1970: 1_798_642_800)
    private let zone = TimeZone(secondsFromGMT: -3 * 3600) ?? .gmt
    private let notes = Notes([
        Note(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID(), body: "# Orçamento\nTotal de 10 mil", updatedAt: noon),
        Note(body: "Compras", updatedAt: noon),
    ])
    private let calendar = Calendar()
    private let capture = Capture()

    private func tools(meetings: [MeetingRecord] = [], live: LiveMeeting? = nil, calendar: Calendar? = nil, places: [String: UUID]? = [:]) -> NativeTools {
        NativeTools(
            notes: notes, meetings: Meetings(records: meetings), calendar: calendar ?? self.calendar, capture: capture,
            liveMeeting: { live }, eventProjects: { _ in places }, displayID: { 42 }, now: { Self.noon }, timeZone: zone
        )
    }
    @Test func everyToolNameIsReserved() async {
        #expect(NativeTools.names.isSuperset(of: await tools().tools().map(\.name)))
    }

    private func run(
        _ name: String, _ arguments: JSONValue = [:], in tools: NativeTools? = nil, project: UUID? = nil
    ) async throws -> ToolResult {
        try await (tools ?? self.tools()).call(
            ToolCall(id: "1", name: name, arguments: arguments), in: ToolScope(project: project.map { ToolProject(id: $0) })
        )
    }

    @Test func describesEveryToolOfTheSpecification() async {
        let list = await tools().tools()
        #expect(list.map(\.name) == [
            "notes_search", "notes_read", "notes_create", "notes_update", "meetings_search", "meeting_current", "calendar_events",
            "event_create", "reminder_create", "screen_capture",
        ])
        #expect(list.filter { $0.access == .write }.map(\.name) == ["notes_create", "notes_update", "event_create", "reminder_create"])
        for tool in list {
            #expect(tool.name.wholeMatch(of: /[a-zA-Z0-9_-]{1,64}/) != nil)
            #expect(tool.inputSchema["type"] == "object")
            let properties = tool.inputSchema["properties"]?.objectValue ?? [:]
            for name in tool.inputSchema["required"]?.arrayValue ?? [] { #expect(properties[name.stringValue ?? ""] != nil) }
        }
    }

    @Test func searchesReadsCreatesAndUpdatesNotes() async throws {
        let id = "00000000-0000-0000-0000-000000000001"
        #expect(try await run("notes_search", ["query": "orçamento"]).text == "- [\(id)] Orçamento (Wed 2026-12-30 12:00): …orçamento…")
        #expect(try await run("notes_search").structured?["notes"]?.arrayValue?.count == 2)
        #expect(try await run("notes_search", ["query": "nada"]).text == "No note matches \"nada\".")
        #expect(try await run("notes_read", ["id": .string(id)]).text == "# Orçamento\nTotal de 10 mil")
        #expect(try await run("notes_read", ["id": "x"]).isError)

        let created = try await run("notes_create", ["body": "# Nova\nTexto", "pinned": true])
        #expect(created.structured?["title"] == "Nova")
        #expect(notes.items.withLock { $0.last?.isPinned } == true)

        _ = try await run("notes_update", ["id": .string(id), "append": "Mais 5 mil"])
        #expect(try await run("notes_read", ["id": .string(id)]).text == "# Orçamento\nTotal de 10 mil\nMais 5 mil")
        _ = try await run("notes_update", ["id": .string(id), "body": "Outro"])
        #expect(try await run("notes_read", ["id": .string(id)]).text == "Outro")
        #expect(try await run("notes_update", ["id": .string(id)]).isError)
        #expect(try await run("notes_update", ["id": .string(id), "body": "a", "append": "b"]).isError)
    }

    @Test func searchesMeetingsByWordsAndDescription() async throws {
        let first = Meeting(title: "Planejamento", appName: "Zoom", startedAt: Self.noon, summary: "Prazo em março")
        let record = MeetingRecord(meeting: first, segments: [
            TranscriptSegment(source: .others, speaker: "Marina", text: "O orçamento subiu", start: 65, end: 70),
        ], insights: [MeetingInsight(kind: .actionItem, text: "Rever contrato", owner: "Marina", time: 70)])
        let tools = tools(meetings: [record, MeetingRecord(meeting: Meeting(title: "Outra", appName: "Meet"))])
        #expect(try await run("meetings_search", ["query": "orçamento"], in: tools).text.contains("at 1:05, Marina: O orçamento subiu"))
        #expect(try await run("meetings_search", ["query": "março"], in: tools).structured?["meetings"]?.arrayValue?.count == 1)
        #expect(try await run("meetings_search", in: tools).structured?["meetings"]?.arrayValue?.count == 2)
        let full = try await run("meetings_search", ["id": .string(first.id.uuidString)], in: tools).text
        #expect(full.contains("- actionItem: Rever contrato — Marina"))
        #expect(full.contains("[1:05] Marina: O orçamento subiu"))
        #expect(try await run("meetings_search").text == "There are no meetings yet.")
    }

    @Test func readsTheLatestPartOfTheCurrentMeeting() async throws {
        #expect(try await run("meeting_current").text == "No meeting is being assisted right now.")
        let segments = [
            TranscriptSegment(source: .me, text: "Início", start: 0, end: 5), TranscriptSegment(source: .others, text: "Agora", start: 1800, end: 1805),
        ]
        let record = MeetingRecord(meeting: Meeting(title: "Diária", appName: "Zoom", attendees: ["Ana"]), segments: segments)
        let live = LiveMeeting(record: record, status: .listening, volatile: [.others: "e então"])
        let text = try await run("meeting_current", in: tools(live: live)).text
        #expect(text.contains("Diária") && text.contains("People: Ana") && text.contains("[30:00] Others: Agora"))
        #expect(text.hasSuffix("[now] Others: e então"))
        #expect(!text.contains("Início"))
        #expect(try await run("meeting_current", ["minutes": 60], in: tools(live: live)).text.contains("Início"))
    }

    @Test func whatIsOutsideTheProjectDoesNotExist() async throws {
        let project = UUID(), outside = "00000000-0000-0000-0000-000000000001"
        let mine = Note(body: "# Orçamento do cliente", updatedAt: Self.noon, projectID: project)
        notes.items.withLock { $0.append(mine) }
        #expect(try await run("notes_search", ["query": "orçamento"], project: project).structured?["notes"]?.arrayValue?.count == 1)
        #expect(try await run("notes_search", project: project).text.contains(mine.id.uuidString))
        #expect(try await run("notes_search", project: project).structured?["notes"]?.arrayValue?.count == 1)
        // The same answer as for an id that was made up.
        let missing = try await run("notes_read", ["id": .string(UUID().uuidString)], project: project)
        #expect(try await run("notes_read", ["id": .string(outside)], project: project) == missing)
        #expect(try await run("notes_update", ["id": .string(outside), "body": "x"], project: project) == missing)
        #expect(try await run("notes_read", ["id": .string(outside)]).text.contains("Total"))
        #expect(try await run("notes_read", ["id": .string(mine.id.uuidString)], project: project).isError == false)

        _ = try await run("notes_create", ["body": "# Nova"], project: project)
        #expect(notes.items.withLock { $0.last?.projectID } == project)
    }

    @Test func meetingsOutsideTheProjectDoNotExistEither() async throws {
        let project = UUID()
        let mine = MeetingRecord(meeting: Meeting(title: "Kickoff", appName: "Zoom", projectID: project))
        let other = MeetingRecord(
            meeting: Meeting(title: "Salários", appName: "Zoom"),
            segments: [TranscriptSegment(source: .me, text: "aumento de salário", start: 0, end: 1)]
        )
        let tools = tools(meetings: [mine, other], live: LiveMeeting(record: other, status: .listening))
        #expect(try await run("meetings_search", in: tools, project: project).structured?["meetings"]?.arrayValue?.count == 1)
        #expect(try await run("meetings_search", ["query": "salário"], in: tools, project: project).text == "No meeting matches \"salário\".")
        #expect(try await run("meetings_search", ["id": .string(other.meeting.id.uuidString)], in: tools, project: project).isError)
        #expect(try await run("meeting_current", in: tools, project: project).text == "No meeting is being assisted right now.")
        #expect(try await run("meeting_current", in: tools).text.contains("Salários"))
    }

    @Test func aMeetingAndItsEventLeadToEachOther() async throws {
        let event = CalendarEvent(id: "e", title: "Weekly", start: Self.noon, end: Self.noon.addingTimeInterval(1800))
        let record = MeetingRecord(meeting: Meeting(title: "Semanal", appName: "Zoom", startedAt: Self.noon, event: LinkedEvent(event)))
        let tools = tools(meetings: [record], calendar: Calendar([event]))
        #expect(try await run("calendar_events", in: tools).text.contains("Weekly; transcript: meeting [\(record.meeting.id)]"))
        #expect(try await run("meetings_search", ["id": .string(record.meeting.id.uuidString)], in: tools).text
            .contains("Calendar event: Weekly, Wed 2026-12-30 12:00 to Wed 2026-12-30 12:30"))
    }

    @Test func readsTheCalendarInThePersonsTimeZone() async throws {
        let midnight = Self.noon.addingTimeInterval(-12 * 3600)
        let event = CalendarEvent(id: "e", title: "Dentista", start: Self.noon, end: Self.noon.addingTimeInterval(1800), calendarName: "Pessoal", attendees: ["Léo"])
        let calendar = Calendar([event])
        let result = try await run("calendar_events", in: tools(calendar: calendar))
        #expect(result.text.contains("- Wed 2026-12-30 12:00 to Wed 2026-12-30 12:30: Dentista [Pessoal]; with Léo"))
        #expect(try result.structured?["events"]?.decode([CalendarEvent].self) == [event])
        _ = try await run("calendar_events", ["start": "2026-12-31", "end": "2027-01-01"], in: tools(calendar: calendar))
        _ = try await run("calendar_events", ["start": "2026-12-30T14:00", "end": "2026-12-30T15:00:00-03:00"], in: tools(calendar: calendar))
        #expect(calendar.ranges.withLock { $0 } == [
            midnight...midnight.addingTimeInterval(86_400), midnight.addingTimeInterval(86_400)...midnight.addingTimeInterval(3 * 86_400),
            midnight.addingTimeInterval(14 * 3600)...midnight.addingTimeInterval(15 * 3600),
        ])
        #expect(try await run("calendar_events", ["start": "amanhã"]).isError)
        // What is missing is not free time, and nobody's address is told.
        let account = CalendarAccount(id: "a", route: .outlook, name: "luiza@example.com", problem: "x")
        for list in [[], [event]] {
            let text = try await run("calendar_events", in: tools(calendar: Calendar(list, accounts: [account]))).text
            #expect(text.contains("could not be read now") && !text.contains("luiza"))
        }
        #expect(try await run("calendar_events", ["start": "2026-12-30", "end": "2026-12-01"]).isError)
    }

    /// A client's name must not show in the conversation about another, but the hour is taken all the same.
    @Test func theCalendarOfAnotherProjectOnlySaysWhenThePersonIsBusy() async throws {
        let own = UUID(), other = UUID()
        func event(_ id: String, _ title: String, at hour: Double) -> CalendarEvent {
            let start = Self.noon.addingTimeInterval(hour * 3600)
            return CalendarEvent(id: id, title: title, start: start, end: start.addingTimeInterval(1800), calendarName: "Trabalho", attendees: ["Léo"])
        }
        let events = [event("a", "Revisão", at: 0), event("b", "Fusão secreta", at: 1), event("c", "Dentista", at: 2)]
        let tools = tools(calendar: Calendar(events), places: ["a": own, "b": other])
        let result = try await run("calendar_events", in: tools, project: own)
        #expect(result.text.contains("Revisão") && result.text.contains("Dentista"))
        #expect(!result.text.contains("Fusão"))
        #expect(result.text.contains("- Wed 2026-12-30 13:00 to Wed 2026-12-30 13:30: busy, with something outside this project\n"))
        #expect(try result.structured?["events"]?.decode([CalendarEvent].self) == [events[0], events[2]])
        #expect(try await run("calendar_events", in: tools).text.contains("Fusão secreta"))
        // Nobody can tell whose they are.
        let unread = try await run("calendar_events", in: self.tools(calendar: Calendar(events), places: nil), project: own)
        #expect(!unread.text.contains(/Revisão|Fusão|Dentista/))
        #expect(try unread.structured?["events"]?.decode([CalendarEvent].self) == [])
    }

    @Test func createsReminders() async throws {
        #expect(try await run("reminder_create", ["title": "Ligar", "due": "2026-12-30T12:00"]).text == "Created reminder \"Ligar\", due Wed 2026-12-30 12:00.")
        _ = try await run("reminder_create", ["title": "Pagar", "notes": "boleto"])
        #expect(calendar.reminders.withLock { $0 } == ["Ligar|-|1798642800", "Pagar|boleto|-"])
        #expect(try await run("reminder_create", ["title": "x", "due": "logo"]).isError)
        #expect(try await run("reminder_create", ["title": " "]).isError)
    }

    @Test func createsEvents() async throws {
        let made = try await run("event_create", [
            "title": "Review", "start": "2026-12-30T12:00", "end": "2026-12-30T12:45", "attendees": ["ana@acme.test"], "video_call": true, "calendar": "Work",
        ])
        #expect(made.text == "Created \"Review\", Wed 2026-12-30 12:00 to Wed 2026-12-30 12:45 [Work]; invited ana@acme.test; https://meet.google.com/abc.")
        #expect(try made.structured?["events"]?.decode([CalendarEvent].self).map(\.id) == ["new"])
        _ = try await run("event_create", ["title": "Lunch", "start": "2026-12-30T12:00"])
        #expect(try await run("event_create", ["title": "Trip", "start": "2026-12-30", "end": "2026-12-31"]).text.contains("all day"))
        for written: JSONValue in ["bo@acme.test, cy@acme.test", [["email": "bo@acme.test"], ["email": "cy@acme.test"]]] {
            _ = try await run("event_create", ["title": "x", "start": "2026-12-30T10:00", "attendees": written])
            #expect(calendar.drafts.withLock { $0.popLast()?.0.guests } == ["bo@acme.test", "cy@acme.test"])
        }
        let drafts = calendar.drafts.withLock { $0 }
        #expect(drafts.map(\.1) == ["Work", nil, nil] && drafts[0].0.guests == ["ana@acme.test"] && drafts[0].0.wantsCall)
        #expect(drafts.map { $0.0.end.timeIntervalSince($0.0.start) / 60 } == [45, 60, 2880] && drafts.map(\.0.isAllDay) == [false, false, true])
    }

    @Test func anEventThatMakesNoSenseIsNotCreated() async throws {
        for wrong: JSONValue in [
            ["title": " ", "start": "2026-12-30"], ["title": "x"], ["title": "x", "start": "soon"], ["title": "x", "start": "2026-12-30", "end": "2026-12-30T10:00"],
            ["title": "x", "start": "2026-12-30T10:00", "end": "2026-12-30T10:00"], ["title": "x", "start": "2026-12-30T10:00", "attendees": ["Ana"]], ["title": "x", "start": "2026-12-30T10:00", "attendees": 3],
            ["title": "x", "start": "2026-12-30T10:00", "attendees": [["name": "Ana"]]],
        ] {
            #expect(try await run("event_create", wrong).isError)
        }
        #expect(calendar.drafts.withLock { $0.isEmpty })
        // It may be there already, and twice is worse than never.
        calendar.failure.withLock { $0 = .unconfirmed }
        #expect(try await run("event_create", ["title": "x", "start": "2026-12-30T10:00"]).text.contains("before trying again"))
    }

    @Test func capturesTheScreenOrAWindow() async throws {
        let screen = try await run("screen_capture")
        #expect(screen.content.contains(.image(ImageAttachment(data: Data([1]), mimeType: "image/png"))))
        _ = try await run("screen_capture", ["window": "safari"])
        _ = try await run("screen_capture", ["window": "tips"])
        #expect(capture.targets.withLock { $0 } == [.display(id: 42), .window(id: 7), .window(id: 9)])
        #expect(try await run("screen_capture", ["window": "Figma"]).text == "No open window matches \"Figma\". Open apps: Notes, Safari.")
    }

    @Test func parsesDates() {
        let dates = ToolDates(timeZone: zone)
        #expect(dates.parse("2026-12-30T15:00:00Z")?.date == Self.noon)
        #expect(dates.parse("2026-12-30 12:00:00.250")?.date == Self.noon)
        #expect(dates.parse("2026-12-30T16:30+01:30")?.date == Self.noon)
        #expect(dates.parse("2026-12-30")?.hasTime == false)
        for bad in ["", "2026-02-30", "30/12/2026", "2026-12-30T25:00", "2026-12-30T10", "2026-12-30T10:00+9"] { #expect(dates.parse(bad) == nil, "\(bad)") }
    }
}
