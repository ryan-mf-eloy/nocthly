import Foundation
import NocthlyCore
import Observation

/// Questions about one meeting. One answer is written at a time.
@Observable
final class AskModel {
    struct Exchange: Hashable, Identifiable {
        enum State: Hashable {
            case writing, done
            /// Stopped by the person, who took the meeting away or quit the app.
            case stopped
            case failed(String)
        }

        let id: UUID
        var question: String
        var answer = ""
        var state = State.writing
        var askedAt = Date()
    }

    let meetingID: UUID
    var draft = ""
    private(set) var exchanges: [Exchange] = []
    /// The answer that was put away with its button. It stays in the history.
    private(set) var closed: UUID?
    @ObservationIgnored private let control: any MeetingControlling
    @ObservationIgnored private var running: Task<Void, Never>?
    /// An answer begins to be written, and ends, whatever the screen shows.
    @ObservationIgnored var onStart: () -> Void = {}
    @ObservationIgnored var onEnd: (Exchange) -> Void = { _ in }

    /// Fast models send many words per second; the screen needs no more than this.
    private static let refreshInterval: Duration = .milliseconds(40)

    init(meetingID: UUID, control: any MeetingControlling) {
        self.meetingID = meetingID
        self.control = control
    }

    var isWriting: Bool { exchanges.last?.state == .writing }
    /// The one to show without looking for it.
    var latest: Exchange? { exchanges.last.flatMap { $0.id == closed ? nil : $0 } }
    var canAsk: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isWriting }

    /// Asks what is in the field.
    func ask() {
        guard canAsk else { return }
        let question = draft
        draft = ""
        ask(question)
    }

    func ask(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isWriting else { return }
        let exchange = Exchange(id: UUID(), question: question)
        exchanges.append(exchange)
        run(exchange)
    }

    func retry(_ id: UUID) {
        guard !isWriting, let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        // It becomes the latest one again.
        var exchange = exchanges.remove(at: index)
        exchange.answer = ""
        exchange.state = .writing
        exchange.askedAt = Date()
        exchanges.append(exchange)
        closed = nil
        run(exchange)
    }

    /// Keeps what was already written.
    func stop() {
        guard isWriting else { return }
        running?.cancel()
        running = nil
        if let id = exchanges.last?.id { update(id) { $0.state = .stopped } }
        if let last = exchanges.last { onEnd(last) }
    }

    /// Brings an answer in front of everything that came after it.
    func reveal(_ id: UUID) {
        guard !isWriting, let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        var exchange = exchanges.remove(at: index)
        exchange.askedAt = Date()
        exchanges.append(exchange)
        closed = nil
    }

    func close() {
        stop()
        closed = exchanges.last?.id
    }

    private func run(_ exchange: Exchange) {
        onStart()
        let answers = control.ask(exchange.question, about: meetingID)
        running = Task { [weak self] in
            var latest = ""
            var lastRefresh: ContinuousClock.Instant?
            do {
                for try await answer in answers {
                    latest = answer
                    let now = ContinuousClock.now
                    if let lastRefresh, now - lastRefresh < Self.refreshInterval { continue }
                    lastRefresh = now
                    self?.show(latest, in: exchange.id)
                }
                guard !Task.isCancelled else { return }
                let isEmpty = latest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                self?.end(exchange.id, answer: latest, state: isEmpty ? .failed(L("O modelo não respondeu.", "The model did not answer.")) : .done)
            } catch {
                guard !Task.isCancelled else { return }
                self?.end(exchange.id, answer: latest, state: .failed(error.localizedDescription))
            }
        }
    }

    private func show(_ answer: String, in id: UUID) {
        update(id) { if $0.state == .writing { $0.answer = answer } }
    }

    private func end(_ id: UUID, answer: String, state: Exchange.State) {
        guard exchanges.contains(where: { $0.id == id && $0.state == .writing }) else { return }
        update(id) {
            $0.answer = answer
            $0.state = state
        }
        if let ended = exchanges.first(where: { $0.id == id }) { onEnd(ended) }
    }

    private func update(_ id: UUID, _ change: (inout Exchange) -> Void) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        change(&exchanges[index])
    }
}
