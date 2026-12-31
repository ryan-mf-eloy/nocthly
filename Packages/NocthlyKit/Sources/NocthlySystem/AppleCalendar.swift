import AppKit
import EventKit
import Foundation
import NocthlyCore

/// The calendars of the accounts of this Mac, and Reminders, through EventKit.
public actor AppleCalendar: CalendarSource, CalendarSources {
    public nonisolated let id = "mac"
    /// EventKit answers from the disk of this Mac.
    public nonisolated let freshness = Duration.zero

    /// Made when first allowed: one made before the person gives access can keep answering with nothing.
    private lazy var store = EKEventStore()
    private lazy var reminders = EKEventStore()
    private lazy var calendarApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal")
    private var lastLook: ContinuousClock.Instant?
    private let askForReminders: @Sendable () async -> Bool

    /// - Parameter askForReminders: asks through `PermissionCenter`, which takes the panel out of the way of macOS's question.
    public init(askForReminders: @escaping @Sendable () async -> Bool) { self.askForReminders = askForReminders }

    private static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    public func sources() -> [any CalendarSource] { Self.isAllowed ? [self] : [] }

    /// Asks the servers of the accounts for what is new, when macOS finds it is time. An account that was just added comes too.
    public func refresh() {
        guard Self.isAllowed else { return }
        lastLook = .now
        store.refreshSourcesIfNecessary()
    }

    public func accounts() -> [CalendarAccount] {
        guard Self.isAllowed else { return [] }
        return MacCalendars.accounts(store.sources.map { source in
            MacCalendars.Source(
                id: source.sourceIdentifier, title: source.title, kind: Self.kind(of: source.sourceType),
                calendars: source.calendars(for: .event).map {
                    CalendarAccount.Item(id: $0.calendarIdentifier, name: $0.title, colorHex: Self.hex($0.cgColor))
                }
            )
        })
    }

    public func events(from start: Date, to end: Date, hidden: Set<String>) throws -> [CalendarEvent] {
        guard Self.isAllowed else { return [] }
        // Not each time: what comes changes the store, and then everybody asks again.
        if lastLook.map({ .now - $0 > .seconds(300) }) ?? true { refresh() }
        let shown = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would be all of them.
        guard !shown.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: shown))
            .filter { $0.status != .canceled && Self.answer(to: $0) != .declined }
            .map { convert($0) }
    }

    /// EventKit reads the answer of the person and cannot change it: "EventKit cannot add participants to an event nor change
    /// participant information", https://developer.apple.com/documentation/eventkit/ekparticipant
    public func reply(_ reply: EventReply, to event: CalendarEvent) throws { throw CocoaError(.featureUnsupported) }

    public func create(_ draft: CalendarDraft, in calendarID: String?) throws -> CalendarEvent {
        guard Self.isAllowed else { throw CalendarFailure.nowhereToCreate }
        guard draft.guests.isEmpty else { throw CalendarFailure.cannotInvite }
        let main = store.defaultCalendarForNewEvents
        let named = calendarID.flatMap { id in store.calendar(withIdentifier: id) ?? calendar(ofAccount: id, main: main) }
        if calendarID != nil, named == nil { throw CalendarFailure.accountGone }
        guard let calendar = named ?? main else { throw CalendarFailure.nowhereToCreate }
        guard calendar.allowsContentModifications else { throw CalendarError.readOnly(calendar.title) }
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.startDate = draft.start
        event.isAllDay = draft.isAllDay
        // EventKit counts the last day in, and the draft ends at the midnight after it.
        event.endDate = draft.isAllDay ? max(draft.end.addingTimeInterval(-1), draft.start) : draft.end
        event.location = draft.location
        event.notes = draft.notes
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        return convert(event)
    }

    /// The main one when it is of this account, or the first that takes events.
    private func calendar(ofAccount id: String, main: EKCalendar?) -> EKCalendar? {
        let own = store.sources.filter { MacCalendars.accountID(of: $0.sourceIdentifier, kind: Self.kind(of: $0.sourceType)) == id }
            .flatMap { $0.calendars(for: .event) }
        return own.first { $0.calendarIdentifier == main?.calendarIdentifier }
            ?? own.filter(\.allowsContentModifications).min { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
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

    private static func answer(to event: EKEvent) -> EKParticipantStatus? {
        event.attendees?.first(where: \.isCurrentUser)?.participantStatus
    }

    private static func kind(of type: EKSourceType) -> MacCalendars.Source.Kind {
        switch type {
        case .exchange: .exchange
        case .calDAV, .mobileMe: .calDAV
        case .subscribed: .subscribed
        case .birthdays: .birthdays
        case .local: .local
        @unknown default: .calDAV
        }
    }

    private func convert(_ event: EKEvent) -> CalendarEvent {
        let isWaiting = Self.answer(to: event) == .pending
        return CalendarEvent(
            // Recurring events share an identifier, so the start date tells occurrences apart.
            id: "\(event.eventIdentifier ?? event.calendarItemIdentifier)@\(Int(event.startDate.timeIntervalSince1970))",
            title: event.title ?? "",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            calendarName: event.calendar?.title ?? "",
            colorHex: Self.hex(event.calendar?.cgColor),
            attendees: (event.attendees ?? []).filter { !$0.isCurrentUser }.compactMap(\.name),
            joinURL: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]),
            location: event.location,
            // Apple documents no address for one event, so this opens the app it is answered in.
            url: isWaiting ? calendarApp : nil,
            uid: event.calendarItemExternalIdentifier,
            accountID: (event.calendar?.source).map { MacCalendars.accountID(of: $0.sourceIdentifier, kind: Self.kind(of: $0.sourceType)) },
            calendarID: event.calendar?.calendarIdentifier,
            awaitsReply: isWaiting ? true : nil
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
    case readOnly(String)

    public var errorDescription: String? {
        switch self {
        case .remindersDenied:
            L("O acesso aos Lembretes está desligado nos Ajustes do Sistema.", "Access to Reminders is off in System Settings.")
        case .readOnly(let name): L("A agenda “\(name)” é só para leitura.", "The calendar “\(name)” is read-only.")
        }
    }
}
