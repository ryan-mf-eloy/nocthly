import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// What an "@" can point to, while somebody writes one. Nothing is read before that.
@Observable
final class MentionModel {
    let field = NMentionField()
    private(set) var items: [MessageReference] = []
    private(set) var selection = 0

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let now: () -> Date

    private static let limit = 12
    /// Of each kind, before anything is typed.
    private static let first = 3

    init(services: AppServices, now: @escaping () -> Date = { Date() }) {
        self.services = services
        self.now = now
    }

    var chosen: MessageReference? { items.indices.contains(selection) ? items[selection] : nil }

    func move(by step: Int) {
        guard !items.isEmpty else { return }
        selection = (selection + step + items.count) % items.count
    }

    func point(at index: Int) { selection = index }

    func close() {
        if !items.isEmpty { items = [] }
        selection = 0
    }

    /// Finds what `field` asks for.
    func look(in project: UUID?) async {
        guard let query = field.query else { return close() }
        let found = await find(query.trimmingCharacters(in: .whitespaces), in: project)
        // Another letter was typed meanwhile.
        guard !Task.isCancelled, field.query == query else { return }
        if items != found { items = found }
        selection = 0
    }

    func find(_ query: String, in project: UUID?) async -> [MessageReference] {
        async let notes = notes(query, in: project), meetings = meetings(query, in: project), events = events(query, in: project)
        async let connections = connections(in: project), others = others(in: project)
        let groups = await [notes, meetings, events, connections, others]
        if query.isEmpty { return Array(groups.flatMap { $0.prefix(Self.first) }.prefix(Self.limit)) }
        let ranked = groups.joined().enumerated().compactMap { index, item -> (rank: Int, index: Int, item: MessageReference)? in
            Self.rank(item, query).map { ($0, index, item) }
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.prefix(Self.limit).map(\.item)
    }

    /// How well it fits, the best first. `nil` when it does not.
    nonisolated static func rank(_ item: MessageReference, _ query: String) -> Int? {
        func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let name = plain(item.name), query = plain(query)
        if name.hasPrefix(query) { return 0 }
        if name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(query) }) { return 1 }
        // "@nota" and "@reunião" show what there is of the kind.
        if name.contains(query) { return 2 }
        return plain(item.summary).contains(query) ? 3 : nil
    }

    // MARK: Each kind

    private func notes(_ query: String, in project: UUID?) async -> [MessageReference] {
        let all = (try? await services.notes.notes(in: project)) ?? []
        return all.prefix(query.isEmpty ? Self.first : 300).map {
            MessageReference(kind: .note, target: $0.id.uuidString, name: $0.title, detail: day($0.updatedAt))
        }
        .filter { !$0.name.isEmpty }
    }

    private func meetings(_ query: String, in project: UUID?) async -> [MessageReference] {
        let all = (try? await services.meetings.meetings(in: project, limit: query.isEmpty ? Self.first : 200)) ?? []
        return all.map {
            MessageReference(kind: .meeting, target: $0.id.uuidString, name: $0.title.isEmpty ? $0.appName : $0.title, detail: day($0.startedAt))
        }
    }

    private func events(_ query: String, in project: UUID?) async -> [MessageReference] {
        let now = now(), week: TimeInterval = 7 * 86_400
        let all = (try? await services.calendar.events(from: query.isEmpty ? now : now.addingTimeInterval(-week), to: now.addingTimeInterval(week))) ?? []
        let ours = await services.meetingControl.events(all, in: project)
        // One that repeats is found once, in the time that is next.
        var seen: Set<String> = []
        let ahead = ours.filter { $0.end > now }.sorted { $0.start < $1.start } + ours.filter { $0.end <= now }.sorted { $0.start > $1.start }
        return ahead.filter { !$0.title.isEmpty && seen.insert($0.title).inserted }.map { event in
            MessageReference(
                kind: .event, target: event.id, name: event.title, detail: day(event.start, hasTime: !event.isAllDay), facts: Self.facts(of: event), url: event.url
            )
        }
    }

    private func connections(in project: UUID?) async -> [MessageReference] {
        let allowed = project.flatMap { services.projectDesk.project($0)?.connections }
        let states = await services.connections.currentStates().filter { $0.config.isEnabled && allowed?.contains($0.id) ?? true }
        return states.map { MessageReference(
            kind: .connection, target: $0.id.uuidString, name: $0.config.name, detail: $0.config.account ?? "", serviceID: $0.config.catalogID
        ) }
    }

    /// From inside a project, the others cannot be reached.
    private func others(in project: UUID?) async -> [MessageReference] {
        let skills = (await services.skills?.active() ?? []).map { MessageReference(kind: .skill, target: $0.name, name: $0.displayName, detail: $0.about) }
        guard project == nil else { return skills }
        return skills + services.projectDesk.projects.map { MessageReference(kind: .project, target: $0.id.uuidString, name: $0.name) }
    }

    private func day(_ date: Date, hasTime: Bool = false) -> String {
        let style = Date.FormatStyle(locale: AppLanguage.current.locale).day().month(.abbreviated)
        return date.formatted(hasTime ? style.hour().minute() : style).replacing(".", with: "")
    }

    private static func facts(of event: CalendarEvent) -> String {
        let style = Date.ISO8601FormatStyle(timeZone: .current)
        return [
            event.title, "From \(event.start.formatted(style)) to \(event.end.formatted(style))\(event.isAllDay ? ", all day" : "")",
            event.attendees.isEmpty ? nil : "People: \(event.attendees.prefix(40).joined(separator: ", "))", event.location.map { "Where: \($0)" },
            event.joinURL.map { "Call: \($0.absoluteString)" }, event.calendarName.isEmpty ? nil : "Calendar: \(event.calendarName)",
        ].compactMap(\.self).joined(separator: "\n")
    }
}
