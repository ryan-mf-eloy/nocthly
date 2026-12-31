import Foundation

public enum AudioSource: String, Codable, CaseIterable, Sendable {
    /// The microphone: the user.
    case me
    /// The meeting app's output: everybody else.
    case others
}

public struct TranscriptSegment: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var source: AudioSource
    /// Diarized label for `.others`, when an engine provides one.
    public var speaker: String?
    public var text: String
    /// Seconds since the meeting started.
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), source: AudioSource, speaker: String? = nil, text: String, start: TimeInterval, end: TimeInterval) {
        self.id = id
        self.source = source
        self.speaker = speaker
        self.text = text
        self.start = start
        self.end = end
    }
}

public struct MeetingInsight: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case decision, actionItem, question, fact
        /// The user was called on. `detail` holds the suggested answer.
        case mention
    }
    public var id: UUID
    public var kind: Kind
    public var text: String
    public var detail: String?
    /// Person responsible for an action item.
    public var owner: String?
    public var time: TimeInterval
    /// Where the detail came from, e.g. "Notion: Roadmap Q1".
    public var sources: [String]
    public var isDone: Bool

    public init(
        id: UUID = UUID(), kind: Kind, text: String, detail: String? = nil, owner: String? = nil,
        time: TimeInterval, sources: [String] = [], isDone: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.detail = detail
        self.owner = owner
        self.time = time
        self.sources = sources
        self.isDone = isDone
    }
}

public struct MeetingShot: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// File name inside the meeting's folder.
    public var fileName: String
    public var time: TimeInterval
    /// Text recognised in the image.
    public var recognizedText: String

    public init(id: UUID = UUID(), fileName: String, time: TimeInterval, recognizedText: String = "") {
        self.id = id
        self.fileName = fileName
        self.time = time
        self.recognizedText = recognizedText
    }
}

public struct Meeting: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var appName: String
    public var startedAt: Date
    public var endedAt: Date?
    public var attendees: [String]
    /// What it belongs to in the calendar. `nil` for one that nobody had scheduled.
    public var event: LinkedEvent?
    /// The language it was transcribed in, as in "pt-BR". `nil` when the engine heard any, or in meetings from before.
    public var language: String?
    /// Markdown.
    public var summary: String
    /// Also what the suggested answers may reach. `nil` is everything.
    public var projectID: UUID?

    public init(
        id: UUID = UUID(), title: String, appName: String, startedAt: Date = Date(), endedAt: Date? = nil,
        attendees: [String] = [], event: LinkedEvent? = nil, language: String? = nil, summary: String = "", projectID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.appName = appName
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.attendees = attendees
        self.event = event
        self.language = language
        self.summary = summary
        self.projectID = projectID
    }
}

extension Meeting {
    /// What a meeting that nobody named is called.
    public static func untitled(in app: String) -> String {
        app.isEmpty ? L("Reunião", "Meeting") : L("Reunião no \(app)", "\(app) meeting")
    }

    /// Puts it with an event, or with none. The name and the people come from there, but a name that the person gave stays.
    /// - Parameter given: other names that the app had given it.
    public mutating func link(to event: CalendarEvent?, replacing given: [String] = []) {
        let old = title.trimmingCharacters(in: .whitespacesAndNewlines), new = event?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if old.isEmpty || ([self.event?.title, Self.untitled(in: appName)] + given).contains(title) {
            title = new.isEmpty ? Self.untitled(in: appName) : new
        }
        if event != nil || self.event != nil { attendees = event?.attendees ?? [] }
        self.event = event.map(LinkedEvent.init)
    }
}

public struct MeetingRecord: Hashable, Sendable {
    public var meeting: Meeting
    public var segments: [TranscriptSegment]
    public var insights: [MeetingInsight]
    public var shots: [MeetingShot]
    public init(meeting: Meeting, segments: [TranscriptSegment] = [], insights: [MeetingInsight] = [], shots: [MeetingShot] = []) {
        self.meeting = meeting
        self.segments = segments
        self.insights = insights
        self.shots = shots
    }
}

/// What a line of a list tells about a meeting besides its title and when it was.
public struct MeetingDigest: Hashable, Sendable {
    public var openTasks: Int
    /// Without those the person put aside.
    public var decisions: Int
    /// Who was invited or, without an invitation, who was heard, in the order they first spoke.
    public var people: [String]

    public init(openTasks: Int = 0, decisions: Int = 0, people: [String] = []) {
        self.openTasks = openTasks
        self.decisions = decisions
        self.people = people
    }

    public init(_ record: MeetingRecord) {
        self.init(
            openTasks: record.insights.count { $0.kind == .actionItem && !$0.isDone },
            decisions: record.insights.count { $0.kind == .decision && !$0.isDone },
            people: record.meeting.attendees.isEmpty
                ? Self.people(heard: record.segments.lazy.filter { $0.source == .others }.compactMap(\.speaker)) : record.meeting.attendees
        )
    }

    /// Each name once.
    public static func people(heard speakers: some Sequence<String>) -> [String] {
        var names: [String] = []
        for speaker in speakers {
            let name = speaker.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names
    }
}

public protocol MeetingsRepository: Sendable {
    /// - Parameter projectID: `nil` for every project.
    func meetings(in projectID: UUID?, limit: Int) async throws -> [Meeting]
    /// For the lines of a list. A whole record can have hours of transcript.
    func digests(of ids: [UUID]) async throws -> [UUID: MeetingDigest]
    func record(id: UUID) async throws -> MeetingRecord?
    /// The ones of an event that repeats, most recent first. See `LinkedEvent.series`.
    func meetings(inSeries series: String, limit: Int) async throws -> [Meeting]
    /// One that exists keeps its project and its event, so that a copy read before a change does not undo it. Moving is
    /// `ProjectsRepository.assign`, and the event is `link`.
    func save(_ meeting: Meeting) async throws
    /// Puts it with an event, or with none. See `Meeting.link`.
    func link(_ id: UUID, to event: CalendarEvent?) async throws
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) async throws
    func save(_ insight: MeetingInsight, in meetingID: UUID) async throws
    func save(_ shot: MeetingShot, in meetingID: UUID) async throws
    /// Saving it again brings it back.
    func deleteInsight(id: UUID, from meetingID: UUID) async throws
    /// Deletes the record and its files.
    func delete(id: UUID) async throws
    /// Deletes one image and its file.
    func deleteShot(id: UUID, from meetingID: UUID) async throws
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)]
    /// Folder for the meeting's images.
    func folder(for meetingID: UUID) throws -> URL
    func changes() -> AsyncStream<Void>
}

extension MeetingsRepository {
    public func meetings(limit: Int) async throws -> [Meeting] { try await meetings(in: nil, limit: limit) }
    public func search(_ query: String, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)] {
        try await search(query, in: nil, limit: limit)
    }

    // For those that have every record at hand.

    public func meetings(inSeries series: String, limit: Int) async throws -> [Meeting] {
        Array(try await meetings(limit: .max).filter { $0.event?.series == series }.prefix(limit))
    }

    public func link(_ id: UUID, to event: CalendarEvent?) async throws {
        guard var meeting = try await record(id: id)?.meeting else { return }
        meeting.link(to: event)
        try await save(meeting)
    }

    public func digests(of ids: [UUID]) async throws -> [UUID: MeetingDigest] {
        var digests: [UUID: MeetingDigest] = [:]
        for id in ids { digests[id] = try await record(id: id).map(MeetingDigest.init) }
        return digests
    }
}
