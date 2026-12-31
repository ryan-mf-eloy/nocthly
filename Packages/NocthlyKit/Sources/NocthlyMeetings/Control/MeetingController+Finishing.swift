import Foundation
import NocthlyCore

extension MeetingController {
    /// How long the message about a failed summary stays on screen.
    private static let failureNotice: Duration = .seconds(8)
    /// A meeting without a single word is only kept after this long. Before that, it was started by mistake.
    private static let shortestSilence: TimeInterval = 30

    // MARK: End

    /// Stops listening and stores the transcript. Whoever arrives second waits for the first.
    func end(_ session: MeetingSession, summarizes: Bool = true) async {
        guard session.isRunning else {
            await session.closing?.value
            return
        }
        let wasListening = session.phase == .listening
        session.phase = .finishing
        session.record.meeting.endedAt = session.callLeftAt ?? clock.now()
        finishing[session.id] = session
        session.isDraining = wasListening && transcriber is any TranscriptionFinishing
        session.stopWork(keepingTranscription: session.isDraining)
        publish(session)
        updateDetection()

        let closing = Task { await close(session) }
        session.closing = closing
        await closing.value

        guard session.phase != .finished else { return }
        guard summarizes, !isQuitting else {
            // The journal stays, so the next launch writes the summary.
            session.phase = .finished
            retire(session)
            return
        }
        session.finishing = Task { await finish(session) }
    }

    private func close(_ session: MeetingSession) async {
        await drain(session)
        await session.transcription?.value
        try? await session.creation?.value
        session.assembler.finish()
        session.record.segments = session.assembler.segments

        let length = session.record.meeting.endedAt?.timeIntervalSince(session.record.meeting.startedAt) ?? 0
        let isMistake = !session.hasContent && (!session.hasListened || length < Self.shortestSilence)
        let isDeleted = await isDeleted(session)
        if isMistake || isDeleted {
            while let persistence = session.persistence { await persistence.value }
            await flushSaves(session)
            try? await meetings.delete(id: session.id)
            session.phase = .finished
            retire(session)
            return
        }
        await flushTranscript(session)
        // The person may have just renamed it.
        await flushSaves(session)
        await readEdits(of: session)
        save(session.record.meeting, of: session)
        await flushSaves(session)
        publish(session)
    }

    /// Whether the person deleted the meeting while it was running. Saving it now would bring it back.
    private func isDeleted(_ session: MeetingSession) async -> Bool {
        do { return try await meetings.record(id: session.id) == nil } catch { return false }
    }

    // MARK: Results

    /// Extracts the last insights, writes the summary and the note. The transcript is already safe.
    private func finish(_ session: MeetingSession) async {
        var problem: MeetingProblem?
        if !session.assembler.segments.isEmpty {
            await extractInsights(session, minimum: 1)
            if !Task.isCancelled {
                do {
                    try await writeSummary(for: session)
                    session.modelProblem = nil
                } catch MeetingError.meetingNotFound {
                    // Deleted meanwhile: nothing to tell.
                } catch {
                    problem = session.record.meeting.summary.isEmpty ? .summaryFailed : .noteFailed
                }
            }
        }
        // Quitting: the journal stays and the next launch finishes the job.
        if Task.isCancelled {
            session.phase = .finished
            retire(session)
            return
        }
        for insight in session.record.insights where session.unsavedInsights.contains(insight.id) { save(insight, of: session) }
        await flushSaves(session)
        if session.storedCount < session.assembler.settled.count { await flushTranscript(session) }
        removeJournal(session)

        if let problem, current === session {
            session.phase = .incomplete(problem)
            publish(session)
            try? await clock.sleep(for: Self.failureNotice)
        }
        session.phase = .finished
        retire(session)
    }

    private func writeSummary(for session: MeetingSession) async throws {
        await readEdits(of: session)
        let summary = try await MeetingSummarizer(text: text).summarize(
            session.record, people: session.people, language: language(of: session)
        )
        try Task.checkCancellation()
        let stored = try await store(summary, for: session.record)
        session.record.meeting.summary = summary
        try await saveNote(for: stored.meeting, replacing: stored.oldSummary, language: language(of: session))
    }

    /// Writes only the summary into the stored meeting, which the person may have renamed or deleted meanwhile.
    private func store(_ summary: String, for record: MeetingRecord) async throws -> (meeting: Meeting, oldSummary: String) {
        guard var meeting = try await meetings.record(id: record.meeting.id)?.meeting else { throw MeetingError.meetingNotFound }
        let oldSummary = meeting.summary
        meeting.summary = summary
        meeting.endedAt = meeting.endedAt ?? record.meeting.endedAt
        try await meetings.save(meeting)
        return (meeting, oldSummary)
    }

    private func saveNote(for meeting: Meeting, replacing oldSummary: String, language: SpokenLanguage) async throws {
        guard settings().meetings.createsNote, meeting.endedAt != nil else { return }
        try await MeetingNote.save(for: meeting, replacing: oldSummary, language: language, in: notes, now: clock.now())
    }

    // MARK: Again

    /// Writes the summary again, of a past meeting or of the one running so far.
    public func summarize(meetingID: UUID) async throws {
        if let session = finishing[meetingID], session.phase == .finishing, let finishing = session.finishing {
            // It is being written right now. If that fails, this attempt reports why.
            await finishing.value
            if !session.record.meeting.summary.isEmpty { return }
        }
        if let rewrite = rewrites[meetingID] { return try await rewrite.value }
        let rewrite = Task { try await rewriteSummary(of: meetingID) }
        rewrites[meetingID] = rewrite
        defer { rewrites[meetingID] = nil }
        try await withTaskCancellationHandler {
            try await rewrite.value
        } onCancel: {
            rewrite.cancel()
        }
    }

    private func rewriteSummary(of meetingID: UUID) async throws {
        let record = try await record(of: meetingID)
        let language = SpokenLanguage.detect(in: record.segments.suffix(60).map(\.text), locale: record.meeting.language ?? settings().meetings.locale)
        let people = MeetingPeople(settings: settings(), attendees: record.meeting.attendees)
        let summary = try await MeetingSummarizer(text: text).summarize(record, people: people, language: language)
        try Task.checkCancellation()
        let stored = try await store(summary, for: record)
        if let session = current, session.id == meetingID {
            session.record.meeting.summary = summary
            if session.isIncomplete { session.finishing?.cancel() } else { publish(session) }
        }
        try await saveNote(for: stored.meeting, replacing: stored.oldSummary, language: language)
    }

    /// The meeting on screen has words that are not stored yet.
    func record(of meetingID: UUID) async throws -> MeetingRecord {
        if let session = current, session.id == meetingID { return session.record }
        if let session = finishing[meetingID] { return session.record }
        guard var record = try await meetings.record(id: meetingID) else { throw MeetingError.meetingNotFound }
        record.segments.sort { $0.start < $1.start }
        return record
    }

    // MARK: Recovery

    /// Closes the meetings that a crash or a quit left unfinished, and writes their results. Call it once at launch;
    /// it returns when all are done.
    public func recover() async {
        guard let recent = try? await meetings.meetings(limit: 200) else { return }
        for meeting in recent where meeting.endedAt == nil || meeting.summary.isEmpty {
            guard !Task.isCancelled else { return }
            guard current?.id != meeting.id, finishing[meeting.id] == nil else { continue }
            let journal = (try? meetings.folder(for: meeting.id)).flatMap(MeetingJournal.load(from:))
            guard meeting.endedAt == nil || journal != nil else { continue }
            await recover(meeting, journal: journal ?? MeetingJournal())
        }
    }

    private func recover(_ meeting: Meeting, journal: MeetingJournal) async {
        guard var record = try? await meetings.record(id: meeting.id) else { return }
        // The crash may have come between storing a paragraph and updating the journal.
        let stored = Set(record.segments.map(\.id))
        let missing = journal.segments.filter { !stored.contains($0.id) }
        if !missing.isEmpty {
            do { try await meetings.append(missing, to: meeting.id) } catch { return }
        }
        record.segments = (record.segments + missing).sorted { $0.start < $1.start }

        guard !record.segments.isEmpty || !record.shots.isEmpty || !record.insights.isEmpty else {
            if meeting.endedAt == nil { try? await meetings.delete(id: meeting.id) }
            return
        }
        if record.meeting.endedAt == nil {
            let moments: [TimeInterval] = record.segments.map(\.end) + record.shots.map(\.time) + record.insights.map(\.time)
            record.meeting.endedAt = record.meeting.startedAt.addingTimeInterval(moments.max() ?? 0)
            do { try await meetings.save(record.meeting) } catch { return }
        }

        let session = MeetingSession(
            record: record, people: MeetingPeople(settings: settings(), attendees: record.meeting.attendees),
            screen: ScreenWatcher(meetingID: meeting.id, capture: capture, meetings: meetings, tools: screenTools)
        )
        session.phase = .finishing
        session.hasListened = true
        session.analysedCount = record.segments.prefix { $0.end <= journal.insightsThrough }.count
        self.finishing[session.id] = session
        let finishing = Task { await finish(session) }
        session.finishing = finishing
        await finishing.value
    }

    // MARK: Ask

    public nonisolated func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let answer = try await self.answer(question, about: meetingID) { continuation.yield($0) }
                    continuation.yield(answer)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// An answer reads what the project of the meeting reaches. If the meeting moves meanwhile, it starts over: nothing
    /// that was read in the project it left may stay in it.
    private func answer(
        _ question: String, about meetingID: UUID, onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        while true {
            // Before the reading, or a move right after it would be missed.
            let changes = meetings.changes()
            let record = try await record(of: meetingID), project = record.meeting.projectID
            let isRunning = current?.id == meetingID && current?.isRunning == true
            let asker = MeetingAsker(text: text, answerer: answerer)
            let people = MeetingPeople(settings: settings(), attendees: record.meeting.attendees)
            let elapsed = isRunning ? clock.now().timeIntervalSince(record.meeting.startedAt) : nil
            let folder = try? meetings.folder(for: meetingID)
            let writing = Task {
                try await asker.answer(question, about: record, people: people, elapsed: elapsed, folder: folder, onPartial: onPartial)
            }
            let watch = Task {
                for await _ in changes where await hasMoved(meetingID, from: project) { return writing.cancel() }
            }
            let result = await withTaskCancellationHandler { await writing.result } onCancel: { writing.cancel() }
            watch.cancel()
            try Task.checkCancellation()
            // Stopped by a move that was undone meanwhile, it has no answer either.
            let isStale = await hasMoved(meetingID, from: project) || writing.isCancelled
            guard isStale else { return try result.get() }
            onPartial("")
        }
    }

    private func hasMoved(_ meetingID: UUID, from project: UUID?) async -> Bool {
        guard let record = try? await record(of: meetingID) else { return false }
        return record.meeting.projectID != project
    }
}
