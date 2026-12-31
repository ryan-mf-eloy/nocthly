import Foundation
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
import Testing
@testable import MeetingsFeature

/// The demo's storage, with a count of what is asked from it and a way to fail.
private final class WatchedMeetings: MeetingsRepository {
    private struct Failure: LocalizedError { var errorDescription: String? { "The disk is full." } }

    let base: DemoMeetings
    let isFailing = MutexBox(false)
    let digested = MutexBox<[Set<UUID>]>([])
    let wholeRecords = MutexBox(0)
    /// Runs once, after a record was read and before whoever asked gets it.
    let whileReading = MutexBox<(@Sendable () -> Void)?>(nil)

    init(_ records: [MeetingRecord]) { base = DemoMeetings(records) }
    private func check() throws { if isFailing.withLock({ $0 }) { throw Failure() } }

    func meetings(in projectID: UUID?, limit: Int) async throws -> [Meeting] { base.meetings(in: projectID, limit: limit) }
    func digests(of ids: [UUID]) async throws -> [UUID: MeetingDigest] {
        digested.withLock { $0.append(Set(ids)) }
        try check()
        return try await base.digests(of: ids)
    }
    func record(id: UUID) async throws -> MeetingRecord? {
        wholeRecords.withLock { $0 += 1 }
        let record = base.record(id: id)
        let interruption = whileReading.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        interruption?()
        return record
    }
    func save(_ meeting: Meeting) async throws { base.save(meeting) }
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) async throws { base.append(segments, to: meetingID) }
    func save(_ insight: MeetingInsight, in meetingID: UUID) async throws {
        try check()
        base.save(insight, in: meetingID)
    }
    func save(_ shot: MeetingShot, in meetingID: UUID) async throws { base.save(shot, in: meetingID) }
    func deleteInsight(id: UUID, from meetingID: UUID) async throws {
        try check()
        base.deleteInsight(id: id, from: meetingID)
    }
    func delete(id: UUID) async throws { base.delete(id: id) }
    func deleteShot(id: UUID, from meetingID: UUID) async throws { base.deleteShot(id: id, from: meetingID) }
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)] {
        base.search(query, in: projectID, limit: limit)
    }
    func folder(for meetingID: UUID) throws -> URL { base.folder(for: meetingID) }
    func changes() -> AsyncStream<Void> { base.changes() }
}

extension MeetingsFeatureSuite {
    @MainActor
    @Suite struct FindingsTests {
        private let task = MeetingInsight(kind: .actionItem, text: "Record the video", owner: "Theo", time: 10)
        private let decision = MeetingInsight(kind: .decision, text: "Launch on Thursday", time: 20)
        private let meetings: WatchedMeetings
        private let services: AppServices
        private let desk = MeetingsDesk()
        private let id: UUID

        init() {
            let record = MeetingRecord(meeting: Sample.meeting(), insights: [task, decision])
            id = record.meeting.id
            meetings = WatchedMeetings([record])
            var services = AppServices.demo()
            services.meetings = meetings
            self.services = services
        }

        private var stored: [MeetingInsight] { meetings.base.record(id: id)?.insights ?? [] }

        @Test func whatChangesDuringTheFirstReadingIsShown() async {
            let past = PastMeetingModel(meetingID: id, services: services, desk: desk) { _ in }
            meetings.whileReading.withLock { [base = meetings.base, id] in
                $0 = {
                    guard var meeting = base.record(id: id)?.meeting else { return }
                    meeting.summary = "Written just now."
                    base.save(meeting)
                }
            }
            let following = Task { await past.follow() }
            await eventually { past.meeting?.summary == "Written just now." }
            following.cancel()
        }

        @Test func aTaskTakenAwayIsGoneForGood() async throws {
            var notices: [Notice] = []
            let past = PastMeetingModel(meetingID: id, services: services, desk: desk) { notices.append($0) }
            await past.load()
            await past.insights.setDone(true, for: task.id)
            await past.insights.dismiss(task)
            #expect(stored == [decision] && notices.count == 1)

            // Also after a restart, when the desk remembers nothing.
            let later = PastMeetingModel(meetingID: id, services: services, desk: MeetingsDesk()) { _ in }
            await later.load()
            #expect(later.insights.found([.actionItem, .decision]) == [decision])

            // It comes back as it was, at once and in its place, before the storage tells.
            await past.load()
            notices[0].undo?()
            await eventually { past.insights.found([.actionItem, .decision]).map(\.id) == [task.id, decision.id] }
            await eventually { stored.count == 2 }
            #expect(stored.first { $0.id == task.id }?.isDone == true)
            await past.load()
            #expect(past.insights.found([.actionItem]).map(\.isDone) == [true])
            // And can leave again.
            await past.insights.dismiss(task)
            #expect(stored == [decision] && past.insights.found([.actionItem]).isEmpty)
        }

        @Test func whatCannotBeTakenAwayStays() async {
            var notices: [Notice] = []
            let model = InsightsModel(meetingID: id, services: services, desk: desk) { notices.append($0) }
            model.receive(stored)
            meetings.isFailing.withLock { $0 = true }
            await model.dismiss(task)
            #expect(model.found([.actionItem]) == [task])
            #expect(notices.count == 1 && notices[0].undo == nil)

            // Neither does what cannot be written again pretend to be back.
            meetings.isFailing.withLock { $0 = false }
            await model.dismiss(task)
            meetings.isFailing.withLock { $0 = true }
            notices.last?.undo?()
            await eventually { notices.count == 3 }
            model.receive(stored)
            #expect(model.found([.actionItem]).isEmpty)
        }
    }

    @MainActor
    @Suite struct FactsTests {
        private let records = (0..<30).map { index in
            MeetingRecord(
                meeting: Sample.meeting("\(index)", ago: Double(index) * 3600), segments: [Sample.line("Hello", at: 0, by: "Marina")],
                insights: [MeetingInsight(kind: .actionItem, text: "Task", time: 0)]
            )
        }

        private func list(_ meetings: WatchedMeetings) -> MeetingListModel {
            var services = AppServices.demo()
            services.meetings = meetings
            return MeetingListModel(services: services, clock: Sample.clock)
        }

        @Test func theLinesAreReadTogetherAndNeverWhole() async {
            let meetings = WatchedMeetings(records), list = list(meetings)
            await list.loadMeetings()
            #expect(meetings.digested.withLock { $0.isEmpty })
            // All the lines on screen ask at once.
            await withTaskGroup(of: Void.self) { group in
                for record in records.prefix(10) { group.addTask { await list.loadFacts(of: record.meeting.id) } }
            }
            #expect(meetings.digested.withLock { $0 } == [Set(records.map(\.meeting.id))])
            #expect(meetings.wholeRecords.withLock { $0 } == 0)
            #expect(list.facts.count == 30)
            #expect(list.facts[records[29].meeting.id] == MeetingDigest(records[29]))
        }

        @Test func onlyWhatChangedIsReadAgain() async throws {
            let meetings = WatchedMeetings(records), list = list(meetings), changed = records[3].meeting.id
            await list.loadMeetings()
            await list.loadFacts(of: changed)
            let turn = list.factsTurn
            var meeting = records[3].meeting
            meeting.summary = "Written"
            meetings.base.save(MeetingInsight(kind: .actionItem, text: "Another", time: 5), in: changed)
            meetings.base.save(meeting)
            await list.loadMeetings()
            #expect(list.factsTurn == turn + 1)
            await list.loadFacts(of: records[4].meeting.id)
            #expect(meetings.digested.withLock { $0.count } == 1)
            await list.loadFacts(of: changed)
            #expect(meetings.digested.withLock { $0.last } == [changed])
            #expect(list.facts[changed]?.openTasks == 2)
        }

        @Test func aFailureIsTriedAgain() async {
            let meetings = WatchedMeetings(records), list = list(meetings), id = records[0].meeting.id
            await list.loadMeetings()
            meetings.isFailing.withLock { $0 = true }
            await list.loadFacts(of: id)
            #expect(list.facts.isEmpty)
            meetings.isFailing.withLock { $0 = false }
            await list.loadFacts(of: id)
            #expect(list.facts.count == 30)
        }

        /// Scrolling takes a line away while it waits.
        @Test func aLineThatLeavesDoesNotStopTheOthers() async {
            let meetings = WatchedMeetings(records), list = list(meetings)
            await list.loadMeetings()
            let leaving = Task { await list.loadFacts(of: records[0].meeting.id) }
            leaving.cancel()
            await leaving.value
            await list.loadFacts(of: records[1].meeting.id)
            #expect(list.facts.count == 30)
            #expect(meetings.digested.withLock { $0.count } == 1)
        }
    }
}
