import Foundation
import NocthlyCore

extension MeetingController {
    func beginTranscription(_ session: MeetingSession) {
        session.run += 1
        session.isAnchored = false
        session.phase = .preparing
        session.progress = nil
        session.transcriberProblem = nil
        publish(session)
        let run = session.run
        session.transcription = Task { await transcribe(session, run: run) }
        if session.loops.isEmpty { startLoops(session) }
    }

    private func transcribe(_ session: MeetingSession, run: Int) async {
        let preferences = settings()
        let engine = Self.engine(preferences.meetings.engine, after: session.engine)
        if session.engine == nil { session.engine = engine }
        session.record.meeting.language = engine.asksLanguage ? session.language : nil
        // Beside the first words, which wait for no calendar.
        if !session.hasLookedForEvent {
            session.hasLookedForEvent = true
            let lookup = Task { await attachEvent(to: session) }
            // Apple's engine cannot be told names. For the others they are worth a moment.
            if engine != .apple {
                try? await withDeadline(Self.namesLimit, clock: clock) { await lookup.value }
            }
        }
        await readGlossary(of: session)
        guard isCurrent(run, of: session) else { return }

        var request = TranscriptionRequest(
            appBundleID: session.call?.bundleID, locale: session.language,
            vocabulary: Self.vocabulary(for: session), engine: engine
        )
        if preferences.meetings.keepsAudio {
            request.audioFolder = try? meetings.folder(for: session.id)
            // The words matter more than the recording.
            if request.audioFolder == nil { session.storageProblem = .storage }
        }
        do {
            for try await update in transcriber.transcribe(request) {
                if session.isDraining {
                    guard !Task.isCancelled else { return }
                    if case .transcript(let event) = update { hearLastWords(event, in: session) }
                    continue
                }
                guard isCurrent(run, of: session) else { return }
                handle(update, in: session)
            }
            guard isCurrent(run, of: session) else { return }
            fail(session, with: .transcriptionStopped)
        } catch {
            guard isCurrent(run, of: session) else { return }
            fail(session, with: .transcription(error))
        }
    }

    private func isCurrent(_ run: Int, of session: MeetingSession) -> Bool {
        !Task.isCancelled && session.run == run && session.isRunning
    }

    /// The meeting stays open: the call may go on, and starting again resumes it.
    private func fail(_ session: MeetingSession, with problem: MeetingProblem) {
        session.phase = .failed(problem)
        session.levels = [:]
        persistTranscript(session)
        publish(session)
    }

    // MARK: Updates

    private func handle(_ update: TranscriptionUpdate, in session: MeetingSession) {
        switch update {
        case .preparing(let progress):
            session.phase = .preparing
            session.progress = progress
            publish(session)
        case .listening:
            anchor(session)
            session.phase = .listening
            session.transcriberProblem = nil
            publish(session)
        case .transcript(let event):
            anchor(session)
            session.phase = .listening
            hear(event, in: session)
        case .level(let source, let level):
            session.levels[source] = level.isFinite ? min(max(level, 0), 1) : 0
            publishLevels(session)
        case .warning(let warning):
            session.transcriberProblem = warning.map(MeetingProblem.transcriber)
            publish(session)
        }
    }

    /// Ties the transcriber's clock, which starts at zero when it begins to listen, to the meeting's.
    private func anchor(_ session: MeetingSession) {
        guard !session.isAnchored else { return }
        session.isAnchored = true
        if session.hasListened {
            session.offset = elapsed(session)
        } else {
            // Preparing can take minutes the first time. The meeting starts with the first word, not with the download.
            session.hasListened = true
            session.offset = 0
            if session.record.shots.isEmpty {
                session.record.meeting.startedAt = clock.now()
                save(session.record.meeting, of: session)
            } else {
                session.offset = elapsed(session)
            }
        }
    }

    private func hear(_ event: TranscriptEvent, in session: MeetingSession) {
        let event = Self.placed(event, in: session)
        if Self.isAfterCall(event, in: session) { session.heardAfterCall.append(event) } else { take(event, in: session) }
    }

    private static func placed(_ event: TranscriptEvent, in session: MeetingSession) -> TranscriptEvent {
        var event = event
        event.start += session.offset
        event.end += session.offset
        event.text = session.corrector.correct(event.text)
        return event
    }

    private static func isAfterCall(_ event: TranscriptEvent, in session: MeetingSession) -> Bool {
        guard let left = session.callLeftAt else { return false }
        return event.start >= left.timeIntervalSince(session.record.meeting.startedAt)
    }

    /// The call is back, so what was said meanwhile is part of the meeting.
    func takeBack(_ session: MeetingSession) {
        session.callLeftAt = nil
        let events = session.heardAfterCall
        session.heardAfterCall = []
        for event in events { take(event, in: session) }
    }

    private func take(_ event: TranscriptEvent, in session: MeetingSession) {
        session.assembler.apply(event)
        session.record.segments = session.assembler.segments
        if event.isFinal { persistTranscript(session) }
        publish(session)
        listenForMentions(event, in: session)
    }

    /// What was still being recognised when the meeting ended.
    private func hearLastWords(_ event: TranscriptEvent, in session: MeetingSession) {
        let event = Self.placed(event, in: session)
        guard !Self.isAfterCall(event, in: session) else { return }
        session.assembler.apply(event)
        session.record.segments = session.assembler.segments
        publish(session)
    }

    /// Lets the transcriber finish its sentence, for a few seconds at most.
    func drain(_ session: MeetingSession) async {
        defer {
            session.isDraining = false
            session.transcription?.cancel()
        }
        guard session.isDraining, let transcriber = transcriber as? any TranscriptionFinishing else { return }
        try? await withDeadline(Self.lastWordsLimit, clock: clock) { [transcription = session.transcription] in
            await transcriber.finish()
            // What it delivered may still be waiting to be read.
            await transcription?.value
        }
    }

    /// Levels move many times per second; the interface needs ten at most, and always the last one.
    private func publishLevels(_ session: MeetingSession) {
        // At most one interval, even if the computer's clock was set back.
        let wait = min(Self.levelInterval, Self.levelInterval - clock.now().timeIntervalSince(session.lastLevelUpdate))
        if wait <= 0 {
            session.lastLevelUpdate = clock.now()
            publish(session)
        } else if session.levelFlush == nil {
            session.levelFlush = Task {
                try? await clock.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                session.levelFlush = nil
                session.lastLevelUpdate = clock.now()
                publish(session)
            }
        }
    }

    // MARK: Request

    /// The one in the settings, also when the meeting goes on after a failure: changing it may be what fixes it. But the
    /// audio of a meeting does not go to a service nobody was told about.
    private static func engine(_ wanted: TranscriptionEngineID, after told: TranscriptionEngineID?) -> TranscriptionEngineID {
        guard let told, wanted.sendsAudio, wanted != told else { return wanted }
        return told.sendsAudio ? .apple : told
    }

    /// Names are what recognisers get wrong most, and the terms of the person's own world.
    private static func vocabulary(for session: MeetingSession) -> [String] {
        let others = session.people.attendees + names(in: session.record.meeting.title)
        return SpeechVocabulary.words(
            person: [session.people.userName] + session.people.aliases, others: others.filter { !$0.contains("@") }, terms: session.terms
        )
    }

    /// Capitalised words of a title that are not everyday words: products, projects, companies.
    private static func names(in title: String) -> [String] {
        SpeechText.words(in: title)
            .filter { $0.isCapitalized && $0.folded.count > 2 && !WordLists.ordinary.contains($0.folded) }
            .map { String($0.raw) }
    }

    /// The terms of the project of the meeting and those of everywhere. What was already said stays as it is.
    func readGlossary(of session: MeetingSession) async {
        while let glossary, session.isRunning {
            let project = session.record.meeting.projectID
            guard let terms = try? await glossary.terms(in: project) else { return }
            // It moved to another project meanwhile.
            guard session.record.meeting.projectID == project else { continue }
            session.terms = terms.filter { $0.projectID == nil || $0.projectID == project }
            session.corrector = GlossaryCorrector(session.terms)
            return
        }
    }

    /// A slow or forbidden calendar only costs the title and the names.
    private func attachEvent(to session: MeetingSession) async {
        let now = clock.now()
        let events = await events(around: now, within: .seconds(2))
        guard session.isRunning, !session.isEventChosen, let event = EventMatcher.event(for: session.call, in: events, at: now) else { return }
        attach(event, to: session)
    }

    /// The name and the people come from the event.
    func attach(_ event: CalendarEvent?, to session: MeetingSession) {
        session.record.meeting.link(to: event, replacing: [session.givenTitle])
        updatePeople(in: session)
        link(session, to: event)
        save(session.record.meeting, of: session)
        publish(session)
    }

    /// The name may be registered, and the attendees found, after the meeting began.
    func updatePeople(in session: MeetingSession) {
        let people = MeetingPeople(settings: settings(), attendees: session.record.meeting.attendees)
        guard people != session.people else { return }
        session.people = people
        if session.mentions?.update(people: people) != true { session.mentions = MentionDetector(people: people) }
    }

    // MARK: Loops

    private func startLoops(_ session: MeetingSession) {
        session.loops = [
            Task {
                while !Task.isCancelled, (try? await clock.sleep(for: Self.insightInterval)) != nil {
                    guard settings().meetings.liveInsights else { continue }
                    await extractInsights(session, minimum: Self.insightMinimum)
                }
            },
            Task { await watch(session) },
            Task { await followEdits(of: session) },
            Task { await followGlossary(of: session) },
        ]
    }

    /// Looks at the screen, and ends the meeting when the computer slept: capturing resumes by itself, and whoever opens
    /// the Mac again, maybe the next day, did not ask to be heard.
    private func watch(_ session: MeetingSession) async {
        await look(session)
        var (asleep, lastSeen) = (clock.timeAsleep(), clock.now())
        while !Task.isCancelled, (try? await clock.sleep(for: Self.watchInterval)) != nil {
            guard clock.timeAsleep() - asleep < Self.longestNap else {
                session.callLeftAt = session.callLeftAt ?? lastSeen
                return await end(session)
            }
            (asleep, lastSeen) = (clock.timeAsleep(), clock.now())
            await look(session)
        }
    }

    /// The person can rename the meeting, move it to another project, tick or take away what was found and delete images
    /// while it runs; those changes go to the repository.
    private func followEdits(of session: MeetingSession) async {
        let changes = meetings.changes()
        // What changed before this began to listen.
        await readEdits(of: session)
        for await _ in changes {
            guard !Task.isCancelled, session.isRunning else { return }
            await readEdits(of: session)
            guard (try? await clock.sleep(for: .seconds(1))) != nil else { return }
        }
    }

    /// A term can be added while people talk, from what was just heard.
    private func followGlossary(of session: MeetingSession) async {
        guard let glossary else { return }
        let changes = glossary.changes()
        await readGlossary(of: session)
        for await _ in changes {
            guard !Task.isCancelled else { return }
            await readGlossary(of: session)
        }
    }

    func readEdits(of session: MeetingSession) async {
        // What is saved after this began, or could not be saved, may not be in what is read.
        let shots = Set(session.record.shots.map(\.id)), insights = Set(session.record.insights.map(\.id)).subtracting(session.unsavedInsights)
        session.hasUnreadEdits = true
        session.readings += 1
        let (saves, reading) = (session.saves, session.readings)
        guard session.pendingSaves == 0, let stored = try? await meetings.record(id: session.id), session.saves == saves, session.readings == reading
        else { return }
        session.hasUnreadEdits = false
        var hasChanged = false, hasMoved = false
        if stored.meeting.title != session.record.meeting.title {
            session.record.meeting.title = stored.meeting.title
            hasChanged = true
        }
        if stored.meeting.event != session.record.meeting.event {
            session.record.meeting.event = stored.meeting.event
            session.record.meeting.attendees = stored.meeting.attendees
            updatePeople(in: session)
            hasChanged = true
        }
        if stored.meeting.projectID != session.record.meeting.projectID {
            session.record.meeting.projectID = stored.meeting.projectID
            answerAgain(in: session)
            (hasChanged, hasMoved) = (true, true)
        }
        let gone = shots.subtracting(stored.shots.map(\.id))
        if !gone.isEmpty {
            session.record.shots.removeAll { gone.contains($0.id) }
            hasChanged = true
        }
        let dismissed = insights.subtracting(stored.insights.map(\.id)), back = stored.insights.filter { session.dismissed.map(\.id).contains($0.id) }
        if !dismissed.isEmpty || !back.isEmpty {
            session.dismissed.removeAll { back.map(\.id).contains($0.id) }
            session.dismissed += session.record.insights.filter { dismissed.contains($0.id) }
            session.record.insights.removeAll { dismissed.contains($0.id) }
            session.record.insights += back
            hasChanged = true
        }
        let done = Dictionary(stored.insights.map { ($0.id, $0.isDone) }, uniquingKeysWith: { _, last in last })
        for index in session.record.insights.indices {
            let insight = session.record.insights[index]
            if let isDone = done[insight.id], isDone != insight.isDone {
                session.record.insights[index].isDone = isDone
                hasChanged = true
            }
        }
        if hasChanged { publish(session) }
        if hasMoved { await readGlossary(of: session) }
    }
}
