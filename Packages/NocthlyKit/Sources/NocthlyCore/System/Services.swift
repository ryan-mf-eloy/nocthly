import Foundation

public protocol SecretStore: Sendable {
    func secret(for key: String) throws -> String?
    /// `nil` deletes the secret.
    func setSecret(_ value: String?, for key: String) throws
}

/// For tests and demos.
public final class InMemorySecretStore: SecretStore {
    private let values: MutexBox<[String: String]>
    public init(_ values: [String: String] = [:]) { self.values = MutexBox(values) }
    public func secret(for key: String) -> String? { values.withLock { $0[key] } }
    public func setSecret(_ value: String?, for key: String) { values.withLock { $0[key] = value } }
}

public enum PermissionKind: String, CaseIterable, Codable, Sendable {
    case microphone, systemAudio, speechRecognition, screenRecording, calendar, reminders
}

public enum PermissionStatus: String, Codable, Sendable {
    case granted, denied, notDetermined
    /// macOS offers no way to ask, e.g. for system audio before the first use.
    case unknown
}

public protocol PermissionsService: Sendable {
    func status(of kind: PermissionKind) async -> PermissionStatus
    /// Shows the system prompt when there is one; otherwise opens the right Settings pane.
    func request(_ kind: PermissionKind) async -> PermissionStatus
    func openSettings(for kind: PermissionKind) async
}

public struct CalendarEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarName: String
    /// "#RRGGBB"
    public var colorHex: String
    public var attendees: [String]
    public var joinURL: URL?
    public var location: String?
    /// The event in its calendar.
    public var url: URL?

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarName: String = "",
        colorHex: String = "#7C7CFF", attendees: [String] = [], joinURL: URL? = nil, location: String? = nil, url: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarName = calendarName
        self.colorHex = colorHex
        self.attendees = attendees
        self.joinURL = joinURL
        self.location = location
        self.url = url
    }
}

public protocol CalendarService: Sendable {
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent]
    func changes() -> AsyncStream<Void>
    func addReminder(title: String, notes: String?, due: Date?) async throws
}
