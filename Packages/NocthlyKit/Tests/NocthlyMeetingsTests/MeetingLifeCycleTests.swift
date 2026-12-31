import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

struct MeetingLifeCycleTests {
    @Test func aWholeMeeting() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        #expect(await studio.live?.record.meeting.title == "Revisão de lançamento")
        #expect(studio.transcriber.requests.first?.appBundleID == "us.zoom.xos")
        #expect(studio.transcriber.requests.first?.vocabulary.contains("Ryan") == true)

        studio.transcriber.guess(.others, "O vídeo ainda", at: 1)
        await studio.eventuallyLive("the volatile text") { $0.volatile[.others] == "O vídeo ainda" }
        await studio.say(.others, "O vídeo ainda não foi gravado, certo?", at: 1)
        await studio.say(.me, "Eu gravo hoje à tarde, o roteiro está pronto.", at: 5)
        #expect(await studio.live?.volatile[.others] == nil)

        await studio.clock.advance(by: 1800)
        await studio.control.stop()
        // The transcript is stored before the summary exists.
        #expect(studio.meetings[id]?.segments.count == 2)
        #expect(studio.meetings[id]?.meeting.endedAt == studio.clock.now())
        await studio.eventuallyGone()

        let record = try #require(studio.meetings[id])
        #expect(record.meeting.summary.contains("O time confirmou o lançamento."))
        #expect(record.insights.map(\.owner) == ["Ryan"])
        #expect(studio.notes.all.map(\.meetingID) == [id])
        #expect(studio.notes.all.first?.body.contains("Lançar na quinta") == true)
        #expect(MeetingJournal.load(from: studio.meetings.folder(for: id)) == nil)
        #expect(studio.transcriber.cancelled == 1)
    }

    @Test func noNoteWhenTurnedOff() async throws {
        let studio = Studio { $0.meetings.createsNote = false }
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == false)
        #expect(studio.notes.all.isEmpty)
    }

    @Test func theCalendarNamesTheMeeting() async throws {
        let start = ManualClock().now()
        let event = CalendarEvent(
            id: "e1", title: "Planejamento do trimestre", start: start.addingTimeInterval(-60), end: start.addingTimeInterval(1800),
            attendees: ["Marina Alves", "Raiane Lima"], joinURL: URL(string: "https://acme.zoom.us/j/1")
        )
        let studio = Studio(calendar: FakeCalendar(items: [event])) { $0.meetings.engine = .multilingual }
        let id = try await studio.begin(DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"))
        let meeting = try #require(await studio.live?.record.meeting)
        #expect(meeting.title == "Planejamento do trimestre")
        #expect(meeting.attendees == ["Marina Alves", "Raiane Lima"])
        #expect(meeting.calendarEventID == "e1")
        #expect(studio.transcriber.requests.first?.vocabulary.contains("Raiane Lima") == true)
        await eventually("the title to be stored") { studio.meetings[id]?.meeting.title == "Planejamento do trimestre" }
        await studio.control.stop()
    }

    /// Apple's engine takes no names, and nobody waits for a slow calendar to be heard.
    @Test(arguments: [TranscriptionEngineID.apple, .multilingual])
    func aSlowCalendarDoesNotHoldTheFirstWordsBack(engine: TranscriptionEngineID) async throws {
        let answer = AsyncStream.makeStream(of: Void.self)
        let start = ManualClock().now()
        var calendar = FakeCalendar(items: [
            CalendarEvent(id: "e1", title: "Planejamento", start: start, end: start.addingTimeInterval(1800), joinURL: URL(string: "https://acme.zoom.us/j/1")),
        ])
        calendar.wait = { for await _ in answer.stream { break } }
        let studio = Studio(calendar: calendar) { $0.meetings.engine = engine }
        _ = try await studio.control.start(DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"), event: nil, project: nil)
        if engine == .multilingual {
            await studio.clock.waitForSleeper(in: 0.3)
            await studio.clock.advance(by: 0.3)
        }
        await eventually("a transcription") { !studio.transcriber.requests.isEmpty }
        studio.transcriber.send(.listening)
        await studio.eventuallyLive("listening") { $0.status == .listening }
        #expect(await studio.live?.record.meeting.title.contains("Zoom") == true)
        answer.continuation.yield()
        await studio.eventuallyLive("the title of the calendar") { $0.record.meeting.title == "Planejamento" }
        await studio.control.stop()
    }

    @Test func gettingReadyUsesWhatTheMeetingWill() async throws {
        let studio = Studio { $0.meetings.engine = .deepgram }
        await studio.control.prepareToListen()
        #expect(studio.transcriber.warmUps.map(\.engine) == [.deepgram] && studio.transcriber.warmUps.first?.locale == "pt-BR")
        try await studio.begin()
        await studio.control.prepareToListen()
        #expect(studio.transcriber.warmUps.count == 1)
        await studio.control.stop()
    }

    /// The others were told that the audio stays here.
    @Test func goingOnAfterAFailureNeverSendsTheAudioSomewhereNew() async throws {
        let cases: [(TranscriptionEngineID, TranscriptionEngineID, TranscriptionEngineID)] = [
            (.apple, .deepgram, .apple), (.deepgram, .elevenLabs, .apple), (.deepgram, .deepgram, .deepgram), (.apple, .multilingual, .multilingual),
        ]
        for (first, chosen, expected) in cases {
            let studio = Studio { $0.meetings.engine = first }
            try await studio.begin()
            studio.transcriber.fail(FakeFailure())
            await studio.eventuallyLive("the failure") { if case .failed = $0.status { true } else { false } }
            studio.settings.withLock { $0.meetings.engine = chosen }
            _ = try await studio.control.start(nil, event: nil, project: nil)
            await eventually("another transcription") { studio.transcriber.requests.count == 2 }
            #expect(studio.transcriber.requests.map(\.engine) == [first, expected])
            await studio.control.stop()
        }
    }

    @Test func aForbiddenCalendarIsNoProblem() async throws {
        let studio = Studio(calendar: FakeCalendar(error: FakeFailure()))
        try await studio.begin(DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"))
        #expect(await studio.live?.record.meeting.title.contains("Zoom") == true)
        await studio.control.stop()
    }

    @Test func timeStartsWithTheListeningNotWithTheDownload() async throws {
        let studio = Studio()
        _ = try await studio.control.start(Studio.zoom, event: nil, project: nil)
        await eventually("a transcription") { !studio.transcriber.requests.isEmpty }
        studio.transcriber.send(.preparing(progress: 0.4))
        await studio.eventuallyLive("progress") { $0.status == .preparing(progress: 0.4) }
        await studio.clock.advance(by: 120)
        studio.transcriber.send(.listening)
        await studio.eventuallyLive("listening") { $0.status == .listening }
        #expect(await studio.live?.record.meeting.startedAt == studio.clock.now())
        await studio.control.stop()
    }

    @Test func startingTwiceIsOneMeeting() async throws {
        let studio = Studio()
        async let first = studio.control.start(Studio.zoom, event: nil, project: nil)
        async let second = studio.control.start(Studio.zoom, event: nil, project: nil)
        let ids = try await [first, second]
        #expect(ids[0] == ids[1])
        #expect(studio.meetings.all.count == 1)
        await studio.control.stop()
    }

    // MARK: Levels

    @Test func levelsAreThrottledAndTextIsNot() async throws {
        let studio = Studio()
        try await studio.begin()
        studio.transcriber.send(.level(.others, 0.25))
        await studio.eventuallyLive("the first level") { $0.levels[.others] == 0.25 }
        studio.transcriber.send(.level(.others, 0.5))
        studio.transcriber.send(.level(.others, 0.75))
        await studio.clock.waitForSleeper(in: 0.1)
        #expect(await studio.live?.levels[.others] == 0.25)
        // Text does not wait for the interval.
        studio.transcriber.guess(.others, "bom dia", at: 0)
        await studio.eventuallyLive("the text") { $0.volatile[.others] == "bom dia" }
        studio.transcriber.send(.level(.others, 7))
        // Updates are read in order, so with this text on screen the level before it was read too.
        studio.transcriber.guess(.others, "bom dia a todos", at: 0)
        await studio.eventuallyLive("the next text") { $0.volatile[.others] == "bom dia a todos" }
        await studio.clock.advance(by: 0.1)
        await studio.eventuallyLive("the last level") { $0.levels[.others] == 1 }
        await studio.control.stop()
    }

    // MARK: Stopping at any moment

    @Test func stoppingDuringPreparationLeavesNothing() async throws {
        let studio = Studio()
        let id = try await studio.control.start(Studio.zoom, event: nil, project: nil)
        await eventually("a transcription") { !studio.transcriber.requests.isEmpty }
        studio.transcriber.send(.preparing(progress: 0.1))
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id] == nil)
        #expect(studio.transcriber.cancelled == 1)
        #expect(studio.text.requests.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: studio.meetings.folder(for: id).path))
        // And the next one works.
        try await studio.begin()
        await studio.control.stop()
    }

    @Test func stopWhileTheStartIsStillBeingStored() async throws {
        for _ in 0..<30 {
            let studio = Studio()
            let start = Task { try? await studio.control.start(Studio.zoom, event: nil, project: nil) }
            await Task.yield()
            await studio.control.stop()
            _ = await start.value
            await studio.control.stop()
            await studio.eventuallyGone()
            #expect(studio.meetings.all.isEmpty)
        }
    }

    @Test func stoppingManyTimesFinishesOnce() async throws {
        let studio = Studio()
        await studio.control.stop()
        try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await withTaskGroup(of: Void.self) { group in for _ in 0..<8 { group.addTask { await studio.control.stop() } } }
        await studio.eventuallyGone()
        await studio.control.stop()
        #expect(studio.notes.all.count == 1)
        #expect(studio.meetings.all.first?.segments.count == 1)
    }

    @Test func aMeetingWithoutWordsIsKeptWithoutAskingTheModel() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.clock.advance(by: 600)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.endedAt != nil)
        #expect(studio.text.requests.isEmpty)
        #expect(studio.notes.all.isEmpty)
    }

    @Test func aStartByMistakeLeavesNothing() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.clock.advance(by: 4)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id] == nil)
    }

    @Test func theAudioIsOnlyKeptWhenAsked() async throws {
        let studio = Studio()
        try await studio.begin()
        #expect(studio.transcriber.requests.last?.audioFolder == nil)
        await studio.control.stop()
        studio.settings.withLock { $0.meetings.keepsAudio = true }
        let id = try await studio.begin()
        #expect(studio.transcriber.requests.last?.audioFolder == studio.meetings.folder(for: id))
        await studio.control.stop()
    }

    @Test func theNextMeetingDoesNotWaitForTheSummary() async throws {
        let gate = MutexBox(false)
        let studio = Studio(text: FakeText { request in
            while !gate.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
            return try await Studio.goodModel(request)
        })
        let first = try await studio.begin()
        await studio.say(.others, "Primeira reunião do dia.", at: 0)
        await studio.control.stop()
        #expect(await studio.live?.status == .finishing)

        let second = try await studio.control.start(DetectedMeeting(bundleID: "com.microsoft.teams2", appName: "Teams"), event: nil, project: nil)
        #expect(second != first)
        #expect(await studio.live?.record.meeting.id == second)
        gate.withLock { $0 = true }
        await eventually("the first summary") { studio.meetings[first]?.meeting.summary.isEmpty == false }
        #expect(await studio.live?.record.meeting.id == second)
        await studio.control.stop()
    }

    // MARK: Failures

    @Test func aFailingModelKeepsTheTranscript() async throws {
        let studio = Studio(text: FakeText())
        let id = try await studio.begin()
        await studio.say(.others, String(repeating: "A gente precisa decidir o preço do plano. ", count: 12), at: 0, for: 20)
        await studio.say(.me, "Eu prefiro manter como está por enquanto.", at: 40)
        await studio.say(.others, "Certo, então fica assim mesmo.", at: 58)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await studio.eventuallyWarns(.noModel)

        await studio.control.stop()
        await studio.eventuallyFails(.summaryFailed)
        #expect(studio.meetings[id]?.segments.count == 3)
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == true)
        #expect(studio.notes.all.isEmpty)
        await studio.clock.waitForSleeper(in: 8)
        await studio.clock.advance(by: 8)
        await studio.eventuallyGone()

        // The person tries again once a model is there.
        studio.text.answer(Studio.goodModel)
        try await studio.control.summarize(meetingID: id)
        #expect(studio.meetings[id]?.meeting.summary.contains("confirmou o lançamento") == true)
        #expect(studio.notes.all.count == 1)
    }

    @Test func stopDismissesAFailedSummary() async throws {
        let studio = Studio(text: FakeText())
        try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await studio.eventuallyFails(.summaryFailed)
        await studio.control.stop()
        #expect(await studio.live == nil)
    }

    @Test func aFailingNoteDoesNotLoseTheSummary() async throws {
        let studio = Studio()
        studio.notes.isFailing.withLock { $0 = true }
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await studio.eventuallyFails(.noteFailed)
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == false)
        await studio.control.stop()
        #expect(await studio.live == nil)
    }

    @Test func aFailingTranscriberKeepsWhatWasSaidAndCanResume() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Primeira parte da conversa.", at: 10)
        await studio.clock.advance(by: 100)
        struct NoMicrophone: LocalizedError { var errorDescription: String? { "O microfone sumiu." } }
        studio.transcriber.fail(NoMicrophone())
        await studio.eventuallyFails(.transcriber(MeetingWarning("O microfone sumiu.")))
        #expect(await studio.live?.status == .failed(message: "O microfone sumiu."))
        #expect(await studio.live?.record.segments.count == 1)

        // Starting again continues the same meeting, with the clock where it is.
        #expect(try await studio.control.start(Studio.zoom, event: nil, project: nil) == id)
        await eventually("a second transcription") { studio.transcriber.requests.count == 2 }
        studio.transcriber.send(.listening)
        await studio.say(.others, "Segunda parte, depois da falha.", at: 5)
        #expect(await studio.live?.record.segments.map(\.start) == [10, 105])
        #expect(await studio.live?.status == .listening)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.segments.count == 2)
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == false)
    }

    /// Starting another one would listen to people nobody told.
    @Test func resumingNeverTurnsIntoAnotherMeeting() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        studio.transcriber.fail(FakeFailure())
        await studio.eventuallyFails(.transcriptionStopped)
        studio.detector.detect(DetectedMeeting(bundleID: "com.microsoft.teams2", appName: "Teams"))
        await eventually("the other call") { await studio.control.activeCall?.bundleID == "com.microsoft.teams2" }

        #expect(try await studio.control.start(nil, event: nil, project: nil) == id)
        await eventually("the second transcription") { studio.transcriber.requests.count == 2 }
        #expect(studio.transcriber.requests.last?.appBundleID == "us.zoom.xos")
        #expect(studio.meetings.all.count == 1)
        await studio.control.stop()
    }

    @Test func aTranscriberThatJustEndsIsAFailureToo() async throws {
        let studio = Studio()
        try await studio.begin()
        studio.transcriber.finish()
        await studio.eventuallyFails(.transcriptionStopped)
        await studio.control.stop()
    }

    @Test func theLastWordsArriveAfterStopping() async throws {
        let studio = Studio(lastWords: TranscriptEvent(
            source: .others, text: "Até quinta, então.", start: 8, end: 10, isFinal: true
        ))
        let id = try await studio.begin()
        await studio.say(.others, "Fechamos o escopo.", at: 1)
        await studio.control.stop()
        #expect(studio.meetings[id]?.segments.map(\.text).joined(separator: " ").contains("Até quinta, então.") == true)
        #expect(studio.meetings[id]?.meeting.endedAt != nil)
        await studio.eventuallyGone()
    }

    @Test func warningsOfTheTranscriberComeAndGo() async throws {
        let studio = Studio()
        try await studio.begin()
        studio.transcriber.send(.warning(MeetingWarning("Sem permissão para o áudio do sistema", permission: .systemAudio)))
        await studio.eventuallyLive("the warning") { $0.warning?.permission == .systemAudio && $0.status == .listening }
        studio.transcriber.send(.warning(nil))
        await studio.eventuallyWarns(nil)
        await studio.control.stop()
    }

    @Test func aFullDiskIsReportedAndRetried() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Dita com o disco cheio.", at: 0)
        studio.meetings.isFailing = true
        await studio.say(.me, "Resposta também perdida?", at: 20)
        await studio.say(.others, "Mais uma frase bem depois.", at: 60)
        await studio.eventuallyWarns(.storage)
        studio.meetings.isFailing = false
        await studio.say(.others, "E agora voltou.", at: 120)
        await studio.eventuallyWarns(nil)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.segments.count == 4)
        #expect(Set(studio.meetings[id]?.segments.map(\.id) ?? []).count == 4)
    }

    @Test func aStartThatCannotBeStoredFails() async throws {
        let studio = Studio()
        studio.meetings.isFailing = true
        await #expect(throws: FakeFailure.self) { try await studio.control.start(Studio.zoom, event: nil, project: nil) }
        #expect(await studio.live == nil)
        studio.meetings.isFailing = false
        try await studio.begin()
        await studio.control.stop()
    }

    // MARK: Edits from the interface

    @Test func editsMadeWhileRunningAreRespected() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, String(repeating: "Alguém precisa gravar o vídeo ainda hoje. ", count: 12), at: 0, for: 20)
        await studio.say(.me, "Pode deixar comigo, eu gravo.", at: 40)
        await studio.say(.others, "Ótimo, obrigado mesmo.", at: 58)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await eventually("an insight") { studio.meetings[id]?.insights.count == 1 }

        var insight = try #require(studio.meetings[id]?.insights.first)
        insight.isDone = true
        try await studio.meetings.save(insight, in: id)
        var meeting = try #require(studio.meetings[id]?.meeting)
        meeting.title = "Título da pessoa"
        try await studio.meetings.save(meeting)
        await eventually("the edits on screen") {
            await studio.clock.advance(by: 1)
            let record = await studio.live?.record
            return record?.insights.first?.isDone == true && record?.meeting.title == "Título da pessoa"
        }
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.title == "Título da pessoa")
        #expect(studio.meetings[id]?.insights.first?.isDone == true)
        #expect(studio.notes.all.first?.title == "Título da pessoa")
    }

    private func talk(_ studio: Studio, at start: TimeInterval) async {
        await studio.say(.others, String(repeating: "Alguém precisa gravar o vídeo ainda hoje. ", count: 12), at: start, for: 20)
        await studio.say(.me, "Pode deixar comigo, eu gravo.", at: start + 40)
        await studio.say(.others, "Ótimo, obrigado mesmo.", at: start + 58)
    }

    @Test func aTaskTakenAwayWhileRunningDoesNotComeBack() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await talk(studio, at: 0)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await eventually("an insight") { studio.meetings[id]?.insights.count == 1 }
        let task = try #require(studio.meetings[id]?.insights.first)
        try await studio.meetings.deleteInsight(id: task.id, from: id)
        await eventually("it to leave the screen") {
            await studio.clock.advance(by: 1)
            return await studio.live?.record.insights.isEmpty == true
        }
        // The model finds it again in what comes next, though it was told.
        let requests = studio.text.requests(for: .summary).count
        await talk(studio, at: 100)
        await eventually("another look") {
            await studio.clock.advance(by: 1)
            return studio.text.requests(for: .summary).count > requests
        }
        #expect(studio.text.requests(for: .summary).last?.prompt.contains(task.text) == true)

        // Brought back by the person, it goes on as it was.
        try await studio.meetings.save(task, in: id)
        await eventually("it to return") {
            await studio.clock.advance(by: 1)
            return await studio.live?.record.insights == [task]
        }
        try await studio.meetings.deleteInsight(id: task.id, from: id)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.insights.isEmpty == true)
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == false)
    }

    /// Knowing who does a task saves it again, and that would bring back one that is gone.
    @Test func anOwnerFoundLaterDoesNotBringATaskBack() async throws {
        let meetings = FakeMeetings(), first = MutexBox(true)
        let studio = Studio(text: FakeText { request in
            guard request.purpose == .summary, request.system.contains("\"insights\"") else { return try await Studio.goodModel(request) }
            if first.withLock({ isFirst in defer { isFirst = false }; return isFirst }) {
                return #"{"insights": [{"kind": "action_item", "text": "Gravar o vídeo de demonstração", "owner": null, "time": "00:05"}]}"#
            }
            // Taken away while the model was thinking.
            for record in meetings.all { for insight in record.insights { try await meetings.deleteInsight(id: insight.id, from: record.meeting.id) } }
            return try await Studio.goodModel(request)
        }, meetings: meetings)
        let id = try await studio.begin()
        await talk(studio, at: 0)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await eventually("an insight") { meetings[id]?.insights.count == 1 }
        await talk(studio, at: 100)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await eventually("another look") { studio.text.requests(for: .summary).count > 1 }
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(meetings[id]?.insights.isEmpty == true)
    }

    @Test func aTitleTypedJustBeforeTheEndIsKept() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        var meeting = try #require(studio.meetings[id]?.meeting)
        meeting.title = "Título da pessoa"
        try await studio.meetings.save(meeting)
        await studio.control.stop()
        #expect(studio.meetings[id]?.meeting.title == "Título da pessoa")
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.title == "Título da pessoa")
        #expect(studio.notes.all.first?.title == "Título da pessoa")
    }

    @Test func aMeetingDeletedWhileRunningStaysDeleted() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        try await studio.meetings.delete(id: id)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings.all.isEmpty)
        #expect(studio.text.requests.isEmpty)
    }

    @Test func aMeetingDeletedMeanwhileStaysDeleted() async throws {
        let gate = MutexBox(false)
        let studio = Studio(text: FakeText { request in
            while !gate.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
            return try await Studio.goodModel(request)
        })
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        try await studio.meetings.delete(id: id)
        gate.withLock { $0 = true }
        await studio.eventuallyGone()
        #expect(studio.meetings[id] == nil)
        #expect(studio.notes.all.isEmpty)
    }
}
