import Foundation
import NocthlyCore

/// Something that was answered in a meeting: what others asked the person, or what the person asked Nocthly.
struct AnswerItem: Hashable, Identifiable {
    enum Content: Hashable {
        case call(MeetingInsight)
        case exchange(AskModel.Exchange)
    }

    let content: Content
    let date: Date

    var id: UUID {
        switch content {
        case .call(let insight): insight.id
        case .exchange(let exchange): exchange.id
        }
    }

    var question: String {
        switch content {
        case .call(let insight): insight.text
        case .exchange(let exchange): exchange.question
        }
    }

    var answer: String {
        switch content {
        case .call(let insight): insight.detail ?? ""
        case .exchange(let exchange): exchange.answer
        }
    }

    var sources: [String] {
        if case .call(let insight) = content { insight.sources } else { [] }
    }

    /// The latest first.
    static func history(calls: [MeetingInsight], exchanges: [AskModel.Exchange], of meeting: Meeting, leavingOut current: UUID?) -> [AnswerItem] {
        let items = calls.map { AnswerItem(content: .call($0), date: meeting.startedAt.addingTimeInterval($0.time)) }
            + exchanges.map { AnswerItem(content: .exchange($0), date: $0.askedAt) }
        return items.filter { $0.id != current }.sorted { $0.date > $1.date }
    }
}
