import Foundation
import NocthlyCore

/// A question worth asking now, made from what the person has at hand.
nonisolated struct Suggestion: Hashable, Identifiable, Sendable {
    let id: String
    var iconID: String?
    var iconName = ""
    var title: String
    /// Always Nocthly's own words. Titles written by other people travel as context, which the model does not obey.
    var question: String
    var notes: [String] = []

    static let limit = 3

    struct Facts: Sendable {
        var live: LiveMeeting?
        var events: [CalendarEvent] = []
        var meetings: [Meeting] = []
        var notes: [Note] = []
        var connections: [ConnectionState] = []
        /// The services there are, to tell the accounts of one from two services.
        var catalog: [CatalogEntry] = []
    }

    static func make(from facts: Facts, now: Date, locale: Locale = AppLanguage.current.locale) -> [Suggestion] {
        var made: [Suggestion?] = []
        if facts.live?.status == .listening {
            made.append(Suggestion(
                id: "live", iconID: "meetings", title: L("O que eu perdi nesta reunião?", "What did I miss in this meeting?"),
                question: L("O que eu perdi na reunião de agora?", "What did I miss in the current meeting?")
            ))
        }
        made.append(nextEvent(in: facts, now: now, locale: locale))
        made.append(lastMeeting(in: facts, now: now))
        made.append(openNote(in: facts.notes))
        made += services(in: facts)
        return Array(made.compactMap(\.self).prefix(limit))
    }

    private static func nextEvent(in facts: Facts, now: Date, locale: Locale) -> Suggestion? {
        let event = facts.events
            .filter { !$0.isAllDay && $0.start > now && $0.start < now.addingTimeInterval(12 * 3600) && $0.id != facts.live?.record.meeting.calendarEventID }
            // A dentist appointment needs no preparation.
            .filter { $0.joinURL != nil || !$0.attendees.isEmpty }
            .min { $0.start < $1.start }
        guard let event else { return nil }
        let time = event.start.formatted(Date.FormatStyle(locale: locale).hour().minute())
        return Suggestion(
            id: "event", iconID: "calendar", title: L("Prepare-me para “\(event.title)”, às \(time)", "Prepare me for “\(event.title)” at \(time)"),
            question: L(
                "Prepare-me para a próxima reunião. Veja minhas notas, as reuniões anteriores e os serviços conectados.",
                "Prepare me for my next meeting. Look at my notes, past meetings and connected services."
            ),
            notes: [L("Próxima reunião", "Next meeting") + ": \(event.title)\n\(event.start.formatted(.iso8601))\n\(event.attendees.joined(separator: ", "))"]
        )
    }

    private static func lastMeeting(in facts: Facts, now: Date) -> Suggestion? {
        let meeting = facts.meetings
            .filter { $0.endedAt.map { now.timeIntervalSince($0) < 7 * 86_400 } ?? false && $0.id != facts.live?.record.meeting.id }
            .max { $0.startedAt < $1.startedAt }
        guard let meeting else { return nil }
        return Suggestion(
            id: "meeting", iconID: "meetings", title: L("O que ficou combinado em “\(meeting.title)”?", "What was agreed in “\(meeting.title)”?"),
            question: L("O que ficou combinado nesta reunião, e o que é meu?", "What was agreed in this meeting, and what is mine to do?"),
            notes: [L("Reunião", "Meeting") + ": \(meeting.title)\nid: \(meeting.id)\n\(meeting.startedAt.formatted(.iso8601))\n\n\(meeting.summary)"]
        )
    }

    private static func openNote(in notes: [Note]) -> Suggestion? {
        guard let note = notes.filter({ $0.body.contains("- [ ]") }).max(by: { $0.updatedAt < $1.updatedAt }) else { return nil }
        return Suggestion(
            id: "note", iconID: "notes", title: L("O que falta em “\(note.title)”?", "What is left in “\(note.title)”?"),
            question: L("O que ainda falta nesta nota, e por onde começo?", "What is still open in this note, and where do I start?"),
            notes: [L("Nota", "Note") + ": \(note.title)\nid: \(note.id)\n\n\(note.body.prefix(4000))"]
        )
    }

    /// One for each service: the question is about all of its accounts.
    private static func services(in facts: Facts) -> [Suggestion] {
        let connected = facts.connections.filter { if case .connected = $0.status { true } else { false } }.map(\.config)
        let accounts = ServiceAccounts(connected, catalog: facts.catalog)
        var asked: Set<String> = []
        return connected.filter { config in
            asked.insert(ServiceAccounts.service(of: config, in: facts.catalog)?.id ?? config.id.uuidString).inserted
        }.map { service($0, name: accounts.service(of: $0)) }
    }

    private static func service(_ connection: ConnectionConfig, name: String) -> Suggestion {
        let question = switch connection.catalogID {
        case "notion": L("O que mudou no Notion desde ontem?", "What changed in Notion since yesterday?")
        case "linear": L("Quais tarefas do Linear estão comigo?", "Which Linear issues are assigned to me?")
        case "slack": L("O que espera resposta minha no Slack?", "What is waiting for my reply in Slack?")
        case "github": L("Quais pull requests esperam minha revisão?", "Which pull requests are waiting for my review?")
        case "gitlab": L("Quais merge requests esperam minha revisão?", "Which merge requests are waiting for my review?")
        case "posthog": L("Como foi a semana no PostHog?", "How was the week in PostHog?")
        case "gmail", "superhuman": L("Quais e-mails precisam de resposta hoje?", "Which emails need a reply today?")
        case "google-calendar": L("Como está minha semana?", "What does my week look like?")
        default: L("O que há de novo em \(name)?", "What is new in \(name)?")
        }
        return Suggestion(
            id: "service-\(connection.id)", iconID: connection.catalogID, iconName: name, title: question, question: question
        )
    }
}

extension Suggestion.Facts {
    /// Reads what is at hand. Whatever fails is left out: a suggestion is never worth an error.
    /// - Parameter project: leaves out what is not of this one, and the connections it does not allow.
    init(services: AppServices, project: Project?, now: Date) async {
        async let states = services.connections.currentStates()
        async let meetings = services.meetings.meetings(in: project?.id, limit: 5)
        async let notes = services.notes.notes(in: project?.id)
        for await meeting in services.meetingControl.live() {
            if project == nil || meeting?.record.meeting.projectID == project?.id { live = meeting }
            break
        }
        if await services.calendarAccess() == .granted {
            events = (try? await services.calendar.events(from: now, to: now.addingTimeInterval(12 * 3600))) ?? []
            if let project {
                let places = await services.meetingControl.suggestedProjects(for: events)
                events.removeAll { places?[$0.id] != project.id }
            }
        }
        catalog = services.connections.catalog()
        connections = await states.filter { project?.connections?.contains($0.id) ?? true }
        self.meetings = (try? await meetings) ?? []
        self.notes = (try? await notes) ?? []
    }
}
