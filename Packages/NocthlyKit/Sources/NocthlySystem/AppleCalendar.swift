import CoreGraphics
import EventKit
import Foundation
import NocthlyCore

/// Calendar and Reminders through EventKit.
public actor AppleCalendar: CalendarService {
    /// Made when first allowed: one made before the person gives access can keep answering with nothing.
    private lazy var store = EKEventStore()
    private lazy var reminders = EKEventStore()
    private let askForReminders: @Sendable () async -> Bool

    /// - Parameter askForReminders: asks through `PermissionCenter`, which takes the panel out of the way of macOS's question.
    public init(askForReminders: @escaping @Sendable () async -> Bool) { self.askForReminders = askForReminders }

    public func events(from start: Date, to end: Date) throws -> [CalendarEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { event in
                event.status != .canceled
                    && event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
            }
            .map(Self.convert)
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    public nonisolated func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in () }) {
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func addReminder(title: String, notes: String?, due: Date?) async throws {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: break
        case .notDetermined, .writeOnly: guard await askForReminders() else { throw CalendarError.remindersDenied }
        // Asking after a no leads to System Settings, where nobody is taken without wanting to.
        default: throw CalendarError.remindersDenied
        }
        let reminder = EKReminder(eventStore: reminders)
        reminder.title = title
        reminder.notes = notes
        reminder.calendar = reminders.defaultCalendarForNewReminders()
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        }
        try reminders.save(reminder, commit: true)
    }

    private static func convert(_ event: EKEvent) -> CalendarEvent {
        CalendarEvent(
            // Recurring events share an identifier, so the start date tells occurrences apart.
            id: "\(event.eventIdentifier ?? event.calendarItemIdentifier)@\(Int(event.startDate.timeIntervalSince1970))",
            title: event.title ?? "",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            calendarName: event.calendar?.title ?? "",
            colorHex: hex(event.calendar?.cgColor),
            attendees: (event.attendees ?? []).filter { !$0.isCurrentUser }.compactMap(\.name),
            joinURL: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes])
        )
    }

    private static func hex(_ color: CGColor?) -> String {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = color?.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3
        else { return "#7C7CFF" }
        return "#" + parts.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}

public enum CalendarError: LocalizedError {
    case remindersDenied
    public var errorDescription: String? {
        L("O acesso aos Lembretes está desligado nos Ajustes do Sistema.", "Access to Reminders is off in System Settings.")
    }
}
