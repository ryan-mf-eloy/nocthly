import Foundation
import NocthlyCore

extension MeetingController {
    /// Reads the settled transcript the extractor has not seen. A failure leaves it for the next time.
    /// - Returns: `false` when the model failed.
    @discardableResult
    func extractInsights(_ session: MeetingSession, minimum: Int) async -> Bool {
        while !Task.isCancelled {
            let settled = session.assembler.settled
            let new = settled[min(session.analysedCount, settled.count)...]
            guard !new.isEmpty, new.reduce(0, { $0 + $1.text.count }) >= minimum else { return true }
            guard let chunk = TranscriptFormatter.chunks(Array(new), limit: InsightExtractor.chunkSize, people: session.people).first
            else { return true }
            do {
                let changes = try await InsightExtractor(text: text).extract(
                    from: chunk, after: Array(settled.prefix(session.analysedCount).suffix(8)),
                    existing: session.dismissed + session.record.insights,
                    people: session.people, language: language(of: session)
                )
                guard !Task.isCancelled else { return true }
                session.analysedCount += chunk.count
                session.unreadableAnswers = 0
                session.modelProblem = nil
                await apply(changes, to: session)
            } catch is InsightExtractor.UnreadableAnswer {
                session.unreadableAnswers += 1
                // Twice the same nonsense: skip this part rather than ask forever.
                guard session.unreadableAnswers >= 2 else { continue }
                session.unreadableAnswers = 0
                session.analysedCount += chunk.count
            } catch {
                guard !Task.isCancelled else { return true }
                session.modelProblem = .model(error)
                publish(session)
                return false
            }
        }
        return true
    }

    private func apply(_ changes: InsightChanges, to session: MeetingSession) async {
        session.record.insights += changes.added
        publish(session)
        for insight in changes.added { save(insight, of: session) }

        guard !changes.updated.isEmpty else { return }
        // The person may have ticked the task meanwhile, or taken it away, and saving it would bring it back.
        await flushSaves(session)
        await readEdits(of: session)
        guard !Task.isCancelled else { return }
        for update in changes.updated {
            guard let index = session.record.insights.firstIndex(where: { $0.id == update.id }) else { continue }
            session.record.insights[index].owner = update.owner
            save(session.record.insights[index], of: session)
        }
        publish(session)
    }

    func language(of session: MeetingSession) -> SpokenLanguage {
        SpokenLanguage.detect(in: session.assembler.segments.suffix(60).map(\.text), locale: settings().meetings.locale)
    }
}
