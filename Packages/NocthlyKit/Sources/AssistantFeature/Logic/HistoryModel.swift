import Foundation
import NocthlyCore
import Observation

/// Conversations that happened around the same time.
nonisolated struct HistoryGroup: Equatable, Identifiable, Sendable {
    var title: String
    var conversations: [Conversation]
    var id: String { title }

    static func groups(
        _ conversations: [Conversation], now: Date, calendar: Calendar = .current, locale: Locale = AppLanguage.current.locale
    ) -> [HistoryGroup] {
        var groups: [HistoryGroup] = []
        for conversation in conversations.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let title = title(for: conversation.updatedAt, now: now, calendar: calendar, locale: locale)
            if groups.last?.title == title { groups[groups.count - 1].conversations.append(conversation) }
            else { groups.append(HistoryGroup(title: title, conversations: [conversation])) }
        }
        return groups
    }

    private static func title(for date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return L("Hoje", "Today")
        case 1: return L("Ontem", "Yesterday")
        case 2...7: return L("Últimos 7 dias", "Last 7 days")
        case 8...30: return L("Últimos 30 dias", "Last 30 days")
        default:
            let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide).year()
            let month = date.formatted(style)
            return month.prefix(1).uppercased() + month.dropFirst()
        }
    }
}

/// The list of past conversations.
@Observable
final class HistoryModel {
    enum Phase: Equatable { case loading, loaded, failed }

    private static let limit = 500

    private(set) var phase = Phase.loading
    private(set) var groups: [HistoryGroup] = []
    private(set) var isEmpty = false
    private(set) var selection: UUID?
    /// The conversation whose title is being changed.
    private(set) var renaming: UUID?
    var newTitle = ""
    var query = "" { didSet { if query != oldValue { arrange() } } }

    @ObservationIgnored private var all: [Conversation] = []
    @ObservationIgnored private let repository: any ConversationsRepository
    @ObservationIgnored private let now: () -> Date

    init(repository: any ConversationsRepository, now: @escaping () -> Date = { Date() }) {
        self.repository = repository
        self.now = now
    }

    func follow() async {
        // First, so a change made during the first reading is not missed.
        let changes = repository.changes()
        await load()
        for await _ in changes { await load() }
    }

    func load() async {
        do {
            all = try await repository.conversations(limit: Self.limit)
            phase = .loaded
            arrange()
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }

    private var shown: [Conversation] { groups.flatMap(\.conversations) }

    private func arrange() {
        isEmpty = all.isEmpty
        let query = query.trimmingCharacters(in: .whitespaces)
        let matching = query.isEmpty ? all : all.filter { $0.title.localizedStandardContains(query) }
        groups = HistoryGroup.groups(matching, now: now())
        if !shown.contains(where: { $0.id == selection }) { selection = query.isEmpty ? nil : shown.first?.id }
    }

    func moveSelection(by step: Int) {
        let shown = shown
        guard !shown.isEmpty else { return }
        guard let index = shown.firstIndex(where: { $0.id == selection }) else {
            selection = step > 0 ? shown.first?.id : shown.last?.id
            return
        }
        selection = shown[min(max(index + step, 0), shown.count - 1)].id
    }

    /// The hour for today, the day for the rest: the group already says roughly when.
    func time(of conversation: Conversation) -> String {
        let style = Date.FormatStyle(locale: AppLanguage.current.locale)
        let isToday = Calendar.current.isDate(conversation.updatedAt, inSameDayAs: now())
        return conversation.updatedAt.formatted(isToday ? style.hour().minute() : style.day().month(.abbreviated))
    }

    // MARK: Changes

    func beginRenaming(_ conversation: Conversation) {
        newTitle = conversation.title
        renaming = conversation.id
    }

    func cancelRenaming() { renaming = nil }

    func finishRenaming() async throws {
        guard let id = renaming else { return }
        renaming = nil
        let title = newTitle.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Read again: an answer may have changed the rest of it.
        guard !title.isEmpty, var conversation = try await repository.conversation(id: id), conversation.title != title else { return }
        conversation.title = title
        try await repository.save(conversation)
    }

    /// Deletes a conversation and returns what brings it back.
    func delete(_ conversation: Conversation) async throws -> () async throws -> Void {
        let messages = try await repository.messages(in: conversation.id)
        try await repository.delete(id: conversation.id)
        return { [repository] in
            try await repository.save(conversation)
            for message in messages { try await repository.save(message, in: conversation.id) }
        }
    }
}
