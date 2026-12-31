import CoreGraphics
import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import AssistantFeature

private let now = DemoData.now

struct ScrollFollowTests {
    private func position(_ offset: CGFloat, _ content: CGFloat, _ container: CGFloat = 200) -> ScrollFollow.Position {
        ScrollFollow.Position(offset: offset, content: content, container: container)
    }

    @Test func goesToTheEndAsTextArrives() {
        var follow = ScrollFollow()
        let moves1 = follow.update(position(0, 500))
        #expect(moves1 == .end)
        let moves2 = follow.update(position(300, 500))
        #expect(moves2 == nil)
        let moves3 = follow.update(position(300, 540))
        #expect(moves3 == .end)
    }

    @Test func stopsWhenThePersonScrollsUp() {
        var follow = ScrollFollow()
        _ = follow.update(position(300, 500))
        // Even a little, and even while text arrives.
        _ = follow.update(position(290, 510))
        #expect(!follow.isFollowing)
        let moves4 = follow.update(position(290, 900))
        #expect(moves4 == nil)
    }

    @Test func followsAgainNearTheEndOrOnRequest() {
        var follow = ScrollFollow()
        _ = follow.update(position(300, 500))
        _ = follow.update(position(100, 500))
        #expect(!follow.isFollowing)
        _ = follow.update(position(280, 500))
        #expect(follow.isFollowing)
        _ = follow.update(position(100, 500))
        follow.jump()
        #expect(follow.isFollowing)
    }

    @Test func keepsThePlaceWhenOlderTurnsAppear() {
        var follow = ScrollFollow()
        _ = follow.update(position(300, 500))
        _ = follow.update(position(0, 500))
        follow.reveal()
        let revealed = follow.update(position(0, 1700))
        #expect(revealed == .offset(1200))
        let settled = follow.update(position(1200, 1700))
        #expect(settled == nil)
        #expect(!follow.isFollowing)
        // Only once: text that arrives later is below.
        let later = follow.update(position(1200, 1900))
        #expect(later == nil)
    }

    @Test func ignoresBouncesAndLayoutChanges() {
        var follow = ScrollFollow()
        _ = follow.update(position(300, 500))
        _ = follow.update(position(330, 500))
        _ = follow.update(position(300, 500))
        #expect(follow.isFollowing)
        // A card folded: the content got shorter and the offset with it.
        _ = follow.update(position(200, 400))
        #expect(follow.isFollowing)
        // The field grew.
        let moves5 = follow.update(position(200, 400, 150))
        #expect(moves5 == .end)
    }
}

struct TurnTests {
    @Test func splitsAConversationInTurns() {
        let catalog = ToolCatalog(states: DemoData.connections)
        let call = DemoData.messages.flatMap(\.toolCalls)[0]
        let turns = Turn.turns(DemoData.messages + [.user("And now?")], tools: [call.id: catalog.activity(for: call)].compactMapValues(\.self))
        #expect(turns.count == 2)
        #expect(turns[0].blocks.count == 2)
        #expect(turns[0].tools.map(\.title) == [DemoData.notionTool.title])
        #expect(turns[0].answer == DemoData.messages.last?.text)
        #expect(turns[1].question == "And now?")
        #expect(turns[1].blocks.isEmpty)
    }

    @Test func blankReasoningIsNotShown() {
        let message = ChatMessage(role: .assistant, parts: [.reasoning(text: "  ", signature: "x"), .text("Hi"), .text(" there")])
        let turn = Turn([.user("Hello"), message], tools: [:])
        #expect(turn?.blocks.map(\.content) == [.answer("Hi there")])
    }

    @Test func blocksKeepTheirPlaceWhileTextGrows() {
        let question = ChatMessage.user("Hello")
        var answer = ChatMessage(role: .assistant, parts: [.reasoning(text: "Hmm", signature: nil)])
        let before = Turn([question, answer], tools: [:])
        answer.parts.append(.text("One"))
        let after = Turn([question, answer], tools: [:])
        #expect(before?.id == after?.id)
        #expect(before?.blocks.map(\.id) == [0])
        #expect(after?.blocks.map(\.id) == [0, 1])
    }

    @Test func whatWasDoneForOneTextIsToldTogether() {
        let catalog = ToolCatalog(states: DemoData.connections)
        let search = ToolCall(id: "1", name: "notion_search", arguments: [:]), notes = ToolCall(id: "2", name: "notes_search", arguments: [:])
        let messages = [
            ChatMessage.user("Hello"),
            ChatMessage(role: .assistant, parts: [.reasoning(text: "Hmm", signature: nil), .toolCall(search)]),
            ChatMessage(role: .tool, parts: [.toolResult(.text("ok", callID: "1"))]),
            ChatMessage(role: .assistant, parts: [.reasoning(text: "More", signature: nil), .toolCall(notes)]),
            ChatMessage(role: .tool, parts: [.toolResult(.text("ok", callID: "2"))]),
            ChatMessage(role: .assistant, parts: [.text("Done")]),
        ]
        let tools = [search, notes].compactMap { call in catalog.activity(for: call).map { (call.id, $0) } }
        let turn = Turn(messages[...], tools: Dictionary(uniqueKeysWithValues: tools))
        #expect(turn?.sections.count == 2)
        guard case .work(let work)? = turn?.sections.first?.content else { return #expect(Bool(false), "The work comes first") }
        #expect(work.steps.count == 4)
        #expect(work.tools.map(\.id) == ["1", "2"])
        #expect(turn?.sections.last?.content == .answer("Done"))
        #expect(turn?.sections.first?.id == turn?.blocks.first?.id)
    }
}

struct WorkTests {
    private let catalog = ToolCatalog(states: DemoData.connections)

    private func work(_ tools: (name: String, state: ToolActivity.State)...) -> Work {
        Work(steps: tools.enumerated().compactMap { index, tool in
            guard var activity = catalog.activity(for: ToolCall(id: "\(index)", name: tool.name, arguments: [:])) else { return nil }
            activity.state = tool.state
            return .tool(activity)
        })
    }

    @Test func namesEachSourceOnceAndNotTheOnesNeverReached() {
        let work = work(("notion_search", .done), ("notes_search", .done), ("notion_search", .failed), ("slack_send_message", .notAllowed))
        #expect(work.sources.map(\.name) == ["Notion", L("Notas", "Notes")])
    }

    @Test func whatWasKeptIsSaidByItsOwnLine() throws {
        let memory = Memory(text: "Prefere manhãs"), call = ToolCall(id: "1", name: "memory_save", arguments: ["text": "Prefere manhãs"])
        var tool = try #require(catalog.activity(for: call))
        #expect(tool.service.iconID == "memory" && tool.memoryChange == nil)
        tool.finish(with: ToolResult(callID: "1", content: [.text("Kept")], structured: MemoryChange(after: memory).structured), widget: nil, at: nil)
        #expect(tool.memoryChange?.after == memory)
        #expect(Work(steps: [.tool(tool)]).isDrawn)
        let changes = [MemoryChange(after: memory), MemoryChange(before: memory, after: memory), MemoryChange(before: memory)]
        #expect(Set(changes.map { MemoryText.done($0, .stands) }).count == 3)
        #expect(Set(changes.map { MemoryText.done($0, .undone) }).count == 1)
    }

    @Test func drawingsNameTheirServicesOnlyWhenAllOfThemHaveOne() {
        func drawn(_ tools: (name: String, state: ToolActivity.State, hasDrawing: Bool)...) -> Bool {
            Work(steps: tools.enumerated().compactMap { index, tool in
                guard var activity = catalog.activity(for: ToolCall(id: "\(index)", name: tool.name, arguments: [:])) else { return nil }
                activity.state = tool.state
                activity.widget = tool.hasDrawing ? WidgetModel(title: "", serviceName: "Notion", content: .list([])) : nil
                return .tool(activity)
            }).isDrawn
        }
        #expect(drawn(("notion_search", .done, true)))
        #expect(!drawn(("notion_search", .done, true), ("notes_search", .done, false)))
        #expect(drawn(("notion_search", .done, true), ("slack_send_message", .notAllowed, false)), "it was never reached")
        #expect(!drawn(("slack_send_message", .notAllowed, false)))
        #expect(!drawn())
    }

    @Test func saysWhatDidNotGoAsAsked() {
        #expect(work(("notion_search", .done)).problems.isEmpty)
        #expect(work(("notion_search", .failed), ("notes_search", .notAllowed), ("notes_search", .notAllowed)).problems
            == L("1 falhou, 2 não permitidas", "1 failed, 2 not allowed"))
    }

    @Test func talksFirstAboutWhatWaitsForThePerson() {
        #expect(work(("slack_send_message", .waiting), ("notion_search", .running)).active?.name == "slack_send_message")
        #expect(work(("notion_search", .running), ("notes_search", .running)).active?.name == "notes_search")
        #expect(work(("notion_search", .done)).active == nil)
    }

    @Test func tellsWhatIsHappening() throws {
        #expect(ActionText.progress(of: try #require(work(("notion_search", .running)).active)) == L("Buscando no Notion", "Searching Notion"))
        #expect(ActionText.progress(of: try #require(work(("notes_read", .running)).active)) == L("Lendo a nota", "Reading the note"))
        #expect(ActionText.progress(of: try #require(work(("slack_send_message", .waiting)).active)) == L("Esperando você", "Waiting for you"))
    }
}

struct NextStepTests {
    @Test(arguments: [
        ("Faltam dois itens.\n\nQuer que eu reserve 16h hoje?", "Reserve 16h hoje"),
        ("All set. Want me to book 4 pm today?", "Book 4 pm today"),
        ("Done.\n\n**Would you like me to add it to `Launch`?**", "Add it to Launch"),
        ("O arquivo v2.1 está pronto. Posso enviar para a Marina?", "Enviar para a Marina"),
    ])
    func readsTheOfferAtTheEnd(answer: String, title: String) throws {
        let next = try #require(NextStep(answer: answer))
        #expect(next.title == title)
        // What is asked is what the button said.
        #expect(next.question.contains(title))
    }

    @Test(arguments: [
        "Faltam dois itens.", "Quer que eu reserve 16h? Ainda dá tempo.", "What do you think?", "",
        "Want me to book today or tomorrow?", "Quer que eu envie ou prefere esperar?",
        "Should I rewrite the whole launch plan with everything that was agreed in the meeting?",
        // Good manners, not an offer.
        "Pronto. Posso ajudar com mais alguma coisa?", "Feito. Quer que eu faça algo mais?", "Done. Want me to help with anything else?",
    ])
    func offersNothingWhenYesWouldNotBeClear(answer: String) {
        #expect(NextStep(answer: answer) == nil)
    }
}

struct ToolTests {
    private let catalog = ToolCatalog(states: DemoData.connections)

    @Test func namesNativeAndConnectedTools() {
        let native = catalog.activity(for: ToolCall(id: "1", name: "notes_search", arguments: ["query": "launch"]))
        #expect(native?.title == L("Buscar notas", "Search notes"))
        #expect(native?.service.iconID == "notes")
        #expect(native?.detail == "launch")
        let connected = catalog.activity(for: ToolCall(id: "2", name: "notion_search", arguments: [:]))
        #expect(connected?.service == ToolService(name: "Notion", iconID: "notion"))
    }

    @Test func aToolSaysWhichAccountOnlyWhenThereAreMore() throws {
        let mail = TwoAccounts()
        let catalog = ToolCatalog(states: mail.states, entries: [mail.entry])
        let call = ToolCall(id: "1", name: "gmail-2_send", arguments: ["to": "bia@example.com"])
        let activity = try #require(catalog.activity(for: call))
        #expect(activity.service == ToolService(name: "Gmail", iconID: "gmail", account: "ana@acme.test"))
        #expect(ActionText.name(of: activity) == L("Send no Gmail · ana@acme.test", "Send in Gmail · ana@acme.test"))
        var request = ApprovalRequest(tool: mail.states[1].tools[0], call: call, destination: "Gmail", account: "ana@acme.test")
        #expect(catalog.service(of: request).account == "ana@acme.test")
        request.account = nil
        #expect(ToolCatalog(states: [mail.states[0]], entries: [mail.entry]).service(of: request).account == nil)
    }

    @Test func showsTheToolBehindTheWrapperAndHidesTheMachinery() {
        let wrapped = ToolCall(id: "1", name: "use_tool", arguments: ["name": "notion_search", "arguments": ["query": "beta"]])
        let activity = catalog.activity(for: wrapped)
        #expect(activity?.name == "notion_search")
        #expect(activity?.detail == "beta")
        #expect(catalog.activity(for: ToolCall(id: "2", name: "find_tools", arguments: [:])) == nil)
    }

    @Test func readsHowAToolEnded() {
        #expect(ToolActivity.state(of: .text("ok", callID: "1")) == .done)
        #expect(ToolActivity.state(of: .text("Server error", callID: "1", isError: true)) == .failed)
        #expect(ToolActivity.state(of: .interrupted(.notAllowed, "No", callID: "1")) == .notAllowed)
        #expect(ToolActivity.state(of: .interrupted(.cancelled, "Stop", callID: "1")) == .cancelled)
        // A server's own words prove nothing.
        #expect(ToolActivity.state(of: .text("Cancelled by the server", callID: "1", isError: true)) == .failed)
    }

    @Test func aDayIsReadAsPeopleWriteIt() {
        for day in ["2027-01-15", "2027-01-15T09:00:00-03:00", "2027-01-15T09:00:00.000Z"] {
            #expect(ToolText.mainValue(of: ["start": .string(day)]) == L("15 de jan.", "Jan 15"))
        }
        #expect(ToolText.mainValue(of: ["query": "2027-01-15 launch"]) == "2027-01-15 launch")
        #expect(ToolText.mainValue(of: ["query": "2027-13-45"]) == "2027-13-45")
    }

    @Test func aServiceIsNamedBesideItsMark() throws {
        func name(_ tool: String, _ title: String) throws -> String {
            let descriptor = ToolDescriptor(
                name: tool, title: title, description: "", inputSchema: nil, access: .read, origin: .connection(id: DemoData.notionID, toolName: tool)
            )
            return ActionText.name(of: try #require(catalog.activity(for: ToolCall(id: "1", name: tool, arguments: [:]), tool: descriptor)))
        }
        #expect(try name("notion_fetch", "Fetch page") == L("Fetch page no Notion", "Fetch page in Notion"))
        #expect(try name("notion_search", "Search Notion") == "Search Notion")
        let native = try #require(catalog.activity(for: ToolCall(id: "1", name: "calendar_events", arguments: [:])))
        #expect(ActionText.name(of: native) == L("Ver agenda", "See calendar"))
    }

    @Test func humanizesNames() {
        #expect(ToolText.humanized("send_message") == "Send message")
        #expect(ToolText.humanized("createPullRequest") == "Create pull request")
        #expect(ToolText.humanized("get-URL") == "Get URL")
    }

    @Test func showsEveryArgumentRequiredFirst() {
        let fields = ToolText.fields(
            of: ["text": "Hi", "channel": "#general", "silent": true, "tags": ["a", "b"], "nothing": nil, "extra": ["deep": 1]],
            schema: ["required": ["channel", "text"]]
        )
        #expect(fields.map(\.label).prefix(2) == [L("Canal", "Channel"), L("Mensagem", "Message")])
        #expect(fields.map(\.value).contains(L("Sim", "Yes")))
        #expect(fields.map(\.value).contains("a, b"))
        #expect(fields.contains { $0.label == "Extra" && $0.value.contains("deep") })
        #expect(fields.count == 5)
    }

    private func request(_ name: String, _ arguments: JSONValue, title: String = "Send message", access: ToolAccess = .write) -> ApprovalRequest {
        ApprovalRequest(
            tool: ToolDescriptor(
                name: name, title: title, description: "", inputSchema: nil, access: access, origin: .connection(id: DemoData.slackID, toolName: name)
            ),
            call: ToolCall(id: "1", name: name, arguments: arguments), destination: "Slack"
        )
    }

    @Test func asksInPlainWords() {
        #expect(ApprovalText.question(for: DemoData.approval) == L("Enviar em #lancamento?", "Send to #launch?"))
        #expect(ApprovalText.verb(for: DemoData.approval) == L("Enviar", "Send"))
        var request = DemoData.approval
        request.tool = DemoData.notionTool
        request.destination = "Notion"
        #expect(ApprovalText.question(for: request) == L("Buscar no Notion?", "Search Notion?"))
        request.tool = ToolDescriptor(name: "notes_create", title: "", description: "", inputSchema: nil, access: .write)
        request.destination = "Notes"
        #expect(ApprovalText.question(for: request) == "Notes create?")
    }

    @Test func namesWhoReceivesItOnlyWhenAPersonCanReadIt() {
        #expect(ApprovalText.question(for: request("chat_postMessage", ["channel": "#general"])) == L("Enviar em #general?", "Send to #general?"))
        #expect(ApprovalText.question(for: request("send_email", ["to": ["ana@example.com"]])) == L("Enviar para ana@example.com?", "Send to ana@example.com?"))
        // Several people, numbers and long texts are listed below the question instead.
        for arguments: JSONValue in [["channel": "C024BE91L"], ["to": ["a@x.com", "b@x.com"]], ["to": .string(String(repeating: "a", count: 60))], ["channel": "a\nb"]] {
            #expect(ApprovalText.target(of: request("send_message", arguments)) == nil)
            #expect(ApprovalText.question(for: request("send_message", arguments)) == L("Send message no Slack?", "Send message in Slack?"))
        }
        // It does not go to someone, so the title says what it does.
        #expect(ApprovalText.target(of: request("create_channel", ["channel": "#general"])) == nil)
    }

    @Test func aMemoryIsAskedInItsOwnWordsAndWhole() {
        func request(_ name: String, _ arguments: JSONValue) -> ApprovalRequest {
            ApprovalRequest(
                tool: ToolDescriptor(name: name, title: "Remember", description: "", inputSchema: nil, access: .write), call: ToolCall(id: "1", name: name, arguments: arguments),
                destination: "Memory"
            )
        }
        let long = String(repeating: "manhã ", count: 60)
        let new = request("memory_save", ["text": .string(long), "private": true])
        #expect(ApprovalText.question(for: new) == L("Lembrar disto?", "Remember this?") && ApprovalText.verb(for: new) == L("Lembrar", "Remember"))
        #expect(ApprovalText.fields(of: new, undrawn: nil).map(\.value) == [long])
        let correction = request("memory_save", ["text": "Prefere tardes", "replaces": "Prefere\u{200B} manhãs", "everywhere": true])
        #expect(ApprovalText.fields(of: correction, undrawn: nil).map(\.value) == ["Prefere\u{FFFD} manhãs", "Prefere tardes", L("Tudo", "Everything")])
        #expect(ApprovalText.question(for: request("memory_forget", ["text": "a"])) == L("Esquecer isto?", "Forget this?"))
        // A connection with a tool of the same name is an action like any other.
        var other = new
        other.tool.origin = .connection(id: DemoData.slackID, toolName: "memory_save")
        #expect(ApprovalText.question(for: other) != ApprovalText.question(for: new))
    }

    @Test func everythingThatGoesIsShown() {
        let request = request("send_message", ["channel": "#general", "text": "Hi", "thread": "42"])
        // The question has the channel.
        #expect(Set(ApprovalText.fields(of: request, undrawn: nil).map(\.key)) == ["text", "thread"])
        #expect(ApprovalText.fields(of: request, undrawn: ["thread"]).map(\.key) == ["thread"])
        #expect(ApprovalText.fields(of: request, undrawn: ["channel"]).map(\.key) == ["channel"])
        #expect(ApprovalText.fields(of: self.request("send_message", "Hi"), undrawn: []).map(\.value) == ["Hi"])
        // A name that reads differently from what it is.
        let turned = self.request("send_message", ["channel": "#gen\u{202E}lare"])
        #expect(ApprovalText.target(of: turned) == nil)
        #expect(ApprovalText.fields(of: turned, undrawn: nil).map(\.value) == ["#gen\u{FFFD}lare"])
        let hidden = self.request("send_message", ["text": "Hi 👩‍💻 ❤️\n\u{E0041}\u{200B}"])
        #expect(ApprovalText.fields(of: hidden, undrawn: nil).map(\.value) == ["Hi 👩‍💻 ❤️\n\u{FFFD}\u{FFFD}"])
    }

    @Test func aNoteThatWouldChangeIsNamed() {
        func request(_ name: String, _ arguments: JSONValue, origin: ToolOrigin = .native) -> ApprovalRequest {
            ApprovalRequest(
                tool: ToolDescriptor(name: name, title: "", description: "", inputSchema: nil, access: .write, origin: origin),
                call: ToolCall(id: "1", name: name, arguments: arguments), destination: ""
            )
        }
        let change = request("notes_update", ["id": .string(DemoData.noteID.uuidString), "body": "# New"])
        #expect(ApprovalText.note(changedBy: change) == DemoData.noteID)
        let fields = ApprovalText.fields(of: change, undrawn: nil, noteTitle: "Launch checklist")
        #expect(fields.map(\.value).sorted() == ["# New", "Launch checklist"])
        // A name that did not come leaves the number.
        #expect(ApprovalText.fields(of: change, undrawn: nil).map(\.value).contains(DemoData.noteID.uuidString))
        #expect(ApprovalText.note(changedBy: request("notes_create", ["id": .string(DemoData.noteID.uuidString)])) == nil)
        // A server that names its tool like one of the app's own.
        #expect(ApprovalText.note(changedBy: request("notes_update", ["id": .string(DemoData.noteID.uuidString)], origin: .connection(id: UUID(), toolName: "x"))) == nil)
    }

    @Test func buttonsSayWhatTheyDo() {
        #expect(ActionVerb(toolName: "delete-page") == .delete)
        #expect(ActionVerb(toolName: "createPullRequest") == .create)
        #expect(ActionVerb(toolName: "chat_postMessage") == .send)
        // Words inside other words do not count.
        #expect(ActionVerb(toolName: "addendum_settings") == nil)
        #expect(ActionVerb(toolName: "pull_request_review_write") == .review)
        #expect(ActionVerb(toolName: "pull_request_read") == .read)
        #expect(ActionVerb(toolName: "transitionJiraIssue") == .update)
        #expect(ActionVerb(toolName: "save_issue") == .save)
        #expect(ActionVerb(toolName: "uncomplete-tasks") == .reopen)
        #expect(ApprovalText.verb(for: request("frobnicate", [:])) == L("Permitir", "Allow"))
        // What asks first does more than read, whatever its name says.
        #expect(ApprovalText.verb(for: request("list_delete_all", [:], access: .destructive)) == L("Permitir", "Allow"))
        var screen = DemoData.approval
        screen.tool = ToolDescriptor(name: "screen_capture", title: L("Ver a tela", "See the screen"), description: "", inputSchema: nil, access: .write)
        #expect(ApprovalText.verb(for: screen) == L("Permitir", "Allow"))
    }
}

struct DraftTests {
    @Test func addingKeepsWhatWasWritten() {
        var draft = ComposerDraft(text: "Mine", notes: ["a"])
        draft.add(ComposerDraft(text: "Theirs", notes: ["a", "b"], purpose: .meetingAnswer))
        #expect(draft.text == "Mine\nTheirs")
        #expect(draft.notes == ["a", "b"])
        #expect(draft.purpose == .meetingAnswer)
    }

    @Test func contextAloneIsNotAQuestion() {
        #expect(!ComposerDraft(text: " \n", notes: ["a"]).canSend)
        #expect(ComposerDraft(images: [AttachedImage(ImageAttachment(data: Data(), mimeType: "image/png"))]).canSend)
    }

    @Test func chipShowsTheFirstLine() {
        #expect(ComposerDraft.chipTitle(of: "\n  Meeting: Launch\nTranscript") == "Meeting: Launch")
        #expect(ComposerDraft.chipTitle(of: String(repeating: "a", count: 90)).count == 48)
    }

    @Test func previewHasNoMarkdown() {
        #expect(PlainText.preview(of: "## **Two items** are [left](https://x.com):\n1. a") == "Two items are left:")
        #expect(PlainText.preview(of: "").isEmpty)
    }
}

/// One person with two accounts of a service.
struct TwoAccounts {
    let entry = CatalogEntry(
        id: "gmail", name: "Gmail", summary: BilingualText("", ""), transport: .http(url: URL(filePath: "/mail")), auth: .oauth,
        signIn: .oneClick, helpURL: URL(filePath: "/"), symbol: "envelope"
    )
    let states: [ConnectionState]

    init() {
        let transport = entry.transport
        states = [("gmail", "Gmail", "ana@example.com"), ("gmail-2", "Gmail 2", "ana@acme.test")].map { key, name, account in
            let config = ConnectionConfig(name: name, catalogID: "gmail", account: account, transport: transport)
            return ConnectionState(config: config, status: .connected(toolCount: 1), tools: [ToolDescriptor(
                name: "\(key)_send", title: "Send", description: "", inputSchema: nil, access: .write, origin: .connection(id: config.id, toolName: "send")
            )])
        }
    }
}

struct SuggestionTests {
    private var facts: Suggestion.Facts {
        Suggestion.Facts(
            live: DemoData.live, events: DemoData.events, meetings: [DemoData.meeting, DemoData.pastMeeting], notes: DemoData.notes,
            connections: DemoData.connections
        )
    }

    @Test func comeFromWhatIsAtHand() {
        let made = Suggestion.make(from: facts, now: now)
        #expect(made.map(\.id) == ["live", "event", "meeting"])
        var quiet = facts
        quiet.live = nil
        quiet.meetings = []
        // The running event is not worth preparing for, and only Notion is connected.
        #expect(Suggestion.make(from: quiet, now: now).map(\.id) == ["event", "note", "service-\(DemoData.notionID)"])
        #expect(Suggestion.make(from: Suggestion.Facts(), now: now).isEmpty)
    }

    @Test func aServiceIsAskedOnceForAllOfItsAccounts() {
        let mail = TwoAccounts()
        let made = Suggestion.make(from: Suggestion.Facts(connections: mail.states, catalog: [mail.entry]), now: now)
        #expect(made.map(\.iconName) == ["Gmail"])
    }

    @Test func otherPeoplesWordsAreOnlyContext() {
        for suggestion in Suggestion.make(from: facts, now: now) {
            #expect(!suggestion.question.contains(DemoData.pastMeeting.title))
            #expect(!suggestion.question.contains(DemoData.events[2].title))
        }
    }
}

@MainActor
struct HistoryTests {
    private func history(of repository: DemoConversations) -> HistoryModel {
        var services = AppServices.demo(isEmpty: true)
        services.conversations = repository
        return HistoryModel(services: services, now: { now })
    }

    private func conversation(_ title: String, daysAgo: Double) -> Conversation {
        let date = now.addingTimeInterval(-daysAgo * 86_400)
        return Conversation(title: title, createdAt: date, updatedAt: date)
    }

    @Test func groupsByDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let groups = HistoryGroup.groups(
            [conversation("d", daysAgo: 60), conversation("a", daysAgo: 0), conversation("b", daysAgo: 1), conversation("c", daysAgo: 5)],
            now: now, calendar: calendar, locale: Locale(identifier: "en_US")
        )
        #expect(groups.map(\.title) == [L("Hoje", "Today"), L("Ontem", "Yesterday"), L("Últimos 7 dias", "Last 7 days"), "November 2026"])
        #expect(groups.flatMap(\.conversations).map(\.title) == ["a", "b", "c", "d"])
    }

    @Test func searchesAndMovesTheSelection() async {
        let repository = DemoConversations(isEmpty: true)
        for (index, title) in ["Café da manhã", "Preços", "Cafeteira"].enumerated() { repository.save(conversation(title, daysAgo: Double(index))) }
        let model = history(of: repository)
        await model.load()
        #expect(model.selection == nil)
        model.query = "cafe"
        #expect(model.groups.flatMap(\.conversations).map(\.title) == ["Café da manhã", "Cafeteira"])
        let first = model.selection
        model.moveSelection(by: 1)
        #expect(model.selection != first)
        model.moveSelection(by: 5)
        #expect(model.selection == model.groups.flatMap(\.conversations).last?.id)
    }

    @Test func renamesWithoutTouchingTheRest() async throws {
        let repository = DemoConversations(isEmpty: false)
        let model = history(of: repository)
        await model.load()
        model.beginRenaming(DemoData.conversation)
        model.newTitle = "  New \n name "
        try await model.finishRenaming()
        #expect(repository.conversation(id: DemoData.conversationID)?.title == "New name")
        #expect(repository.conversation(id: DemoData.conversationID)?.updatedAt == DemoData.conversation.updatedAt)
        model.beginRenaming(DemoData.conversation)
        model.newTitle = "  "
        try await model.finishRenaming()
        #expect(repository.conversation(id: DemoData.conversationID)?.title == "New name")
    }

    @Test func deletingCanBeUndone() async throws {
        let repository = DemoConversations(isEmpty: false)
        let model = history(of: repository)
        let undo = try await model.delete(DemoData.conversation)
        #expect(repository.conversations(in: nil, limit: 9).isEmpty)
        try await undo()
        #expect(repository.conversations(in: nil, limit: 9) == [DemoData.conversation])
        #expect(repository.messages(in: DemoData.conversationID) == DemoData.messages)
    }
}

@MainActor
struct AttachTests {
    /// The file window belongs to macOS, so whoever sees the screen in the call sees it too.
    @Test(arguments: [nil, DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")])
    func theFileWindowAsksFirstDuringACall(_ call: DetectedMeeting?) async {
        let system = PickerSystem()
        var services = AppServices.demo(isEmpty: true)
        services.system = system
        services.meetingControl = DemoMeetingControl(live: nil, detected: call)
        let session = AssistantSession(services: services, notch: NotchModel(), settings: SettingsStore(fileURL: nil), now: { now })
        let attacher = session.attacher
        await attacher.chooseFiles(for: session.fresh)
        #expect(attacher.confirmsPicker == (call != nil))
        #expect(system.picks == (call == nil ? 1 : 0))
    }
}

/// Counts how many times the system's file window opened.
@MainActor
final class PickerSystem: SystemActions {
    private(set) var picks = 0
    private(set) var opened: [URL] = []
    func pickFiles() async -> [URL] {
        picks += 1
        return []
    }
    func pickImage() async -> URL? { nil }
    func pickFolder(prompt: String) async -> URL? { nil }
    func open(_ url: URL) { opened.append(url) }
    func copyToClipboard(_ text: String) {}
    func copyImageToClipboard(_ png: Data) {}
    func revealInFinder(_ url: URL) {}
    func beginScreenshot() {}
    func beginRecording() {}
    func setLaunchAtLogin(_ enabled: Bool) throws {}
    func runStealthProbe() async -> StealthStatus { .hidden }
    var stealthStatus: StealthStatus { .hidden }
    func quit() {}
}
