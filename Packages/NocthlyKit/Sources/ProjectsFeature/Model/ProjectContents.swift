import Foundation
import NocthlyCore

/// What a project holds, by kind.
nonisolated enum ProjectKind: CaseIterable, Hashable, Sendable {
    case meeting, note, conversation

    init(_ item: ProjectItemID) {
        self = switch item {
        case .meeting: .meeting
        case .note: .note
        case .conversation: .conversation
        }
    }

    var symbol: String {
        switch self {
        case .meeting: "waveform"
        case .note: "note.text"
        case .conversation: "bubble.left"
        }
    }

    var name: String {
        switch self {
        case .meeting: L("Reunião", "Meeting")
        case .note: L("Nota", "Note")
        case .conversation: L("Conversa", "Conversation")
        }
    }

    var pluralName: String {
        switch self {
        case .meeting: L("Reuniões", "Meetings")
        case .note: L("Notas", "Notes")
        case .conversation: L("Conversas", "Conversations")
        }
    }

    /// "1 nota", "3 reuniões"
    func count(_ number: Int) -> String {
        "\(number) \((number == 1 ? name : pluralName).lowercased(with: AppLanguage.current.locale))"
    }
}

/// How much of each kind is in a project.
nonisolated struct ProjectGlance: Equatable, Sendable {
    private(set) var counts: [ProjectKind: Int]

    init(_ items: [ProjectItem]) { counts = items.reduce(into: [:]) { $0[ProjectKind($1.id), default: 0] += 1 } }

    subscript(kind: ProjectKind) -> Int { counts[kind] ?? 0 }

    var kinds: [ProjectKind] { ProjectKind.allCases.filter { self[$0] > 0 } }

    /// "3 reuniões, 5 notas e 1 conversa". Empty when there is nothing.
    var words: String {
        kinds.map { $0.count(self[$0]) }.formatted(.list(type: .and).locale(AppLanguage.current.locale))
    }

    /// What becomes of it when the project is deleted.
    var farewell: String {
        switch counts.values.reduce(0, +) {
        case 0: L("Não há nada nele.", "There is nothing in it.")
        case 1: L("Nada do que está nele é apagado: \(words) fica sem projeto.", "Nothing in it is deleted: \(words) stays, without a project.")
        default: L("Nada do que está nele é apagado: \(words) ficam sem projeto.", "Nothing in it is deleted: \(words) stay, without a project.")
        }
    }
}

/// Things that happened around the same time.
nonisolated struct ProjectDays: Equatable, Identifiable, Sendable {
    var title: String
    var items: [ProjectItem]
    var id: String { title }

    static func groups(
        _ items: [ProjectItem], now: Date, calendar: Calendar = .current, locale: Locale = AppLanguage.current.locale
    ) -> [ProjectDays] {
        var groups: [ProjectDays] = []
        for item in items.sorted(by: { $0.date > $1.date }) {
            let title = title(for: item.date, now: now, calendar: calendar, locale: locale)
            if groups.last?.title == title { groups[groups.count - 1].items.append(item) }
            else { groups.append(ProjectDays(title: title, items: [item])) }
        }
        return groups
    }

    private static func title(for date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return L("Hoje", "Today")
        case 1: return L("Ontem", "Yesterday")
        case 2...7: return L("Últimos 7 dias", "Last 7 days")
        default:
            var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide)
            // The year goes without saying while it is this one.
            if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
            let month = date.formatted(style)
            return month.prefix(1).uppercased(with: locale) + month.dropFirst()
        }
    }

    /// The hour for today, the day for the rest: the group already says roughly when.
    static func time(of item: ProjectItem, now: Date, calendar: Calendar = .current, locale: Locale = AppLanguage.current.locale) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return item.date.formatted(calendar.isDate(item.date, inSameDayAs: now) ? style.hour().minute() : style.day().month(.abbreviated))
    }
}
