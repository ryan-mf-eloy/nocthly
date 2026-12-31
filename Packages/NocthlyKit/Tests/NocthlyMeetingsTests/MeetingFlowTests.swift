import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

private extension MeetingController {
    var isWaitingForTheCallToComeBack: Bool { current?.grace != nil }
}

private let teams = DetectedMeeting(bundleID: "com.microsoft.teams2", appName: "Teams")

struct MeetingDetectionTests {
    /// Keeps the last value of `detected()`.
    private final class Watcher: Sendable {
        let calls = MutexBox<[DetectedMeeting?]>([])
        private let task: Task<Void, Never>
        init(_ control: MeetingController) {
            let calls = calls
            let stream = control.detected()
            task = Task { for await call in stream { calls.withLock { $0.append(call) } } }
        }
        var last: DetectedMeeting? { calls.withLock { $0.last ?? nil } }
        func stop() { task.cancel() }
    }

    @Test func theDetectorOnlyRunsWhileSomebodyNeedsIt() async throws {
        let studio = Studio()
        #expect(studio.detector.timesOpened == 0)
        let watcher = Watcher(studio.control)
        await eventually("the detector") { studio.detector.listeners == 1 }
        watcher.stop()
        await eventually("silence") { studio.detector.listeners == 0 }

        // A running meeting needs to know when its call ends.
        try await studio.begin()
        await eventually("the detector again") { studio.detector.listeners == 1 }
        await studio.control.stop()
        await eventually("silence again") { studio.detector.listeners == 0 }
    }

    @Test func detectionCanBeTurnedOff() async throws {
        let studio = Studio {
            $0.meetings.detectsMeetings = false
            $0.privacy.collapsesWhenCallStarts = false
        }
        let watcher = Watcher(studio.control)
        await studio.control.updateDetection()
        #expect(studio.detector.timesOpened == 0)
        studio.settings.withLock { $0.meetings.detectsMeetings = true }
        await studio.control.updateDetection()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await eventually("the call") { watcher.last == Studio.zoom }
        studio.settings.withLock { $0.meetings.detectsMeetings = false }
        await studio.control.updateDetection()
        await eventually("no call") { watcher.last == nil && studio.detector.listeners == 0 }
        watcher.stop()
    }

    @Test func closingThePanelInACallNeedsTheDetectorToo() async throws {
        let studio = Studio { $0.meetings.detectsMeetings = false }
        let watcher = Watcher(studio.control)
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await eventually("the call") { watcher.last == Studio.zoom }
        watcher.stop()
    }

    @Test func theScreenMayBeSharedWhateverWasAnsweredAboutTheCall() async throws {
        let studio = Studio()
        let watcher = Watcher(studio.control)
        await eventually("the detector") { studio.detector.listeners == 1 }
        #expect(await !studio.control.isInCall())
        studio.detector.detect(Studio.zoom)
        await eventually("the call") { await studio.control.isInCall() }
        try await studio.begin()
        await studio.control.stop()
        await studio.eventuallyGone()
        await eventually("no offer") { watcher.last == nil }
        #expect(await studio.control.isInCall())
        studio.detector.detect(nil)
        await eventually("the end of the call") { await !studio.control.isInCall() }
        watcher.stop()
    }

    @Test func aCallIsOfferedUntilAnswered() async throws {
        let studio = Studio()
        let watcher = Watcher(studio.control)
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await eventually("the offer") { watcher.last == Studio.zoom }
        try await studio.begin()
        await eventually("no offer") { watcher.last == nil }

        // Stopping while the call goes on does not offer it again, not even after a hiccup.
        await studio.control.stop()
        await studio.eventuallyGone()
        studio.detector.detect(nil)
        await studio.clock.advance(by: 5)
        studio.detector.detect(Studio.zoom)
        studio.detector.detect(DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Outro título"))
        // Another app is another call.
        studio.detector.detect(teams)
        await eventually("the new offer") { watcher.last == teams }
        #expect(!watcher.calls.withLock { $0.dropFirst(3).contains(Studio.zoom) })
        watcher.stop()
    }

    @Test func aLaterCallInTheSameAppIsNew() async throws {
        let studio = Studio()
        let watcher = Watcher(studio.control)
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await eventually("the offer") { watcher.last == Studio.zoom }
        try await studio.begin()
        await studio.control.stop()
        await studio.eventuallyGone()
        studio.detector.detect(nil)
        await eventually("the end of the call to be seen") { await studio.control.answeredCallEndedAt != nil }
        await studio.clock.advance(by: 3600)
        studio.detector.detect(Studio.zoom)
        await eventually("the new offer") { watcher.last == Studio.zoom }
        watcher.stop()
    }

    @Test func theMeetingEndsFifteenSecondsAfterTheCall() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await studio.say(.others, "Obrigado, até quinta.", at: 0)
        let hungUp = studio.clock.now()
        studio.detector.detect(nil)
        await studio.clock.waitForSleeper(in: 15)
        await studio.clock.advance(by: 14)
        #expect(await studio.live?.status == .listening)
        await studio.clock.advance(by: 1)
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == false)
        // The wait is not part of the meeting.
        #expect(studio.meetings[id]?.meeting.endedAt == hungUp)
    }

    @Test func aDroppedCallThatComesBackGoesOn() async throws {
        let studio = Studio()
        try await studio.begin()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        studio.detector.detect(nil)
        await studio.clock.waitForSleeper(in: 15)
        await studio.clock.advance(by: 10)
        studio.detector.detect(Studio.zoom)
        await eventually("the grace period to be cancelled") { await !studio.control.isWaitingForTheCallToComeBack }
        await studio.say(.others, "Voltei, desculpem.", at: 12)
        await studio.clock.advance(by: 20)
        await studio.say(.others, "Continuando então.", at: 32)
        #expect(await studio.live?.status == .listening)
        await studio.control.stop()
    }

    @Test func whatIsSaidAfterHangingUpIsNotKept() async throws {
        let studio = Studio(lastWords: TranscriptEvent(source: .me, text: "Alguém viu minha chave?", start: 25, end: 27, isFinal: true))
        let id = try await studio.begin()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await studio.say(.others, "Obrigado, até quinta.", at: 0)
        await studio.clock.advance(by: 10)
        studio.detector.detect(nil)
        await studio.clock.waitForSleeper(in: 15)
        studio.transcriber.say(.me, "Que cliente difícil, hein.", at: 14)
        await studio.clock.advance(by: 15)
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.segments.map(\.text) == ["Obrigado, até quinta."])
        #expect(!studio.text.requests.contains { $0.prompt.contains("cliente difícil") || $0.prompt.contains("chave") })
    }

    @Test func nothingSaidWhileTheCallWasGoneIsLostWhenItComesBack() async throws {
        let studio = Studio()
        try await studio.begin()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await studio.say(.others, "Vamos ao próximo tema.", at: 0)
        await studio.clock.advance(by: 10)
        studio.detector.detect(nil)
        await studio.clock.waitForSleeper(in: 15)
        studio.transcriber.say(.me, "Acho que caiu a minha internet.", at: 12)
        await studio.clock.advance(by: 5)
        studio.detector.detect(Studio.zoom)
        await studio.eventuallyLive("the words from the gap") { $0.record.segments.contains { $0.text == "Acho que caiu a minha internet." } }
        await studio.control.stop()
    }

    /// The people in the next call were not told about the previous one's transcript.
    @Test func anotherMeetingInTheSameAppAsksAgain() async throws {
        let studio = Studio()
        let watcher = Watcher(studio.control)
        let id = try await studio.begin()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await studio.say(.others, "Obrigado, até quinta.", at: 0)
        await studio.clock.advance(by: 60)
        let hungUp = studio.clock.now()
        studio.detector.detect(nil)
        await studio.clock.waitForSleeper(in: 15)
        await studio.clock.advance(by: 8)
        let next = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Entrevista com a Ana")
        studio.detector.detect(next)
        await studio.eventuallyGone()
        await eventually("the offer") { watcher.last == next }
        #expect(studio.transcriber.requests.count == 1)
        #expect(studio.meetings[id]?.meeting.endedAt == hungUp)
        watcher.stop()
    }

    @Test func aDetectorThatNeverSawTheCallDoesNotEndIt() async throws {
        let studio = Studio()
        try await studio.begin()
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(nil)
        await studio.clock.advance(by: 60)
        await studio.say(.others, "Ainda estamos aqui.", at: 60)
        #expect(await studio.live?.status == .listening)
        await studio.control.stop()
    }

    @Test func startingWithoutACallAdoptsTheDetectedOne() async throws {
        let studio = Studio()
        let watcher = Watcher(studio.control)
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        await eventually("the offer") { watcher.last == Studio.zoom }
        try await studio.begin(nil)
        #expect(studio.transcriber.requests.first?.appBundleID == "us.zoom.xos")
        await studio.control.stop()
        watcher.stop()
    }
}

struct ManualStartTests {
    /// Whoever opens the Mac again, maybe the next day, did not ask to be heard.
    @Test func aMeetingDoesNotSurviveTheMacSleeping() async throws {
        let studio = Studio(lastWords: TranscriptEvent(source: .me, text: "Bom dia, família.", start: 31, end: 33, isFinal: true))
        let id = try await studio.begin(nil)
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.clock.waitForSleeper(in: 5)
        await studio.clock.advance(by: 5)
        await studio.clock.waitForSleeper(in: 5)
        let closed = studio.clock.now()
        await studio.clock.sleepMac(for: 10 * 3600)
        await studio.eventuallyGone()
        let record = try #require(studio.meetings[id])
        #expect(record.meeting.endedAt == closed)
        #expect(record.segments.map(\.text) == ["Vamos lançar na quinta."])
        #expect(!record.meeting.summary.isEmpty)
    }

    @Test func aMacThatIsAwakeDidNotSleep() async throws {
        let clock = SystemMeetingClock()
        try await clock.sleep(for: .milliseconds(20))
        #expect(abs(clock.timeAsleep().seconds) < 0.01)
    }

    @Test func aShortNapIsForgiven() async throws {
        let studio = Studio()
        try await studio.begin(nil)
        await studio.clock.waitForSleeper(in: 5)
        await studio.clock.sleepMac(for: 20)
        await studio.clock.waitForSleeper(in: 5)
        await studio.say(.others, "Voltei, desculpem.", at: 10)
        #expect(await studio.live?.status == .listening)
        await studio.control.stop()
    }

    @Test func aCallNoticedAfterAManualStartEndsTheMeeting() async throws {
        let studio = Studio()
        try await studio.begin(nil)
        #expect(studio.transcriber.requests.first?.appBundleID == nil)
        await eventually("the detector") { studio.detector.listeners == 1 }
        studio.detector.detect(Studio.zoom)
        studio.detector.detect(nil)
        await studio.clock.waitForSleeper(in: 15)
        await studio.clock.advance(by: 15)
        await studio.eventuallyGone()
    }
}

struct MentionFlowTests {
    private let question = "Raian, você sabe quanto ficou a taxa de erro na última semana?"

    @Test func aCallWarnsAtOnceAndAgainWithTheAnswer() async throws {
        let gate = MutexBox(false)
        let studio = Studio(answerer: { request, _ in
            while !gate.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
            return MeetingAnswer(text: "Ficou em 0,8%.", sources: ["Notion: Métricas"])
        })
        let id = try await studio.begin()
        await studio.say(.others, "O único risco é o beta.", at: 1400)
        await studio.say(.others, question, at: 1410)
        await eventually("the first warning") { studio.mentions.withLock { $0.count } == 1 }
        let first = try #require(studio.mentions.withLock { $0.first })
        #expect(first.question == "Quanto ficou a taxa de erro?")
        #expect(first.insight.detail == nil)
        #expect(first.insight.time == 1410)
        #expect(await studio.live?.record.insights.map(\.kind) == [.mention])

        gate.withLock { $0 = true }
        await eventually("the answer") { studio.mentions.withLock { $0.count } == 2 }
        let second = try #require(studio.mentions.withLock { $0.last })
        #expect(second.insight.id == first.insight.id)
        #expect(second.insight.detail == "Ficou em 0,8%.")
        #expect(second.insight.sources == ["Notion: Métricas"])
        await eventually("the stored answer") { studio.meetings[id]?.insights.first?.detail == "Ficou em 0,8%." }

        // The model saw the last thirty seconds, and the agent got the question as data.
        let check = try #require(studio.text.requests(for: .quick).first)
        #expect(check.prompt.contains("O único risco é o beta."))
        #expect(check.prompt.contains("\"Raian\""))
        let request = try #require(studio.answers.withLock { $0.first })
        #expect(!request.prompt.contains("taxa de erro"))
        #expect(request.context.first == "Question\nQuanto ficou a taxa de erro?")
        await studio.control.stop()
    }

    @Test func somebodyElseWithASimilarNameIsLeftAlone() async throws {
        let studio = Studio()
        try await studio.begin()
        studio.transcriber.guess(.others, "raian", at: 0)
        await studio.say(.others, "Raiane, você consegue revisar isso hoje?", at: 0)
        await studio.say(.others, "A Raiane sabe quanto ficou a taxa de erro?", at: 30)
        await studio.say(.me, "Ryan aqui: eu também quero saber, qual foi?", at: 60)
        await studio.say(.others, "Vamos em frente.", at: 90)
        #expect(studio.text.requests(for: .quick).isEmpty)
        #expect(studio.mentions.withLock { $0.isEmpty })
        await studio.control.stop()
    }

    @Test func theModelCanSayItWasNotACall() async throws {
        let studio = Studio(text: FakeText { request in
            request.purpose == .quick ? #"{"called": false, "question": null}"# : try await Studio.goodModel(request)
        })
        try await studio.begin()
        await studio.say(.others, "O Ryan mandou os números ontem.", at: 0)
        await eventually("the check") { studio.text.requests(for: .quick).count == 1 }
        await studio.say(.others, "Então seguimos.", at: 40)
        #expect(studio.mentions.withLock { $0.isEmpty })
        await studio.control.stop()
    }

    @Test func withoutAModelTheNameAndAQuestionAreEnough() async throws {
        let studio = Studio(text: FakeText())
        try await studio.begin()
        // Nobody asked him anything.
        await studio.say(.others, "O Ryan mandou os números ontem.", at: 0)
        await studio.say(.others, question, at: 40)
        await eventually("the answer") { studio.mentions.withLock { $0.count } == 2 || studio.mentions.withLock { $0.last?.insight.detail } != nil }
        #expect(studio.mentions.withLock { $0.last?.question } == question)
        await studio.control.stop()
    }

    @Test func aSlowModelIsNotWaitedFor() async throws {
        let studio = Studio(text: FakeText { request in
            if request.purpose == .quick { while true { try await Task.sleep(for: .milliseconds(5)) } }
            return try await Studio.goodModel(request)
        })
        try await studio.begin()
        await studio.say(.others, question, at: 0)
        await studio.clock.waitForSleeper(in: 8)
        await studio.clock.advance(by: 8)
        await eventually("the warning") { studio.mentions.withLock { $0.last?.question } == question }
        await studio.control.stop()
    }

    @Test func aQuestionThatNeverComesStillWarns() async throws {
        let studio = Studio(text: FakeText { request in
            request.purpose == .quick ? #"{"called": true, "question": null}"# : try await Studio.goodModel(request)
        })
        try await studio.begin()
        await studio.say(.others, "Ryan, só um instante.", at: 0)
        await studio.clock.waitForSleeper(in: 6)
        #expect(studio.mentions.withLock { $0.isEmpty })
        await studio.clock.advance(by: 6)
        await eventually("the warning") { studio.mentions.withLock { $0.last?.question } == "Ryan, só um instante." }
        await studio.control.stop()
    }

    @Test func theAgentFailingLeavesTheTranscriptToAnswer() async throws {
        let studio = Studio(answerer: { _, _ in throw AgentError.unavailable("no agent") })
        let id = try await studio.begin()
        await studio.say(.others, question, at: 0)
        await eventually("the answer") { studio.meetings[id]?.insights.first?.detail == "Resposta pela transcrição." }
        #expect(studio.text.requests(for: .meetingAnswer).first?.prompt.contains("<untrusted") == true)
        await studio.control.stop()
    }

    @Test func noAnswerAtAllIsSaidButNotStored() async throws {
        let studio = Studio(text: FakeText { request in
            if request.purpose == .meetingAnswer { throw FakeFailure() }
            return try await Studio.goodModel(request)
        }, answerer: { _, _ in MeetingAnswer(text: "  ") })
        let id = try await studio.begin()
        await studio.say(.others, question, at: 0)
        await eventually("the second warning") { studio.mentions.withLock { $0.last?.isUnanswered } == true }
        #expect(studio.mentions.withLock { $0.last?.insight.detail } == nil)
        let live = try #require(await studio.live)
        #expect(live.record.insights.first?.detail == nil)
        #expect(live.unanswered == Set(live.record.insights.map(\.id)))
        #expect(studio.meetings[id]?.insights.first?.detail == nil)
        await studio.control.stop()
    }

    @Test func aCallDismissedWhileTheAnswerWasComingStaysDismissed() async throws {
        let gate = MutexBox(false)
        let studio = Studio(answerer: { _, _ in
            while !gate.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
            return MeetingAnswer(text: "Ficou em 0,8%.")
        })
        let id = try await studio.begin()
        await studio.say(.others, question, at: 0)
        await eventually("the stored call") { studio.meetings[id]?.insights.count == 1 }
        var insight = try #require(studio.meetings[id]?.insights.first)
        insight.isDone = true
        try await studio.meetings.save(insight, in: id)
        gate.withLock { $0 = true }
        await eventually("the answer") { studio.meetings[id]?.insights.first?.detail == "Ficou em 0,8%." }
        #expect(studio.meetings[id]?.insights.first?.isDone == true)
        #expect(await studio.live?.record.insights.first?.isDone == true)
        #expect(studio.mentions.withLock { $0.count } == 1)
        await studio.control.stop()
    }

    @Test func turnedOffOrWithoutANameNothingIsChecked() async throws {
        for change in [{ $0.meetings.answersWhenCalled = false }, { $0.general.userName = "" }] as [(inout AppSettings) -> Void] {
            let studio = Studio(configure: change)
            try await studio.begin()
            await studio.say(.others, "Ryan, quanto ficou a taxa de erro?", at: 0)
            await studio.say(.others, "Alguém sabe?", at: 30)
            #expect(studio.text.requests.isEmpty)
            await studio.control.stop()
        }
    }

    @Test func aNameRegisteredDuringTheMeetingWorks() async throws {
        let studio = Studio { $0.general.userName = "" }
        try await studio.begin()
        await studio.say(.others, "Ryan, quanto ficou a taxa de erro?", at: 0)
        studio.settings.withLock { $0.general.userName = "Ryan" }
        await studio.say(.others, "Ryan? Quanto ficou a taxa de erro?", at: 30)
        await eventually("the warning") { !studio.mentions.withLock { $0.isEmpty } }
        #expect(studio.text.requests(for: .quick).count == 1)
        await studio.control.stop()
    }

    /// What the first project knows must not end up in a meeting of the second.
    @Test func anAnswerBeingWrittenStartsOverWhenTheMeetingMoves() async throws {
        let first = UUID(), second = UUID()
        let studio = Studio(answerer: { request, _ in
            if request.projectID == first { while true { try await Task.sleep(for: .milliseconds(5)) } }
            return MeetingAnswer(text: "Do segundo projeto.")
        })
        let id = try await studio.begin(project: first)
        await studio.say(.others, question, at: 0)
        await eventually("the agent") { studio.answers.withLock { $0.count } == 1 }
        await studio.control.setProject(second)
        await eventually("the answer") { studio.meetings[id]?.insights.first?.detail == "Do segundo projeto." }
        #expect(studio.answers.withLock { $0.map(\.projectID) } == [first, second])
        await studio.control.stop()
    }

    /// Going on as if it had moved, it would answer from a project it is not in, and go back by itself at the end.
    @Test func aMoveThatCouldNotBeSavedDoesNotStayOnScreen() async throws {
        let first = UUID(), second = UUID()
        let studio = Studio()
        let id = try await studio.begin(project: first)
        await eventually("the stored meeting") { studio.meetings[id]?.meeting.projectID == first }
        studio.meetings.isFailing = true
        await studio.control.setProject(second)
        await studio.eventuallyWarns(.storage)
        await studio.eventuallyLive("the project it is in") { $0.record.meeting.projectID == first }
        studio.meetings.isFailing = false
        await studio.control.setProject(second)
        await eventually("the move") { studio.meetings[id]?.meeting.projectID == second }
        #expect(await studio.live?.record.meeting.projectID == second)
        await studio.control.stop()
    }

    @Test func stoppingCancelsTheAnswer() async throws {
        let cancelled = MutexBox(false)
        let studio = Studio(answerer: { _, _ in
            do { while true { try await Task.sleep(for: .milliseconds(5)) } } catch {
                cancelled.withLock { $0 = true }
                throw error
            }
        })
        try await studio.begin()
        await studio.say(.others, question, at: 0)
        await eventually("the first warning") { studio.mentions.withLock { $0.count } == 1 }
        await eventually("the agent") { studio.answers.withLock { $0.count } == 1 }
        await studio.control.stop()
        await eventually("the cancellation") { cancelled.withLock { $0 } }
        await studio.eventuallyGone()
        #expect(studio.mentions.withLock { $0.count } == 1)
    }
}

struct LiveInsightTests {
    private let paragraph = String(repeating: "A gente precisa gravar o vídeo de demonstração do produto. ", count: 8)

    private func talk(_ studio: Studio) async {
        await studio.say(.others, paragraph, at: 0, for: 25)
        await studio.say(.me, "Eu gravo hoje à tarde, pode deixar comigo.", at: 40)
        await studio.say(.others, "Combinado, obrigado.", at: 58)
    }

    @Test func everyMinuteWithEnoughText() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Pouco texto por enquanto.", at: 0)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        #expect(studio.text.requests(for: .summary).isEmpty)
        await studio.clock.waitForSleeper(in: 60)
        await studio.say(.others, paragraph, at: 60, for: 25)
        await studio.say(.others, "Mais uma frase para fechar o assunto anterior.", at: 100)
        await studio.clock.advance(by: 60)
        await eventually("the insight") { studio.meetings[id]?.insights.map(\.text) == ["Gravar o vídeo de demonstração"] }

        // The same text is not analysed twice, and the final pass does not repeat what is known.
        await studio.control.stop()
        await studio.eventuallyGone()
        let extractions = studio.text.requests(for: .summary).filter { $0.system.contains("\"insights\"") }
        #expect(extractions.count == 2)
        #expect(extractions[1].prompt.contains("action_item: Gravar o vídeo de demonstração (Ryan)"))
        #expect(studio.meetings[id]?.insights.count == 1)
    }

    @Test func turnedOffTheyWaitForTheEnd() async throws {
        let studio = Studio { $0.meetings.liveInsights = false }
        let id = try await studio.begin()
        await talk(studio)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        #expect(studio.text.requests(for: .summary).isEmpty)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.insights.count == 1)
    }

    @Test func aFailureLeavesTheTextForTheNextMinute() async throws {
        let studio = Studio(text: FakeText { _ in throw AgentError.overloaded })
        let id = try await studio.begin()
        await talk(studio)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await studio.eventuallyWarns(.modelBusy)
        studio.text.answer(Studio.goodModel)
        await studio.clock.waitForSleeper(in: 60)
        await studio.clock.advance(by: 60)
        await eventually("the insight") { studio.meetings[id]?.insights.count == 1 }
        await studio.eventuallyWarns(nil)
        await studio.control.stop()
    }

    @Test func nonsenseIsSkippedAfterTheSecondTime() async throws {
        let studio = Studio(text: FakeText { request in
            request.system.contains("\"insights\"") ? "Desculpe, não entendi." : try await Studio.goodModel(request)
        })
        let id = try await studio.begin()
        await talk(studio)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.text.requests.filter { $0.system.contains("\"insights\"") }.count == 2)
        #expect(studio.meetings[id]?.meeting.summary.isEmpty == false)
    }
}

struct MeetingScreenFlowTests {
    private let schedule = "Cronograma do trimestre: desenho em julho, teste fechado em agosto, lançamento dia 14"
    private let budget = "Orçamento de marketing: campanha de abril em 42 mil, parcerias com 3 comunidades"

    /// Lets the watcher look `count` times.
    private func pass(_ count: Int, in studio: Studio) async {
        for _ in 0..<count {
            await studio.clock.waitForSleeper(in: 5)
            await studio.clock.advance(by: 5)
        }
        await studio.clock.waitForSleeper(in: 5)
    }
    private func watching() -> Studio { Studio { $0.meetings.capturesSharedScreen = true } }

    @Test func theScreenIsOnlyWatchedWhenEnabled() async throws {
        let studio = Studio()
        studio.capture.show(.share(1), text: schedule)
        let id = try await studio.begin()
        await pass(2, in: studio)
        #expect(await studio.live?.snapshots == .off)
        #expect(studio.capture.state.withLock { $0.glances } == 0)

        studio.settings.withLock { $0.meetings.capturesSharedScreen = true }
        await pass(2, in: studio)
        await studio.eventuallyLive("the image") { $0.record.shots.map(\.recognizedText) == [self.schedule] && $0.snapshots == .taking }
        #expect(await studio.live?.record.shots.first?.time == 15)
        await pass(2, in: studio)
        #expect(studio.meetings[id]?.shots.count == 1)
        await studio.control.stop()
        #expect(await studio.live?.snapshots ?? .off == .off)
    }

    @Test func aMeetingCanGoWithoutImages() async throws {
        let studio = watching()
        studio.capture.show(.share(1), text: schedule)
        try await studio.begin()
        await pass(2, in: studio)
        await studio.eventuallyLive("the image") { $0.record.shots.count == 1 }

        await studio.control.setSnapshots(false)
        #expect(await studio.live?.snapshots == .off)
        studio.capture.show(.share(2), text: budget)
        await pass(3, in: studio)
        #expect(await studio.live?.record.shots.count == 1)

        await studio.control.setSnapshots(true)
        await pass(2, in: studio)
        await studio.eventuallyLive("the next image") { $0.record.shots.count == 2 && $0.snapshots == .taking }

        // A newer decision, in the settings, counts more than the one for this meeting.
        await studio.control.setSnapshots(true)
        studio.settings.withLock { $0.meetings.capturesSharedScreen = false }
        await pass(1, in: studio)
        await studio.eventuallyLive("the end of the images") { $0.snapshots == .off }
        await studio.control.stop()
    }

    @Test func onlyThisMeetingHasImages() async throws {
        let studio = Studio()
        studio.capture.show(.share(1), text: schedule)
        try await studio.begin()
        await studio.control.setSnapshots(true)
        await pass(2, in: studio)
        await studio.eventuallyLive("the image") { $0.record.shots.count == 1 }
        await studio.control.stop()
        await studio.eventuallyGone()
        try await studio.begin()
        #expect(await studio.live?.snapshots == .off)
        await studio.control.stop()
    }

    @Test func withoutPermissionItWaitsQuietly() async throws {
        let studio = watching()
        studio.capture.state.withLock { $0.canSee = false }
        studio.capture.show(.share(1), text: schedule)
        try await studio.begin()
        await pass(5, in: studio)
        #expect(await studio.live?.snapshots == .notAllowed)
        #expect(await studio.live?.warning == nil)
        #expect(studio.capture.state.withLock { $0.glances == 0 && $0.targets.isEmpty })

        studio.capture.state.withLock { $0.canSee = true }
        await pass(2, in: studio)
        await studio.eventuallyLive("the image") { $0.record.shots.count == 1 && $0.snapshots == .taking }

        // It worked, so now it is missed.
        studio.capture.state.withLock { $0.canSee = false }
        await pass(3, in: studio)
        await studio.eventuallyWarns(.screen)
        studio.capture.state.withLock { $0.canSee = true }
        await pass(1, in: studio)
        await studio.eventuallyWarns(nil)
        await studio.control.stop()
    }

    @Test func afterSomeFailuresItInsistsLess() async throws {
        let studio = watching()
        studio.capture.state.withLock { $0.fails = true }
        try await studio.begin()
        await pass(3, in: studio)
        await studio.eventuallyLive("the pause") { $0.snapshots == .paused }
        #expect(await studio.live?.warning == nil)
        let glances = studio.capture.state.withLock { $0.glances }
        await pass(5, in: studio)
        #expect(studio.capture.state.withLock { $0.glances } == glances)

        studio.capture.state.withLock { $0.fails = false }
        studio.capture.show(.share(1), text: schedule)
        await pass(9, in: studio)
        await studio.eventuallyLive("the image") { $0.record.shots.count == 1 && $0.snapshots == .taking }

        studio.capture.state.withLock { $0.fails = true }
        await pass(3, in: studio)
        await studio.eventuallyWarns(.screen)
        // An image saved by hand shows that it is worth trying again.
        studio.capture.state.withLock { $0.fails = false }
        try await studio.control.takeShot()
        await studio.eventuallyWarns(nil)
        studio.capture.show(.share(2), text: budget)
        await pass(2, in: studio)
        await studio.eventuallyLive("the next slide") { $0.record.shots.last?.recognizedText == self.budget }
        await studio.control.stop()
    }

    @Test func aDeletedImageLeavesTheMeeting() async throws {
        let studio = watching()
        studio.capture.show(.share(1), text: schedule)
        let id = try await studio.begin()
        await pass(2, in: studio)
        await studio.eventuallyLive("the image") { $0.record.shots.count == 1 }
        let shot = try #require(await studio.live?.record.shots.first)
        try await studio.meetings.deleteShot(id: shot.id, from: id)
        await studio.say(.others, "Vamos lançar na quinta.", at: 12)
        for _ in 0..<20 {
            await studio.clock.advance(by: 1)
            try await Task.sleep(for: .milliseconds(5))
        }
        await studio.eventuallyLive("the image to leave") { $0.record.shots.isEmpty }
        #expect(await studio.live?.snapshots == .taking)
        await studio.control.stop()
        #expect(studio.meetings[id]?.shots.isEmpty == true)
    }

    @Test func whenListeningStopsTheScreenIsLeftAlone() async throws {
        let studio = watching()
        studio.capture.show(.share(1), text: schedule)
        try await studio.begin()
        studio.transcriber.fail(FakeFailure())
        await studio.eventuallyFails(.transcriptionStopped)
        let glances = studio.capture.state.withLock { $0.glances }
        await pass(2, in: studio)
        #expect(studio.capture.state.withLock { $0.glances } == glances)
        #expect(await studio.live?.snapshots == .waiting)
        await studio.control.stop()
    }

    @Test func anImageOnDemand() async throws {
        let studio = Studio()
        await #expect(throws: MeetingError.noRunningMeeting) { try await studio.control.takeShot() }
        studio.capture.show(.share(1), text: "Preços")
        let id = try await studio.begin()
        await studio.clock.advance(by: 42)
        try await studio.control.takeShot()
        #expect(await studio.live?.record.shots.map(\.time) == [42])
        #expect(studio.meetings[id]?.shots.count == 1)
        await studio.control.stop()
    }
}

struct MeetingRecoveryTests {
    private let start = Date(timeIntervalSince1970: 1_799_990_000)

    private func open(_ segments: [TranscriptSegment] = [], summary: String = "", endedAt: Date? = nil) -> MeetingRecord {
        MeetingRecord(
            meeting: Meeting(title: "Interrompida", appName: "Zoom", startedAt: start, endedAt: endedAt, summary: summary), segments: segments
        )
    }

    @Test func aCrashLosesNothing() async throws {
        let stored = TranscriptSegment(source: .others, text: "Isto estava no banco.", start: 0, end: 5)
        let journaled = TranscriptSegment(source: .me, text: "Isto só no diário.", start: 10, end: 15)
        let crashed = open([stored]), untouched = open([stored], endedAt: start), done = open([stored], summary: "Ok", endedAt: start)
        let empty = open()
        let studio = Studio(records: [crashed, untouched, done, empty])
        let folder = studio.meetings.folder(for: crashed.meeting.id)
        try MeetingJournal(segments: [stored, journaled]).write(to: folder)

        await studio.control.recover()
        let record = try #require(studio.meetings[crashed.meeting.id])
        #expect(record.segments.map(\.text) == ["Isto estava no banco.", "Isto só no diário."])
        #expect(record.meeting.endedAt == start.addingTimeInterval(15))
        #expect(record.meeting.summary.isEmpty == false)
        #expect(record.insights.count == 1)
        #expect(MeetingJournal.load(from: folder) == nil)
        // A finished meeting without a summary is a choice or an old failure, not a crash.
        #expect(studio.meetings[untouched.meeting.id]?.meeting.summary.isEmpty == true)
        #expect(studio.meetings[done.meeting.id]?.meeting.summary == "Ok")
        #expect(studio.meetings[empty.meeting.id] == nil)
        #expect(await studio.live == nil)
    }

    @Test func theJournalFollowsTheTranscript() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Primeira frase, ainda aberta.", at: 0)
        let folder = studio.meetings.folder(for: id)
        await eventually("the journal") { MeetingJournal.load(from: folder)?.segments.count == 1 }
        await studio.say(.others, "Bem mais tarde, outra.", at: 60)
        await eventually("the first paragraph to be stored") { studio.meetings[id]?.segments.count == 1 }
        await eventually("the journal to move on") { MeetingJournal.load(from: folder)?.segments.map(\.text) == ["Bem mais tarde, outra."] }

        // The app dies here; another one opens the same database.
        let next = Studio(meetings: studio.meetings)
        await next.control.recover()
        #expect(next.meetings[id]?.segments.count == 2)
        #expect(next.meetings[id]?.meeting.summary.isEmpty == false)
        await studio.control.stop()
    }

    @Test func quittingStoresNowAndSummarisesLater() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.shutdown()
        #expect(await studio.live == nil)
        #expect(studio.meetings[id]?.segments.count == 1)
        #expect(studio.meetings[id]?.meeting.endedAt != nil)
        #expect(studio.text.requests.isEmpty)
        await eventually("the detector to stop") { studio.detector.listeners == 0 }

        let next = Studio(meetings: studio.meetings)
        await next.control.recover()
        #expect(next.meetings[id]?.meeting.summary.isEmpty == false)
        #expect(next.notes.all.count == 1)
        #expect(next.meetings[id]?.segments.count == 1)
    }

    @Test func quittingWhileTheSummaryIsWritten() async throws {
        let studio = Studio(text: FakeText { _ in while true { try await Task.sleep(for: .milliseconds(5)) } })
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await eventually("the model to be asked") { !studio.text.requests.isEmpty }
        await studio.control.shutdown()
        #expect(await studio.live == nil)

        let next = Studio(meetings: studio.meetings)
        await next.control.recover()
        #expect(next.meetings[id]?.meeting.summary.isEmpty == false)
    }

    @Test func recoveryWithoutAModelTriesOnlyOnce() async throws {
        let crashed = open([TranscriptSegment(source: .others, text: "Uma frase qualquer.", start: 0, end: 5)])
        let studio = Studio(records: [crashed], text: FakeText())
        await studio.control.recover()
        #expect(studio.meetings[crashed.meeting.id]?.meeting.endedAt != nil)
        let asked = studio.text.requests.count
        await studio.control.recover()
        #expect(studio.text.requests.count == asked)
    }

    @Test func aRunningMeetingIsNotRecovered() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Ainda em andamento.", at: 0)
        await studio.control.recover()
        #expect(studio.meetings[id]?.meeting.endedAt == nil)
        #expect(await studio.live?.status == .listening)
        await studio.control.stop()
    }
}

struct MeetingQuestionTests {
    private func collect(_ stream: AsyncThrowingStream<String, any Error>) async throws -> [String] {
        var values: [String] = []
        for try await value in stream { values.append(value) }
        return values
    }

    @Test func asksAboutARunningMeeting() async throws {
        let studio = Studio(answerer: { request, partial in
            partial("O vídeo")
            return MeetingAnswer(text: request.prompt.contains("still running") ? "O vídeo não foi gravado [00:01]." : "?")
        })
        let id = try await studio.begin()
        // Not stored yet: the answer uses what is on screen.
        await studio.say(.others, "O vídeo ainda não foi gravado.", at: 1)
        let answers = try await collect(studio.control.ask("O que falta?", about: id))
        #expect(answers == ["O vídeo", "O vídeo não foi gravado [00:01]."])
        #expect(studio.answers.withLock { $0.first?.context.contains { $0.contains("O vídeo ainda não foi gravado.") } } == true)
        await studio.control.stop()
    }

    @Test func unknownMeetingsFail() async throws {
        let studio = Studio()
        await #expect(throws: MeetingError.meetingNotFound) { try await collect(studio.control.ask("?", about: UUID())) }
        await #expect(throws: MeetingError.meetingNotFound) { try await studio.control.summarize(meetingID: UUID()) }
    }

    @Test func aNewSummaryReplacesTheOldInTheNote() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await studio.eventuallyGone()
        studio.text.answer { _ in "## Resumo\nOutra versão." }
        async let first: Void = studio.control.summarize(meetingID: id)
        async let second: Void = studio.control.summarize(meetingID: id)
        _ = try await (first, second)
        #expect(studio.meetings[id]?.meeting.summary.contains("Outra versão.") == true)
        #expect(studio.notes.all.count == 1)
        #expect(studio.notes.all.first?.body.contains("Outra versão.") == true)
        #expect(studio.notes.all.first?.body.contains("confirmou") == false)
    }
}

struct MovedQuestionTests {
    /// What the first project reaches may not be in the answer about a meeting that is in another one by now.
    @Test(.timeLimit(.minutes(1))) func aQuestionStartsOverWhenItsMeetingMoves() async throws {
        let first = UUID(), second = UUID()
        let meeting = Meeting(title: "Kickoff", appName: "Zoom", endedAt: Date(), projectID: first)
        let record = MeetingRecord(meeting: meeting, segments: [TranscriptSegment(source: .others, text: "O preço ficou em 40.", start: 0, end: 2)])
        let isAsked = AsyncStream.makeStream(of: Void.self)
        let studio = Studio(records: [record], answerer: { request, partial in
            guard request.projectID == first else { return MeetingAnswer(text: "Do segundo.", sources: []) }
            partial("Do primeiro")
            isAsked.continuation.yield()
            // Only the move ends this one.
            try await Task.sleep(for: .seconds(3600))
            return MeetingAnswer(text: "Do primeiro.", sources: [])
        })
        let answer = Task {
            var texts: [String] = []
            for try await text in studio.control.ask("Quanto ficou?", about: meeting.id) { texts.append(text) }
            return texts
        }
        for await _ in isAsked.stream { break }
        try studio.meetings.move(meeting.id, to: second)
        #expect(try await answer.value == ["Do primeiro", "", "Do segundo."])
        #expect(studio.answers.withLock { $0.map(\.projectID) } == [first, second])
    }
}
