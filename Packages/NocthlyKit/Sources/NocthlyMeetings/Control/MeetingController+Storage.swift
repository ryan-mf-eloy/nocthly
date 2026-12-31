import Foundation
import NocthlyCore

extension MeetingController {
    // MARK: Transcript

    /// Appends the settled paragraphs and writes the journal with the rest. One write at a time, in order.
    func persistTranscript(_ session: MeetingSession) {
        session.needsPersisting = true
        guard session.persistence == nil else { return }
        session.persistence = Task {
            try? await session.creation?.value
            while session.needsPersisting {
                session.needsPersisting = false
                await writeTranscript(session)
            }
            session.persistence = nil
        }
    }

    /// Persists and waits until everything was written, or failed to.
    func flushTranscript(_ session: MeetingSession) async {
        persistTranscript(session)
        while let persistence = session.persistence { await persistence.value }
    }

    private func writeTranscript(_ session: MeetingSession) async {
        let settled = session.assembler.settled
        let batch = Array(settled[min(session.storedCount, settled.count)...])
        if !batch.isEmpty {
            do {
                try await meetings.append(batch, to: session.id)
                session.storedCount += batch.count
                clearStorageProblem(session)
            } catch {
                reportStorageProblem(in: session)
            }
        }
        writeJournal(session)
    }

    /// Keeps what a crash would lose. Losing the journal itself is not worth a warning.
    private func writeJournal(_ session: MeetingSession) {
        guard let folder = try? meetings.folder(for: session.id) else { return }
        let settled = session.assembler.settled
        let journal = MeetingJournal(
            segments: Array(settled[min(session.storedCount, settled.count)...]) + session.assembler.open,
            insightsThrough: session.analysedCount == 0 ? 0 : settled.prefix(session.analysedCount).map(\.end).max() ?? 0
        )
        try? journal.write(to: folder)
    }

    func removeJournal(_ session: MeetingSession) {
        // Paragraphs that never reached the repository are only here.
        guard session.storedCount >= session.assembler.settled.count, let folder = try? meetings.folder(for: session.id) else { return }
        MeetingJournal.remove(from: folder)
    }

    // MARK: Meeting and insights

    func save(_ meeting: Meeting, of session: MeetingSession) {
        enqueue(in: session) { [meetings] in try await meetings.save(meeting) }
    }

    func move(_ session: MeetingSession, to project: UUID?) {
        let id = session.id
        enqueue(in: session, isMove: true) { [projects] in try await projects.assign(.meeting(id), to: project) }
    }

    func link(_ session: MeetingSession, to event: CalendarEvent?) {
        let id = session.id
        enqueue(in: session) { [meetings] in try await meetings.link(id, to: event) }
    }

    func save(_ insight: MeetingInsight, of session: MeetingSession) {
        let id = session.id
        enqueue(in: session, insight: insight.id) { [meetings] in try await meetings.save(insight, in: id) }
    }

    func flushSaves(_ session: MeetingSession) async {
        while session.pendingSaves > 0, let saving = session.saving { await saving.value }
    }

    /// Writes in order, in a task of its own: a database may refuse to write from a cancelled task, and stopping a
    /// meeting cancels almost everything.
    private func enqueue(
        in session: MeetingSession, insight: UUID? = nil, isMove: Bool = false, _ write: @escaping @Sendable () async throws -> Void
    ) {
        session.pendingSaves += 1
        session.saves += 1
        let previous = session.saving
        session.saving = Task {
            await previous?.value
            try? await session.creation?.value
            do {
                try await write()
                if let insight { session.unsavedInsights.remove(insight) }
                clearStorageProblem(session)
            } catch {
                if let insight { session.unsavedInsights.insert(insight) }
                // It is still in the project it was in: the screen and the answers go back there, and it can be moved again.
                if isMove { session.hasUnreadEdits = true }
                reportStorageProblem(in: session)
            }
            session.pendingSaves -= 1
            if session.pendingSaves == 0, session.hasUnreadEdits, session.isRunning { await readEdits(of: session) }
        }
    }

    private func reportStorageProblem(in session: MeetingSession) {
        guard session.storageProblem == nil else { return }
        session.storageProblem = .storage
        publish(session)
    }

    private func clearStorageProblem(_ session: MeetingSession) {
        guard session.storageProblem != nil, session.unsavedInsights.isEmpty,
              session.storedCount >= session.assembler.settled.count else { return }
        session.storageProblem = nil
        publish(session)
    }
}
