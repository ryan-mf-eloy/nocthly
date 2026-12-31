import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

struct ProjectGuessTests {
    let aurora = UUID(), launch = UUID()

    private func past(_ title: String, _ project: UUID?, event: String? = nil, with people: [String] = []) -> Meeting {
        Meeting(title: title, appName: "Zoom", attendees: people, event: event.map { LinkedEvent(id: $0, start: .now, end: .now) }, projectID: project)
    }

    private func guess(_ title: String, event: String? = nil, with people: [String] = [], after past: [Meeting]) -> UUID? {
        ProjectGuess(past: past).project(for: .init(title: title, eventID: event, attendees: people))
    }

    @Test func theSeriesOfTheCalendarComesFirst() {
        let before = [past("Semanal", launch), past("Semanal", aurora, event: "abc@100")]
        #expect(guess("Semanal", event: "abc@700", after: before) == aurora)
        // Taken out of its project by the person.
        #expect(guess("Semanal", event: "abc@700", after: [past("Semanal", nil, event: "abc@200")] + before) == nil)
    }

    @Test func theSameTitleCountsWithoutItsDate() {
        #expect(guess("Aurora: revisão 14/01", after: [past("Aurora: Revisão 07/01", aurora)]) == aurora)
        #expect(guess("Aurora: planejamento", after: [past("Aurora: Revisão 07/01", aurora)]) == nil)
    }

    @Test(arguments: ["Zoom Meeting", "Reunião", "Google Meet", "Reunião de 12 de jan", "", "15:00"])
    func aTitleThatAnyMeetingHasSaysNothing(_ title: String) {
        #expect(guess(title, after: [past(title, aurora), past(title, aurora)]) == nil)
    }

    @Test func aTitleOfTwoProjectsLeavesItToThePeople() {
        let ana = ["Ana Lima", "Theo"], bia = ["Bia", "Caio"]
        let before = [
            past("Weekly", launch, with: bia), past("Weekly", aurora, with: ana), past("Kickoff", aurora, with: ["theo", "Ana Lima"]),
        ]
        #expect(guess("Weekly", with: ana, after: before) == aurora)
        #expect(guess("Weekly", with: bia, after: before) == nil, "one meeting is not a habit")
        #expect(guess("Weekly", with: ["Ana Lima"], after: before) == nil)
    }

    @Test func peopleWhoMeetAboutTwoThingsSayNothing() {
        let people = ["Ana", "Theo"]
        #expect(guess("Nova", with: people, after: [past("A", launch, with: people), past("B", aurora, with: people)]) == nil)
        #expect(guess("Nova", with: people, after: [past("A", nil, with: people), past("B", nil, with: people)]) == nil)
    }

    @Test func aMeetingStartsInItsProjectAndAnswersFromIt() async throws {
        let studio = Studio()
        let id = try await studio.control.start(Studio.zoom, event: nil, project: aurora)
        #expect(await studio.live?.record.meeting.projectID == aurora)
        await eventually("the meeting to be saved") { studio.meetings[id]?.meeting.projectID == aurora }
        await studio.control.setProject(launch)
        #expect(await studio.live?.record.meeting.projectID == launch)
        await eventually("the change to be saved") { studio.meetings[id]?.meeting.projectID == launch }
        for try await _ in studio.control.ask("O que decidimos?", about: id) {}
        #expect(studio.answers.withLock { $0.allSatisfy { $0.projectID == launch } })
    }

    @Test func aChangeMadeInTheProjectReachesTheRunningMeeting() async throws {
        let studio = Studio()
        let id = try await studio.begin()
        try await studio.projects.assign(.meeting(id), to: aurora)
        await eventually("the new project") {
            // Changes are read once a second, and the start of the meeting was one.
            await studio.clock.advance(by: 1)
            return await studio.live?.record.meeting.projectID == aurora
        }
    }

    @Test func placesAWholeCalendarAtOnce() async {
        let studio = Studio(records: [MeetingRecord(meeting: past("Revisão de lançamento", aurora))])
        let events = ["Revisão de lançamento", "Almoço"].map { CalendarEvent(id: $0, title: $0, start: .now, end: .now) }
        #expect(await studio.control.suggestedProjects(for: events) == ["Revisão de lançamento": aurora])
        #expect(await studio.control.events(events, in: launch).map(\.title) == ["Almoço"])
        #expect(await studio.control.events(events, in: aurora) == events)
        #expect(await studio.control.events(events, in: nil) == events)
    }

    @Test func suggestsFromTheHistory() async {
        let studio = Studio(records: [MeetingRecord(meeting: past("Revisão de lançamento", aurora))])
        #expect(await studio.control.suggestedProject(for: Studio.zoom, event: nil) == aurora)
        let other = CalendarEvent(id: "x@1", title: "Almoço", start: .now, end: .now)
        #expect(await studio.control.suggestedProject(for: Studio.zoom, event: other) == nil)
    }
}
