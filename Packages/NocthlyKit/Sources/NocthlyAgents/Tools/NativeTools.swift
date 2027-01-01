import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Nocthly's own tools, over the notes, the meetings, the calendar and the screen.
public struct NativeTools: NativeToolProvider {
    /// Reads that still ask before their first use in a conversation.
    static let askingOncePerConversation: Set<String> = ["screen_capture"]

    /// Every name the app itself answers to, `find_tools` and `use_tool` included. No connected server may take one.
    public static let names: Set<String> = [
        "notes_search", "notes_read", "notes_create", "notes_update", "meetings_search", "meeting_current",
        "calendar_events", "event_create", "reminder_create", "screen_capture", "knowledge_search", MemoryRules.save, MemoryRules.forget,
        SkillTool.name, ToolSearch.findName, ToolSearch.useName,
    ]

    private let notes: any NotesRepository
    private let meetings: any MeetingsRepository
    private let calendar: any CalendarService
    private let capture: any CaptureService
    private let liveMeeting: @Sendable () async -> LiveMeeting?
    private let eventProjects: @Sendable ([CalendarEvent]) async -> [CalendarEvent.ID: UUID]?
    private let displayID: @Sendable () async -> UInt32?
    private let knowledge: (any KnowledgeService)?
    private let memories: (any MemoryRepository)?
    private let skills: (any SkillsService)?
    private let now: @Sendable () -> Date
    private let dates: ToolDates

    /// - Parameters:
    ///   - liveMeeting: the meeting being assisted right now. See `currentMeeting(of:)`.
    ///   - eventProjects: the projects that events belong to, as far as anybody can tell. `nil` when they cannot be read.
    ///   - displayID: the display to capture when no window is asked for. `nil` uses the main one.
    ///   - knowledge: what the person gave to look things up in. Its tool is only there when there is something.
    public init(
        notes: any NotesRepository, meetings: any MeetingsRepository, calendar: any CalendarService,
        capture: any CaptureService, liveMeeting: @escaping @Sendable () async -> LiveMeeting?,
        eventProjects: @escaping @Sendable ([CalendarEvent]) async -> [CalendarEvent.ID: UUID]? = { _ in [:] },
        displayID: @escaping @Sendable () async -> UInt32? = { nil },
        knowledge: (any KnowledgeService)? = nil, memories: (any MemoryRepository)? = nil,
        skills: (any SkillsService)? = nil, now: @escaping @Sendable () -> Date = { Date() }, timeZone: TimeZone = .current
    ) {
        self.notes = notes
        self.meetings = meetings
        self.calendar = calendar
        self.capture = capture
        self.liveMeeting = liveMeeting
        self.eventProjects = eventProjects
        self.displayID = displayID
        self.knowledge = knowledge
        self.memories = memories
        self.skills = skills
        self.now = now
        dates = ToolDates(timeZone: timeZone)
    }

    /// The meeting a controller is assisting at this moment.
    public static func currentMeeting(of control: any MeetingControlling) async -> LiveMeeting? {
        for await meeting in control.live() { return meeting }
        return nil
    }

    /// What an approval says the action reaches.
    static func destination(of tool: String) -> String {
        switch tool {
        case "event_create": L("Agenda", "Calendar")
        case "reminder_create": L("Lembretes", "Reminders")
        case "screen_capture": L("Sua tela", "Your screen")
        case "notes_create", "notes_update": L("Notas", "Notes")
        case MemoryRules.save, MemoryRules.forget: L("Memória", "Memory")
        default: "Nocthly"
        }
    }

    public func tools() async -> [ToolDescriptor] {
        var tools = Self.standard
        if let knowledge, let sources = try? await knowledge.sources(in: nil), !sources.isEmpty { tools.append(Self.knowledgeSearch) }
        if let skills, await !skills.active().isEmpty { tools.append(SkillTool.descriptor) }
        if memories != nil { tools += [Self.memorySave, Self.memoryForget] }
        return tools
    }

    private static var standard: [ToolDescriptor] {
        [
            ToolDescriptor(
                name: "notes_search", title: L("Buscar notas", "Search notes"),
                description: "Searches the person's notes by text. Without a query, lists the most recent ones. Returns ids, titles and matching fragments.",
                inputSchema: Self.schema([
                    "query": Self.string("Words to look for. Leave out to list recent notes."), "limit": Self.count("Most notes to return.", 50),
                ]), access: .read
            ),
            ToolDescriptor(
                name: "notes_read", title: L("Ler nota", "Read note"),
                description: "Returns the full Markdown of one note.",
                inputSchema: Self.schema(["id": Self.string("The note's id, from notes_search.")], required: ["id"]), access: .read
            ),
            ToolDescriptor(
                name: "notes_create", title: L("Criar nota", "Create note"),
                description: "Creates a note. Its first line is the title.",
                inputSchema: Self.schema([
                    "body": Self.string("The note in Markdown, starting with a # title line."),
                    "pinned": ["type": "boolean", "description": "Keeps the note at the top of the list."],
                ], required: ["body"]), access: .write
            ),
            ToolDescriptor(
                name: "notes_update", title: L("Editar nota", "Edit note"),
                description: "Changes one note. Give either append, which keeps what is there, or body, which replaces everything. Read the note before replacing it.",
                inputSchema: Self.schema([
                    "id": Self.string("The note's id, from notes_search."), "append": Self.string("Markdown to add at the end."),
                    "body": Self.string("The whole new Markdown."),
                ], required: ["id"]), access: .write
            ),
            ToolDescriptor(
                name: "meetings_search", title: L("Buscar reuniões", "Search meetings"),
                description: "Searches past meetings by what was said, by title and by summary. Without a query, lists the most recent ones with their summaries. With an id, returns that meeting's summary, decisions and transcript.",
                inputSchema: Self.schema([
                    "query": Self.string("Words to look for. Leave out to list recent meetings."),
                    "id": Self.string("A meeting's id, to read it in full."), "limit": Self.count("Most results to return.", 30),
                ]), access: .read
            ),
            ToolDescriptor(
                name: "meeting_current", title: L("Reunião atual", "Current meeting"),
                description: "Returns the meeting happening right now: title, people, what was decided and the latest transcript.",
                inputSchema: Self.schema([
                    "minutes": ["type": "integer", "minimum": 1, "maximum": 240, "description": "How much of the latest conversation to return. 15 when left out."],
                ]), access: .read
            ),
            ToolDescriptor(
                name: "calendar_events", title: L("Ver agenda", "See calendar"),
                description: "Lists calendar events between two dates, with times, people and call links.",
                inputSchema: Self.schema([
                    "start": Self.string("ISO 8601 date or date and time, in the person's time zone. Today when left out."),
                    "end": Self.string("ISO 8601 date or date and time. A date includes that whole day. The day of start when left out."),
                ]), access: .read
            ),
            ToolDescriptor(
                name: "event_create", title: L("Criar evento", "Create event"),
                description: "Creates an event in the person's calendar, in any account they connected: Google, Outlook or the ones of the Mac. Prefer it over the tools of one service. Guests get an invitation. Do not try again after a failure that does not say what to change.",
                inputSchema: Self.schema([
                    "title": Self.string("What the event is called."),
                    "start": Self.string("ISO 8601 date and time in the person's time zone, with no offset. A date alone makes it last the whole day."),
                    "end": Self.string("The same for when it ends. For whole days, the last day. One hour after start when left out."),
                    "attendees": ["type": "array", "items": ["type": "string"], "description": "E-mail addresses to invite. Only ones the person gave or that you found; never guess."],
                    "location": Self.string("Where it is."), "description": Self.string("Details for everybody who sees the event."),
                    "video_call": ["type": "boolean", "description": "True to add a call link of the service, when the person wants an online meeting."],
                    "calendar": Self.string("The name of the calendar or the account, only when the person says which one."),
                ], required: ["title", "start"]), access: .write
            ),
            ToolDescriptor(
                name: "reminder_create", title: L("Criar lembrete", "Create reminder"),
                description: "Adds a reminder to Apple Reminders.",
                inputSchema: Self.schema([
                    "title": Self.string("What to remember."), "notes": Self.string("Extra details."),
                    "due": Self.string("ISO 8601 date or date and time, in the person's time zone."),
                ], required: ["title"]), access: .write
            ),
            ToolDescriptor(
                name: "screen_capture", title: L("Ver a tela", "See the screen"),
                description: "Takes a picture of the person's screen, or of one window, so you can see what they see. Use it only when they ask about something on the screen.",
                inputSchema: Self.schema(["window": Self.string("Part of an app name or window title. Leave out for the whole screen.")]),
                access: .read
            ),
        ]
    }

    private static var knowledgeSearch: ToolDescriptor {
        ToolDescriptor(
            name: "knowledge_search", title: L("Buscar no conhecimento", "Search knowledge"),
            description: "Searches the documents, folders and texts the person gave you to look things up in. Returns passages with where each one is. Search again with other words when nothing fits.",
            inputSchema: schema([
                "query": string("The words the passage would have, in the language of the documents."), "limit": count("Most passages to return.", 12),
            ], required: ["query"]), access: .read
        )
    }

    private static var memorySave: ToolDescriptor {
        ToolDescriptor(
            name: MemoryRules.save, title: L("Lembrar", "Remember"),
            description: "Keeps one lasting fact for every later conversation: who the person is, how they work, what they prefer or decided. Use it when they ask you to remember, or tell you something that will still matter in a month. Not for what only matters now, nor for what you already keep.",
            inputSchema: schema([
                "text": string("One short sentence about the person, in their language."),
                "replaces": string("The memory this one corrects, exactly as it is written in what you keep."),
                "everywhere": ["type": "boolean", "description": "In a project: true when it is about the person and not only about the project."],
                "private": ["type": "boolean", "description": "True for a secret, health, money, or something about another person."],
            ], required: ["text"]), access: .write
        )
    }

    private static var memoryForget: ToolDescriptor {
        ToolDescriptor(
            name: MemoryRules.forget, title: L("Esquecer", "Forget"),
            description: "Deletes one of the facts you keep, when the person asks or says it is no longer true.",
            inputSchema: schema(["text": string("The memory, exactly as it is written in what you keep.")], required: ["text"]), access: .write
        )
    }

    public func call(_ call: ToolCall, in scope: ToolScope) async throws -> ToolResult {
        let project = scope.project?.id
        return switch call.name {
        case "notes_search": try await searchNotes(call, in: project)
        case "notes_read": try await readNote(call, in: project)
        case "notes_create": try await createNote(call, in: project)
        case "notes_update": try await updateNote(call, in: project)
        case "meetings_search": try await searchMeetings(call, in: project)
        case "meeting_current": await currentMeeting(call, in: project)
        case "calendar_events": try await calendarEvents(call, in: project)
        case "event_create": try await createEvent(call)
        case "reminder_create": try await createReminder(call)
        case "screen_capture": try await captureScreen(call)
        case "knowledge_search": try await searchKnowledge(call, in: project)
        case MemoryRules.save: try await saveMemory(call, in: scope)
        case MemoryRules.forget: try await forgetMemory(call, in: project)
        case SkillTool.name:
            if let skills { await SkillTool.run(call, skills) } else { .text("There are no skills.", callID: call.id, isError: true) }
        default: .text("There is no tool named \"\(call.name)\".", callID: call.id, isError: true)
        }
    }

    // MARK: Notes

    private func searchNotes(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        let limit = limit(call, default: 10, max: 50)
        let query = text(call, "query")
        let found = query.isEmpty
            ? try await notes.notes(in: project).prefix(limit).map { NoteSearchHit(note: $0, snippet: Self.excerpt($0.body)) }
            : try await notes.search(query, in: project, limit: limit)
        guard !found.isEmpty else {
            return .text(query.isEmpty ? "There are no notes yet." : "No note matches \"\(query)\".", callID: call.id)
        }
        let lines = found.map { "- [\($0.note.id)] \($0.note.title) (\(dates.text($0.note.updatedAt))): \($0.snippet)" }
        return ToolResult(callID: call.id, content: [.text(lines.joined(separator: "\n"))], structured: [
            "notes": .array(found.map { hit in
                [
                    "id": .string(hit.note.id.uuidString), "title": .string(hit.note.title), "snippet": .string(hit.snippet),
                    "updatedAt": .string(dates.text(hit.note.updatedAt)), "isPinned": .bool(hit.note.isPinned),
                ]
            }),
        ])
    }

    private func readNote(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        guard let note = try await note(call, in: project) else { return missingNote(call) }
        return ToolResult(callID: call.id, content: [.text(note.body)], structured: noteSummary(note))
    }

    private func createNote(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        let body = text(call, "body")
        guard !body.isEmpty else { return .text("`body` cannot be empty.", callID: call.id, isError: true) }
        let date = now()
        let note = Note(body: body, isPinned: call.arguments["pinned"]?.boolValue ?? false, createdAt: date, updatedAt: date, projectID: project)
        try await notes.save(note)
        return ToolResult(callID: call.id, content: [.text("Created note [\(note.id)] \"\(note.title)\".")], structured: noteSummary(note))
    }

    private func updateNote(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        guard var note = try await note(call, in: project) else { return missingNote(call) }
        let body = call.arguments["body"]?.stringValue, addition = call.arguments["append"]?.stringValue
        switch (body, addition) {
        case (let body?, nil): note.body = body
        case (nil, let addition?): note.body += (note.body.isEmpty || note.body.hasSuffix("\n") ? "" : "\n") + addition
        default: return .text("Give either `body` or `append`.", callID: call.id, isError: true)
        }
        note.updatedAt = now()
        try await notes.save(note)
        return ToolResult(callID: call.id, content: [.text("Saved note [\(note.id)] \"\(note.title)\".")], structured: noteSummary(note))
    }

    /// `nil` also for a note outside the project: that it exists is already something to tell.
    private func note(_ call: ToolCall, in project: UUID?) async throws -> Note? {
        guard let id = UUID(uuidString: text(call, "id")), let note = try await notes.note(id: id) else { return nil }
        return project == nil || note.projectID == project ? note : nil
    }

    private func missingNote(_ call: ToolCall) -> ToolResult {
        .text("No note has that id. Find it with notes_search.", callID: call.id, isError: true)
    }

    private func noteSummary(_ note: Note) -> JSONValue {
        ["id": .string(note.id.uuidString), "title": .string(note.title), "updatedAt": .string(dates.text(note.updatedAt))]
    }

    // MARK: Meetings

    private func searchMeetings(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        if let id = call.arguments["id"]?.stringValue {
            guard let id = UUID(uuidString: id), let record = try await meetings.record(id: id),
                  project == nil || record.meeting.projectID == project else {
                return .text("No meeting has that id. Find it with meetings_search.", callID: call.id, isError: true)
            }
            return .text(describe(record, segments: record.segments), callID: call.id)
        }
        let limit = limit(call, default: 10, max: 30)
        let query = text(call, "query")
        let recent = try await meetings.meetings(in: project, limit: query.isEmpty ? limit : 200)
        if query.isEmpty {
            guard !recent.isEmpty else { return .text("There are no meetings yet.", callID: call.id) }
            return meetingList(recent, lines: recent.map { "- \(headline($0))\n  \(Self.excerpt($0.summary, 400))" }, call: call)
        }
        let byDescription = recent.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.summary.localizedCaseInsensitiveContains(query)
        }.prefix(limit)
        let said = try await meetings.search(query, in: project, limit: limit)
        guard !byDescription.isEmpty || !said.isEmpty else { return .text("No meeting matches \"\(query)\".", callID: call.id) }
        let lines = byDescription.map { "- \(headline($0))\n  \(Self.excerpt($0.summary, 400))" }
            + said.map { "- \(headline($0.meeting)), at \(Self.clock($0.segment.start)), \(Self.speaker($0.segment)): \($0.segment.text)" }
        var seen: Set<UUID> = []
        return meetingList((Array(byDescription) + said.map(\.meeting)).filter { seen.insert($0.id).inserted }, lines: lines, call: call)
    }

    private func meetingList(_ list: [Meeting], lines: [String], call: ToolCall) -> ToolResult {
        ToolResult(callID: call.id, content: [.text(lines.joined(separator: "\n"))], structured: [
            "meetings": .array(list.map { meeting in
                [
                    "id": .string(meeting.id.uuidString), "title": .string(meeting.title), "app": .string(meeting.appName),
                    "startedAt": .string(dates.text(meeting.startedAt)),
                ]
            }),
        ])
    }

    private func currentMeeting(_ call: ToolCall, in project: UUID?) async -> ToolResult {
        guard let live = await liveMeeting(), project == nil || live.record.meeting.projectID == project else { return .text("No meeting is being assisted right now.", callID: call.id) }
        let record = live.record
        let window = Double(min(max(call.arguments["minutes"]?.intValue ?? 15, 1), 240)) * 60
        let latest = record.segments.last?.end ?? 0
        var text = describe(record, segments: record.segments.filter { $0.end >= latest - window })
        let unfinished = AudioSource.allCases.compactMap { source in
            live.volatile[source].flatMap { $0.isEmpty ? nil : "[now] \(source == .me ? "The person" : "Others"): \($0)" }
        }
        if !unfinished.isEmpty { text += "\n" + unfinished.joined(separator: "\n") }
        return .text(text, callID: call.id)
    }

    private func describe(_ record: MeetingRecord, segments: [TranscriptSegment]) -> String {
        var sections = ["# \(headline(record.meeting))"]
        if !record.meeting.attendees.isEmpty { sections.append("People: \(record.meeting.attendees.joined(separator: ", "))") }
        if let event = record.meeting.event, !event.title.isEmpty {
            sections.append("Calendar event: \(event.title), \(dates.text(event.start)) to \(dates.text(event.end))")
        }
        if !record.meeting.summary.isEmpty { sections.append("## Summary\n\(record.meeting.summary)") }
        let insights = record.insights.map { insight in
            "- \(insight.kind.rawValue)\(insight.isDone ? " (done)" : ""): \(insight.text)\(insight.owner.map { " — \($0)" } ?? "")"
        }
        if !insights.isEmpty { sections.append("## Noted\n\(insights.joined(separator: "\n"))") }
        let shots = record.shots.filter { !$0.recognizedText.isEmpty }.map { "[\(Self.clock($0.time))] \(Self.excerpt($0.recognizedText, 600))" }
        if !shots.isEmpty { sections.append("## Text on shared screens\n\(shots.joined(separator: "\n"))") }
        if !segments.isEmpty {
            sections.append("## Transcript\n" + segments.map { "[\(Self.clock($0.start))] \(Self.speaker($0)): \($0.text)" }.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }

    private func headline(_ meeting: Meeting) -> String { "[\(meeting.id)] \(meeting.title) (\(dates.text(meeting.startedAt)))" }

    // MARK: Calendar

    /// The events of other projects only say that the person is busy, and when.
    private func calendarEvents(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        let today = dates.calendar.startOfDay(for: now())
        guard let start = date(call, "start", default: (today, false)), let end = date(call, "end", default: start) else {
            return badDate(call)
        }
        // A plain date means that whole day.
        let last = end.hasTime && end.date > start.date ? end.date
            : dates.calendar.date(byAdding: .day, value: 1, to: dates.calendar.startOfDay(for: end.date)) ?? end.date
        guard last > start.date else { return .text("`end` must come after `start`.", callID: call.id, isError: true) }
        // Nobody sees what comes later, so a slow account is waited for, and one that failed is told.
        let events = try await calendar.events(from: start.date, to: last, patience: .seconds(10)).sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        let gap = await calendar.accounts().contains { $0.problem != nil || $0.calendars.contains { $0.problem != nil } }
            ? "\nSome calendars could not be read now, so events may be missing. Say so to the person." : ""
        let range = "\(dates.text(start.date)) to \(dates.text(last))"
        guard !events.isEmpty else {
            return ToolResult(callID: call.id, content: [.text("No events from \(range).\(gap)")], structured: ["events": []])
        }
        let places = project == nil ? [:] : await eventProjects(events)
        let isElsewhere = { (event: CalendarEvent) in
            guard let places else { return true }
            return places[event.id].map { $0 != project } ?? false
        }
        let assisted = Dictionary(
            ((try? await meetings.meetings(in: project, limit: 200)) ?? []).compactMap { meeting in meeting.event.map { ($0.id, meeting.id) } },
            uniquingKeysWith: { latest, _ in latest }
        )
        let lines = events.map { event in
            var line = event.isAllDay ? "- \(dates.text(event.start, withTime: false)), all day: " : "- \(dates.text(event.start)) to \(dates.text(event.end)): "
            guard !isElsewhere(event) else { return line + "busy, with something outside this project" }
            line += event.title
            if !event.calendarName.isEmpty { line += " [\(event.calendarName)]" }
            if !event.attendees.isEmpty { line += "; with \(event.attendees.joined(separator: ", "))" }
            if let url = event.joinURL { line += "; \(url.absoluteString)" }
            if let id = assisted[event.id] { line += "; transcript: meeting [\(id)]" }
            return line
        }
        return ToolResult(
            callID: call.id, content: [.text("Events from \(range):\n" + lines.joined(separator: "\n") + gap)],
            structured: ["events": try JSONValue(encoding: events.filter { !isElsewhere($0) })]
        )
    }

    private func createEvent(_ call: ToolCall) async throws -> ToolResult {
        let title = text(call, "title")
        guard !title.isEmpty else { return .text("`title` cannot be empty.", callID: call.id, isError: true) }
        guard let start = dates.parse(text(call, "start")) else { return badDate(call) }
        let isAllDay = !start.hasTime
        guard let end = date(call, "end", default: (isAllDay ? start.date : start.date.addingTimeInterval(3600), start.hasTime)) else { return badDate(call) }
        guard end.hasTime == start.hasTime else {
            return .text("`start` and `end` must both be dates, or both have a time.", callID: call.id, isError: true)
        }
        let last = isAllDay ? dates.calendar.date(byAdding: .day, value: 1, to: end.date) ?? end.date : end.date
        guard last > start.date else { return .text("`end` must come after `start`.", callID: call.id, isError: true) }
        guard let guests = guests(call) else {
            return .text("`attendees` must be a list of e-mail addresses.", callID: call.id, isError: true)
        }
        if let wrong = guests.first(where: { $0.wholeMatch(of: /[^\s@]+@[^\s@]+/) == nil }) {
            return .text("\"\(wrong)\" is not an e-mail address. Ask the person for it.", callID: call.id, isError: true)
        }
        let location = text(call, "location"), notes = text(call, "description"), place = text(call, "calendar")
        let event: CalendarEvent
        do {
            event = try await calendar.create(CalendarDraft(
                title: title, start: start.date, end: last, isAllDay: isAllDay, guests: guests, location: location.isEmpty ? nil : location,
                notes: notes.isEmpty ? nil : notes, wantsCall: call.arguments["video_call"]?.boolValue == true
            ), in: place.isEmpty ? nil : place)
        } catch CalendarFailure.unconfirmed {
            return .text("The calendar did not confirm. The event may have been created: look with calendar_events before trying again.", callID: call.id, isError: true)
        }
        var line = "Created \"\(event.title)\", \(isAllDay ? "\(dates.text(event.start, withTime: false)), all day" : "\(dates.text(event.start)) to \(dates.text(event.end))")"
        if !event.calendarName.isEmpty { line += " [\(event.calendarName)]" }
        if !guests.isEmpty { line += "; invited \(guests.joined(separator: ", "))" }
        if let url = event.joinURL { line += "; \(url.absoluteString)" }
        return ToolResult(callID: call.id, content: [.text(line + ".")], structured: ["events": [try JSONValue(encoding: event)]])
    }

    /// In any of the ways models write them. `nil` when somebody would be left out.
    private func guests(_ call: ToolCall) -> [String]? {
        guard let written = call.arguments["attendees"], !written.isNull else { return [] }
        if let line = written.stringValue {
            return line.split(whereSeparator: { ",;".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        guard let list = written.arrayValue else { return nil }
        let guests = list.compactMap { ($0.stringValue ?? $0["email"]?.stringValue)?.trimmingCharacters(in: .whitespaces) }
        return guests.count == list.count ? guests : nil
    }

    private func createReminder(_ call: ToolCall) async throws -> ToolResult {
        let title = text(call, "title")
        guard !title.isEmpty else { return .text("`title` cannot be empty.", callID: call.id, isError: true) }
        var due: Date?
        if let written = call.arguments["due"]?.stringValue, !written.isEmpty {
            guard let parsed = dates.parse(written) else { return badDate(call) }
            due = parsed.date
        }
        let notes = text(call, "notes")
        try await calendar.addReminder(title: title, notes: notes.isEmpty ? nil : notes, due: due)
        return .text("Created reminder \"\(title)\"\(due.map { ", due \(dates.text($0))" } ?? "").", callID: call.id)
    }

    private typealias ParsedDate = (date: Date, hasTime: Bool)

    private func date(_ call: ToolCall, _ key: String, default fallback: ParsedDate) -> ParsedDate? {
        guard let written = call.arguments[key]?.stringValue, !written.isEmpty else { return fallback }
        return dates.parse(written)
    }

    private func badDate(_ call: ToolCall) -> ToolResult {
        .text("Dates must be ISO 8601, e.g. 2026-12-30 or 2026-12-30T15:00.", callID: call.id, isError: true)
    }

    // MARK: Knowledge

    private func searchKnowledge(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        guard let knowledge else { return .text("There is nothing to search.", callID: call.id, isError: true) }
        let query = text(call, "query")
        guard !query.isEmpty else { return .text("`query` cannot be empty.", callID: call.id, isError: true) }
        let found = try await knowledge.search(query, in: project, limit: limit(call, default: 6, max: 12))
        let passages = found.enumerated().map { index, passage in
            "[\(index + 1)] \(([passage.sourceTitle] + (passage.place.map { [$0] } ?? [])).joined(separator: " › "))\n\(passage.text)"
        }
        // An answer that does not know this would say that there is nothing there.
        let missing = try await knowledge.sources(in: project).compactMap { source -> String? in
            switch source.state {
            case .waiting, .reading: "\(source.title): still being read, so part of it may be missing here."
            case .failed(let problem): "\(source.title): could not be read now. \(problem.localizedDescription)"
            case .ready: nil
            }
        }
        let answer = passages.isEmpty ? ["No passage has \"\(query)\"."] : passages
        return ToolResult(callID: call.id, content: [.text((answer + missing.prefix(5)).joined(separator: "\n\n"))], structured: [
            "passages": .array(found.map { ["source": .string($0.sourceTitle), "place": $0.place.map(JSONValue.string) ?? .null, "text": .string($0.text)] }),
        ])
    }

    // MARK: Memory

    private func saveMemory(_ call: ToolCall, in scope: ToolScope) async throws -> ToolResult {
        guard let memories else { return .text("There is no memory here.", callID: call.id, isError: true) }
        let written = text(call, "text").split(whereSeparator: \.isNewline).joined(separator: " ")
        guard !written.isEmpty else { return .text("`text` cannot be empty.", callID: call.id, isError: true) }
        guard written.count <= MemoryRules.longestText else {
            return .text("Too long: keep one fact, in at most \(MemoryRules.longestText) characters.", callID: call.id, isError: true)
        }
        let kept = try await memories.memories(in: scope.project?.id)
        let isForAll = call.arguments["everywhere"]?.boolValue == true, project = isForAll ? nil : scope.project?.id
        // One that is kept for another project does not help in this one.
        if let same = kept.first(where: { Self.isSame($0.text, written) && ($0.projectID == nil || $0.projectID == project) }) {
            return .text("Already kept: \(same.text)", callID: call.id)
        }
        let date = now(), old = text(call, "replaces")
        var memory = Memory(text: written, projectID: project, conversationID: scope.conversationID, createdAt: date, updatedAt: date)
        var before: Memory?
        if !old.isEmpty {
            guard let found = kept.first(where: { Self.isSame($0.text, old) }) else { return noMemory(call, among: kept) }
            before = found
            (memory.id, memory.projectID, memory.createdAt) = (found.id, isForAll ? nil : found.projectID, found.createdAt)
        } else if let narrow = kept.first(where: { Self.isSame($0.text, written) && $0.projectID == scope.project?.id }) {
            // The same, from now on for every project.
            before = narrow
            (memory.id, memory.createdAt) = (narrow.id, narrow.createdAt)
        }
        try await memories.save(memory)
        return ToolResult(callID: call.id, content: [.text("Kept: \(written)")], structured: MemoryChange(before: before, after: memory).structured)
    }

    private func forgetMemory(_ call: ToolCall, in project: UUID?) async throws -> ToolResult {
        guard let memories else { return .text("There is no memory here.", callID: call.id, isError: true) }
        let kept = try await memories.memories(in: project), written = text(call, "text")
        guard let found = kept.first(where: { Self.isSame($0.text, written) }) else { return noMemory(call, among: kept) }
        try await memories.delete(id: found.id)
        return ToolResult(callID: call.id, content: [.text("Forgotten: \(found.text)")], structured: MemoryChange(before: found).structured)
    }

    /// What the person was asked about has to be what is changed, so close is not enough.
    private func noMemory(_ call: ToolCall, among kept: [Memory]) -> ToolResult {
        guard !kept.isEmpty else { return .text("Nothing is kept yet.", callID: call.id, isError: true) }
        let list = kept.prefix(60).map { "- \($0.text)" }.joined(separator: "\n")
        return .text("No memory is written exactly like that. These are the ones kept:\n\(list)", callID: call.id, isError: true)
    }

    private static func isSame(_ first: String, _ second: String) -> Bool {
        func plain(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        }
        return plain(first) == plain(second)
    }

    // MARK: Screen

    private func captureScreen(_ call: ToolCall) async throws -> ToolResult {
        let wanted = text(call, "window")
        let target: CaptureTarget
        let caption: String
        if wanted.isEmpty {
            guard let display = await displayID() ?? Self.mainDisplay else {
                return .text("There is no display to capture.", callID: call.id, isError: true)
            }
            target = .display(id: display)
            caption = "The person's screen."
        } else {
            let windows = try await capture.windows()
            guard let window = windows.first(where: { $0.appName.localizedCaseInsensitiveContains(wanted) })
                ?? windows.first(where: { $0.title.localizedCaseInsensitiveContains(wanted) }) else {
                let open = Set(windows.map(\.appName)).sorted().joined(separator: ", ")
                return .text("No open window matches \"\(wanted)\". Open apps: \(open.isEmpty ? "none" : open).", callID: call.id, isError: true)
            }
            target = .window(id: window.id)
            caption = "Window \"\(window.title)\" of \(window.appName)."
        }
        let png = try await capture.screenshot(target, showsCursor: false)
        let image = ImageFitting.fit(ImageAttachment(data: png, mimeType: "image/png"))
        return ToolResult(callID: call.id, content: [.text(caption), .image(image)])
    }

    private static var mainDisplay: UInt32? {
        #if os(macOS)
        CGMainDisplayID()
        #else
        nil
        #endif
    }

    // MARK: Helpers

    private func text(_ call: ToolCall, _ key: String) -> String {
        call.arguments[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func limit(_ call: ToolCall, default fallback: Int, max largest: Int) -> Int {
        min(max(call.arguments["limit"]?.intValue ?? fallback, 1), largest)
    }

    private static func excerpt(_ text: String, _ length: Int = 160) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count > length ? line.prefix(length) + "…" : line
    }

    private static func speaker(_ segment: TranscriptSegment) -> String {
        segment.source == .me ? "The person" : segment.speaker ?? "Others"
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        return "\(total / 60):\(total % 60 < 10 ? "0" : "")\(total % 60)"
    }

    private static func schema(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        var schema: [String: JSONValue] = ["type": "object", "properties": .object(properties), "additionalProperties": false]
        if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
        return .object(schema)
    }

    private static func string(_ description: String) -> JSONValue { ["type": "string", "description": .string(description)] }

    private static func count(_ description: String, _ most: Int) -> JSONValue {
        ["type": "integer", "minimum": 1, "maximum": .int(most), "description": .string(description)]
    }
}
