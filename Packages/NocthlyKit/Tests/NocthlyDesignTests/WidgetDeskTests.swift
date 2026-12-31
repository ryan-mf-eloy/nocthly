import Foundation
import NocthlyCore
import Testing
@testable import NocthlyDesign

private final class ScriptedActing: WidgetActing {
    typealias Call = (action: WidgetAction, input: String?)

    let calls = MutexBox<[Call]>([])
    private let stored: [WidgetDeed]
    private let ready: @Sendable (WidgetAction) throws -> WidgetAction
    private let done: @Sendable (WidgetAction, String?) async throws -> Void

    init(
        stored: [WidgetDeed] = [], ready: @escaping @Sendable (WidgetAction) throws -> WidgetAction = { $0 },
        done: @escaping @Sendable (WidgetAction, String?) async throws -> Void = { _, _ in }
    ) {
        self.stored = stored
        self.ready = ready
        self.done = done
    }

    func prepare(_ action: WidgetAction, in conversationID: UUID?) async throws -> WidgetAction { try ready(action) }

    func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetDeed {
        calls.withLock { $0.append((action, input)) }
        try await done(action, input)
        return WidgetDeed(date: Date(timeIntervalSince1970: 0), action: action, said: input, service: "GitHub")
    }

    func deeds(in conversationID: UUID) async -> [WidgetDeed] { stored }
}

@MainActor
struct WidgetDeskTests {
    private let connection = UUID()
    private let thing = "acme/app#42"

    private func action(
        _ kind: WidgetAction.Kind, input: WidgetAction.Input? = nil, on thing: String = "acme/app#42", question: WidgetAction.Question? = nil
    ) -> WidgetAction {
        WidgetAction(kind: kind, connectionID: connection, tool: "tool", arguments: ["number": 42], input: input, thing: thing, name: thing, question: question)
    }

    private var comment: WidgetAction { action(.comment, input: .text(argument: "body", isRequired: true)) }

    private func place(_ card: String = "a", on thing: String = "acme/app#42") -> WidgetDesk.Place { .init(card: card, connectionID: connection, thing: thing) }

    private func desk(_ acting: ScriptedActing) -> WidgetDesk { WidgetDesk(acting, conversationID: UUID()) }

    private func wait(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), sourceLocation: sourceLocation)
    }

    @Test func whatWasWrittenWaitsForTheNextTime() {
        let desk = desk(ScriptedActing())
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        desk.drafts[place()]?.text = "Almost"
        #expect(desk.isBusy)
        desk.leave(place())
        #expect(!desk.isBusy)
        desk.open(action(.comment, input: comment.input, on: "acme/app#43"), at: place(on: "acme/app#43"), title: "T", serviceID: "github")
        #expect(desk.drafts[place(on: "acme/app#43")]?.text == "")
        desk.open(comment, at: place("b"), title: "T", serviceID: "github")
        #expect(desk.drafts[place("b")]?.text == "Almost")
        // The same thing on another card stays as it is.
        #expect(desk.drafts[place()] == nil)
    }

    @Test func nothingGoesWithoutTheWordsItNeeds() async {
        let acting = ScriptedActing(), desk = desk(acting)
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        #expect(desk.drafts[place()]?.canGo == false)
        desk.drafts[place()]?.text = " \n"
        desk.confirm(place())
        #expect(desk.drafts[place()]?.stage == .ready)
        desk.drafts[place()]?.text = " Good \n"
        desk.confirm(place())
        #expect(desk.drafts[place()]?.stage == .working)
        // Neither twice nor away while it goes.
        desk.confirm(place())
        desk.leave(place())
        #expect(desk.isBusy)
        await wait { !desk.isBusy }
        #expect(acting.calls.withLock { $0.map(\.input) } == ["Good"])
        #expect(desk.lastDeed(at: place("b"), since: nil)?.said == "Good")
        #expect(desk.lastDeed(at: place(on: "acme/app#43"), since: nil) == nil)
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        #expect(desk.drafts[place()]?.text == "")
    }

    @Test func wordsThatAreNotNeededCanBeLeftOut() async {
        let acting = ScriptedActing(), desk = desk(acting)
        desk.open(action(.approve, input: .text(argument: "body", isRequired: false)), at: place(), title: "T", serviceID: "github")
        desk.confirm(place())
        await wait { !desk.isBusy }
        #expect(acting.calls.withLock { $0.map(\.input) } == [nil])
    }

    @Test func aQuestionBringsTheChoices() async {
        let options = [WidgetAction.Option(id: "1", title: "To do"), .init(id: "2", title: "Done")]
        let acting = ScriptedActing(ready: { action in
            var action = action
            action.question = nil
            action.input = .choice(argument: "state", options: options)
            return action
        })
        let desk = desk(acting)
        desk.open(action(.setStatus, input: .choice(argument: "state", options: []), question: .init(tool: "list", arguments: [:], subject: .choices(byName: false))), at: place(), title: "T", serviceID: "linear")
        #expect(desk.drafts[place()]?.stage == .asking && desk.drafts[place()]?.canGo == false)
        await wait { desk.drafts[place()]?.stage == .ready }
        #expect(desk.drafts[place()]?.action.input == .choice(argument: "state", options: options))
        // Where it goes is for the person to say.
        #expect(desk.drafts[place()]?.canGo == false)
        desk.drafts[place()]?.chosen = "2"
        desk.confirm(place())
        await wait { !desk.isBusy }
        #expect(acting.calls.withLock { $0.map(\.input) } == ["2"])
    }

    @Test func aMergeBeginsWithTheUsualWay() {
        let desk = desk(ScriptedActing())
        desk.open(action(.merge, input: .choice(argument: "merge_method", options: [.init(id: "squash", title: "squash"), .init(id: "merge", title: "merge")])), at: place(), title: "T", serviceID: "github")
        #expect(desk.drafts[place()]?.chosen == "squash" && desk.drafts[place()]?.canGo == true)
    }

    @Test func aFailureKeepsTheWordsAndCanBeTriedAgain() async {
        let fails = MutexBox(true)
        let acting = ScriptedActing(done: { _, _ in if fails.withLock({ $0 }) { throw WidgetActionError.refused("Head branch was modified") } })
        let desk = desk(acting)
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        desk.drafts[place()]?.text = "Good"
        desk.confirm(place())
        await wait { desk.drafts[place()]?.stage == .failed("Head branch was modified", canRetry: true) }
        #expect(desk.drafts[place()]?.text == "Good" && desk.lastDeed(at: place(), since: nil) == nil)
        fails.withLock { $0 = false }
        desk.confirm(place())
        await wait { !desk.isBusy }
        #expect(desk.lastDeed(at: place(), since: nil)?.said == "Good")
    }

    @Test func whatCannotEndInAnotherWayIsNotTriedAgain() async {
        let acting = ScriptedActing(done: { _, _ in throw WidgetActionError.unavailable }), desk = desk(acting)
        desk.open(action(.close), at: place(), title: "T", serviceID: "github")
        desk.confirm(place())
        await wait { if case .failed(_, canRetry: false)? = desk.drafts[place()]?.stage { true } else { false } }
        desk.confirm(place())
        #expect(acting.calls.withLock { $0.count } == 1)
        desk.leave(place())
        #expect(!desk.isBusy)
    }

    @Test func aNoToTheApprovalLeadsBackToTheConfirmation() async {
        let acting = ScriptedActing(done: { _, _ in throw WidgetActionError.notApproved }), desk = desk(acting)
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        desk.drafts[place()]?.text = "Good"
        desk.confirm(place())
        await wait { desk.drafts[place()]?.stage == .ready }
        #expect(desk.drafts[place()]?.text == "Good")
    }

    @Test func aReviewOfOnesOwnIsNotOfferedAgain() async {
        let acting = ScriptedActing(ready: { _ in throw WidgetActionError.isOwn }), desk = desk(acting)
        let approve = action(.approve, question: .init(tool: "get_me", arguments: [:], subject: .otherThan("ana")))
        let all = [approve, action(.requestChanges), action(.merge)]
        #expect(desk.actions(all).count == 3)
        desk.open(approve, at: place(), title: "T", serviceID: "github")
        await wait { desk.actions(all).count == 1 }
        #expect(desk.actions(all).map(\.kind) == [.merge])
        #expect(desk.actions([action(.approve, on: "acme/app#43")]).count == 1)
    }

    @Test func whatTakesRoomIsKnownToWhatIsAround() {
        let desk = desk(ScriptedActing()), before = desk.layout
        desk.toggle(place())
        let unfolded = desk.layout
        #expect(unfolded != before)
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        let open = desk.layout
        #expect(open != unfolded)
        // Writing is not a reason to move anything.
        desk.drafts[place()]?.text = "Good"
        #expect(desk.layout == open)
        desk.leave(place())
        #expect(desk.layout == unfolded)
    }

    @Test func onlyWhatTheConnectionStillDoesIsOffered() {
        let desk = desk(ScriptedActing())
        desk.allows = { $0.kind != .merge }
        #expect(desk.actions([action(.approve), action(.merge)]).map(\.kind) == [.approve])
    }

    @Test func anApprovalFindsTheActionByItsCall() async {
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let acting = ScriptedActing(done: { _, _ in for await _ in gate {} }), desk = desk(acting)
        desk.open(comment, at: place(), title: "T", serviceID: "github")
        desk.drafts[place()]?.text = "Good"
        let sent: JSONValue = ["number": 42, "body": "Good"]
        #expect(desk.draft(sending: sent, to: "tool", of: connection) == nil)
        desk.confirm(place())
        #expect(desk.draft(sending: sent, to: "tool", of: connection) === desk.drafts[place()])
        #expect(desk.draft(sending: ["number": 42, "body": "Bad"], to: "tool", of: connection) == nil)
        #expect(desk.draft(sending: sent, to: "other", of: connection) == nil)
        #expect(desk.draft(sending: sent, to: "tool", of: UUID()) == nil)
        open.finish()
        await wait { !desk.isBusy }
    }

    /// Asking what the action still lacks may need an approval too. It is a question, and not the action.
    @Test func anApprovalFindsWhatTheActionAsksFirst() {
        let question = WidgetAction.Question(tool: "read", arguments: ["number": 42], subject: .choices(byName: true)), desk = desk(ScriptedActing())
        desk.open(action(.setStatus, question: question), at: place(), title: "T", serviceID: "jira")
        let draft = desk.draft(sending: ["number": 42], to: "read", of: connection)
        #expect(draft === desk.drafts[place()] && draft?.isConfirmed == false)
        #expect(desk.draft(sending: ["number": 42], to: "tool", of: connection) == nil)
    }

    @Test func theOnlyWayToGoIsChosenAlready() {
        let desk = desk(ScriptedActing())
        func options(_ names: [String]) -> WidgetAction.Input { .choice(argument: "to", options: names.map { .init(id: $0, title: $0) }) }
        desk.open(action(.setStatus, input: options(["In Progress"])), at: place(), title: "T", serviceID: "jira")
        #expect(desk.drafts[place()]?.canGo == true)
        desk.open(action(.setStatus, input: options(["In Progress", "Done"])), at: place("b"), title: "T", serviceID: "jira")
        #expect(desk.drafts[place("b")]?.canGo == false)
    }

    /// The approval shows these instead of the names of the arguments.
    @Test func saysInWordsWhatGoesAlong() {
        let desk = desk(ScriptedActing())
        func details(_ action: WidgetAction, _ change: (WidgetActionDraft) -> Void = { _ in }) -> [String]? {
            desk.open(action, at: place(), title: "T", serviceID: "github")
            let draft = desk.drafts[place()]
            draft.map(change)
            return draft?.details
        }
        let merge = WidgetAction(
            kind: .merge, connectionID: connection, tool: "tool", arguments: ["expectedHeadSha": "4f2a91c0"],
            input: .choice(argument: "merge_method", options: ["squash", "rebase"].map { .init(id: $0, title: $0) }), thing: thing, name: thing
        )
        #expect(details(merge) { $0.choice = "rebase" } == ["commit 4f2a91c", "Rebase"])
        #expect(details(action(.comment, input: .text(argument: "body", isRequired: true))) { $0.text = " Good " } == ["Good"])
        #expect(details(action(.close)) == [])
    }

    @Test func aLaterAnswerHasNothingToSayOfWhatWasDoneBefore() async {
        let deed = WidgetDeed(date: Date(timeIntervalSince1970: 1000), action: action(.approve), service: "GitHub"), desk = desk(ScriptedActing(stored: [deed]))
        await desk.load()
        #expect(desk.lastDeed(at: place(), since: nil) == deed && desk.lastDeed(at: place(), since: Date(timeIntervalSince1970: 900)) == deed)
        #expect(desk.lastDeed(at: place(), since: Date(timeIntervalSince1970: 1100)) == nil)
    }

    @Test func whatWasDoneBeforeComesBack() async {
        let old = WidgetDeed(date: Date(timeIntervalSince1970: 0), action: action(.approve), service: "GitHub")
        let desk = desk(ScriptedActing(stored: [old]))
        await desk.load()
        await desk.load()
        #expect(desk.deeds == [old] && desk.lastDeed(at: place(), since: nil) == old)
        desk.clear()
        #expect(desk.deeds.isEmpty)
    }

    // MARK: Words

    @Test func fewAreAtHandAndTheRestIsBehindOneMenu() {
        let kinds: [WidgetAction.Kind] = [.rerun, .approve, .merge, .comment, .requestChanges, .close]
        func split(_ count: Int) -> [Int] {
            let (atHand, more) = WidgetActionText.split(kinds.prefix(count).map { action($0) })
            return [atHand.count, more.count]
        }
        let found = (0...6).map(split)
        #expect(found == [[0, 0], [1, 0], [2, 0], [3, 0], [2, 2], [3, 2], [3, 3]])
    }

    @Test func theConfirmationTellsWhatReallyGoes() {
        let sentence = WidgetActionText.sentence(action(.merge), title: "Totally harmless", serviceID: "github")
        #expect(sentence == L("Mesclar acme/app#42", "Merge acme/app#42"))
        var mail = action(.reply)
        mail.arguments = ["to": ["ana@example.com", "rui@example.com"], "subject": "Re: Contract", "replyToMessageId": "m"]
        #expect(WidgetActionText.facts(mail) == [L("para ana@example.com, rui@example.com", "to ana@example.com, rui@example.com"), "Re: Contract"])
        #expect(WidgetActionText.confirmation(mail, serviceID: "gmail") == L("Salvar rascunho", "Save draft"))
        #expect(WidgetActionText.confirmation(action(.reply), serviceID: "slack") == L("Enviar", "Send"))
        var merge = action(.merge)
        merge.arguments = ["expectedHeadSha": "4f2a91c0d7aa"]
        #expect(WidgetActionText.facts(merge) == ["commit 4f2a91c"])
    }

    @Test func anIssueIsClosedAndATaskIsCompleted() {
        #expect(WidgetActionText.label(.close, serviceID: "github") == L("Fechar", "Close"))
        #expect(WidgetActionText.label(.close, serviceID: "todoist") == L("Concluir", "Complete"))
    }

    @Test func everyActionHasItsWords() {
        for kind in WidgetAction.Kind.allCases {
            let action = action(kind), deed = WidgetDeed(date: Date(timeIntervalSince1970: 0), action: action, service: "GitHub")
            let words = [
                WidgetActionText.label(kind, serviceID: nil), WidgetActionText.sentence(action, title: "T", serviceID: nil),
                WidgetActionText.confirmation(action, serviceID: nil), WidgetActionText.result(deed, serviceID: nil), WidgetActionText.symbol(kind),
            ]
            #expect(!words.contains(""))
        }
    }
}
