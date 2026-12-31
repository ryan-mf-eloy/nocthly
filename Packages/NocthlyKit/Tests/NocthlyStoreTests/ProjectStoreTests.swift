import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct ProjectStoreTests {
    let database: NocthlyDatabase
    let projects: ProjectStore
    let notes: NoteStore
    let meetings: MeetingStore
    let conversations: ConversationStore
    let launch = Project(name: "Lançamento", symbol: "airplane", colorHex: "#7C7CFF", context: "NOC é o Linear", connections: [UUID()])

    init() async throws {
        database = try .inMemory()
        projects = ProjectStore(database: database)
        notes = NoteStore(database: database)
        meetings = MeetingStore(database: database)
        conversations = ConversationStore(database: database)
        try await projects.save(launch)
    }

    @Test func comesBackAsItWasSaved() async throws {
        #expect(try await projects.project(id: launch.id) == launch)
        var everything = launch
        everything.connections = nil
        everything.isArchived = true
        try await projects.save(everything)
        #expect(try await projects.project(id: launch.id) == everything)
    }

    @Test func areInOrderOfNameWithTheArchivedLast() async throws {
        for name in ["Zebra", "ágata", "Bola"] { try await projects.save(Project(name: name, symbol: "folder", colorHex: "#FFFFFF")) }
        try await projects.save(Project(name: "Antigo", symbol: "folder", colorHex: "#FFFFFF", isArchived: true))
        #expect(try await projects.projects().map(\.name) == ["ágata", "Bola", "Lançamento", "Zebra", "Antigo"])
    }

    @Test func eachThingIsFoundInItsProjectAndNowhereElse() async throws {
        let inside = Note(body: "# Preço do plano", projectID: launch.id), outside = Note(body: "# Preço do pão")
        for note in [inside, outside] { try await notes.save(note) }
        #expect(try await notes.notes(in: launch.id).map(\.id) == [inside.id])
        #expect(try await notes.search("preço", in: launch.id, limit: 10).map(\.note.id) == [inside.id])
        #expect(try await notes.search("preço", in: nil, limit: 10).count == 2)

        let mine = Meeting(title: "Kickoff", appName: "Zoom", projectID: launch.id), other = Meeting(title: "Kickoff", appName: "Zoom")
        for meeting in [mine, other] {
            try await meetings.save(meeting)
            try await meetings.append([TranscriptSegment(source: .me, text: "o orçamento 🚀", start: 0, end: 1)], to: meeting.id)
        }
        #expect(try await meetings.meetings(in: launch.id, limit: 10).map(\.id) == [mine.id])
        #expect(try await meetings.search("orçamento", in: launch.id, limit: 10).map(\.meeting.id) == [mine.id])
        #expect(try await meetings.search("🚀", in: launch.id, limit: 10).map(\.meeting.id) == [mine.id])

        let talk = Conversation(title: "Sobre o lançamento", projectID: launch.id)
        for conversation in [talk, Conversation(title: "Outra")] { try await conversations.save(conversation) }
        #expect(try await conversations.conversations(in: launch.id, limit: 10).map(\.id) == [talk.id])
        #expect(Set(try await projects.items(in: launch.id, limit: 10).map(\.id)) == [.note(inside.id), .meeting(mine.id), .conversation(talk.id)])
    }

    @Test func aProjectIsReadWithoutLookingAtTheRest() async throws {
        let plan = try await database.plan(ProjectStore.items, [launch.id, 9])
        for table in ["meeting", "note", "conversation"] { #expect(plan.contains("SEARCH \(table) USING INDEX \(table)_project (projectID=?)")) }
        #expect(!plan.contains("SCAN"))
    }

    @Test func savingAnOldCopyDoesNotUndoAMove() async throws {
        let note = Note(body: "Texto")
        try await notes.save(note)
        try await projects.assign(.note(note.id), to: launch.id)
        var edited = note
        edited.body = "Texto novo"
        try await notes.save(edited)
        let saved = try #require(try await notes.note(id: note.id))
        #expect(saved.projectID == launch.id)
        #expect(saved.body == "Texto novo")
        try await projects.assign(.note(note.id), to: nil)
        #expect(try await notes.note(id: note.id)?.projectID == nil)
    }

    /// The note Nocthly writes holds the summary: left behind, the old project would go on knowing the meeting.
    @Test func theNoteOfAMeetingMovesWithIt() async throws {
        let other = Project(name: "Aurora"), meeting = Meeting(title: "Kickoff", appName: "Zoom", projectID: launch.id)
        try await projects.save(other)
        try await meetings.save(meeting)
        let written = Note(body: "# Kickoff\n\nO orçamento subiu.", meetingID: meeting.id, projectID: launch.id)
        try await notes.save(written)
        try await projects.assign(.meeting(meeting.id), to: other.id)
        #expect(try await notes.search("orçamento", in: launch.id, limit: 10).isEmpty)
        #expect(try await notes.note(id: written.id)?.projectID == other.id)
        // Undone, it comes back too.
        try await projects.assign(.meeting(meeting.id), to: launch.id)
        #expect(try await notes.note(id: written.id)?.projectID == launch.id)
        // One the person put elsewhere stays there.
        try await projects.assign(.note(written.id), to: nil)
        try await projects.assign(.meeting(meeting.id), to: other.id)
        #expect(try await notes.note(id: written.id)?.projectID == nil)
    }

    /// The command-line agent remembers what it could see in the project before.
    @Test func aConversationThatMovesStartsItsSessionAgain() async throws {
        let talk = Conversation(title: "x", backendSessionID: "s1", projectID: launch.id)
        try await conversations.save(talk)
        try await projects.assign(.conversation(talk.id), to: launch.id)
        #expect(try await conversations.conversations(limit: 1).first?.backendSessionID == "s1")
        try await projects.assign(.conversation(talk.id), to: nil)
        #expect(try await conversations.conversations(limit: 1).first?.backendSessionID == nil)
    }

    @Test func anAnswerThatEndsAfterTheMoveDoesNotBringTheOldSessionBack() async throws {
        let talk = Conversation(title: "x", projectID: launch.id)
        try await conversations.save(talk)
        try await projects.assign(.conversation(talk.id), to: nil)
        var late = talk
        late.backendSessionID = "s1"
        try await conversations.save(late)
        #expect(try await conversations.conversation(id: talk.id)?.backendSessionID == nil)
    }

    @Test func deletingAProjectKeepsWhatWasInIt() async throws {
        let note = Note(body: "Fica", projectID: launch.id)
        let talk = Conversation(title: "x", backendSessionID: "s1", projectID: launch.id)
        try await notes.save(note)
        try await conversations.save(talk)
        try await projects.delete(id: launch.id)
        #expect(try await projects.projects().isEmpty)
        #expect(try await notes.note(id: note.id)?.projectID == nil)
        let left = try #require(try await conversations.conversations(limit: 1).first)
        #expect(left.projectID == nil)
        #expect(left.backendSessionID == nil)
    }

    @Test func whatIsSavedForAProjectThatIsGoneIsNotLost() async throws {
        let note = Note(body: "Fica", projectID: UUID())
        try await notes.save(note)
        #expect(try await notes.note(id: note.id)?.projectID == nil)
    }

    @Test func undoingAMoveLeavesTheNoteFiledByHand() async throws {
        let other = Project(name: "Outro")
        try await projects.save(other)
        let meeting = Meeting(title: "Kickoff", appName: "Zoom")
        try await meetings.save(meeting)
        let own = Note(body: "Resumo", meetingID: meeting.id), filed = Note(body: "Guardada à mão", meetingID: meeting.id, projectID: launch.id)
        for note in [own, filed] { try await notes.save(note) }

        let gone = try await projects.move(.meeting(meeting.id), to: launch.id)
        #expect(Set(gone) == [.meeting(meeting.id), .note(own.id)])
        try await projects.putBack(gone, in: nil, from: launch.id)
        #expect(try await meetings.record(id: meeting.id)?.meeting.projectID == nil)
        #expect(try await notes.note(id: own.id)?.projectID == nil)
        #expect(try await notes.note(id: filed.id)?.projectID == launch.id)

        // What was filed somewhere else since then stays there too.
        let again = try await projects.move(.meeting(meeting.id), to: launch.id)
        try await projects.assign(.note(own.id), to: other.id)
        try await projects.putBack(again, in: nil, from: launch.id)
        #expect(try await notes.note(id: own.id)?.projectID == other.id)
    }

    /// Whoever wrote the summary read the meeting before the person moved it.
    @Test func aNoteIsBornInTheProjectItsMeetingIsIn() async throws {
        let meeting = Meeting(title: "Kickoff", appName: "Zoom")
        try await meetings.save(meeting)
        try await projects.assign(.meeting(meeting.id), to: launch.id)
        let note = Note(body: "Resumo", meetingID: meeting.id)
        try await notes.create(note)
        #expect(try await notes.note(id: note.id)?.projectID == launch.id)
    }
}
