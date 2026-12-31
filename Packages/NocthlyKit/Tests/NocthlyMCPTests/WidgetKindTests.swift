import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

private let now = Date(timeIntervalSince1970: 1_769_097_600) // 2026-01-22 13:00 in São Paulo

private func made(_ service: String?, _ json: String, arguments: JSONValue = [:], name: String = "Acme") throws -> WidgetModel {
    var connection = service.map(ConnectionConfig.service) ?? .custom()
    if service == nil { connection.name = name }
    let tool = ToolDescriptor(name: "x_tool", title: "The tool", description: "", inputSchema: [:], access: .read, origin: .connection(id: connection.id, toolName: "tool"))
    return try #require(WidgetMapper.widget(
        call: ToolCall(id: "1", name: "x_tool", arguments: arguments), tool: tool, result: ToolResult(callID: "1", content: [.text(json)]),
        connection: connection, now: now, timeZone: TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
    ))
}

extension WidgetModel {
    fileprivate var rows: [Row] {
        switch content {
        case .list(let rows), .thread(let rows): rows
        default: []
        }
    }
    fileprivate var events: [CalendarEvent] { if case .events(let events) = content { events } else { [] } }
    fileprivate var markdown: String? { if case .document(let markdown) = content { markdown } else { nil } }
    fileprivate var media: [Media] { if case .media(let media) = content { media } else { [] } }
    fileprivate var issues: [Issue] { rows.compactMap { if case .issue(let issue)? = $0.detail { issue } else { nil } } }
    fileprivate var messages: [Message] { rows.compactMap { if case .message(let message)? = $0.detail { message } else { nil } } }
    fileprivate var mails: [Mail] { rows.compactMap { if case .mail(let mail)? = $0.detail { mail } else { nil } } }
    fileprivate var pages: [Page] { rows.compactMap { if case .page(let page)? = $0.detail { page } else { nil } } }
    fileprivate var isTable: Bool { if case .table = content { true } else { false } }
}

@Suite struct IssueWidgetTests {
    @Test func linearIssues() throws {
        let found = try made("linear", #"""
            {"issues":[
              {"id":"NOC-151","title":"Notch hides under the menu","priority":{"value":1,"name":"Urgent"},"status":"Todo","statusType":"unstarted","labels":["bug"],"assignee":"Theo Brandt","project":"Beta","dueDate":"2026-01-23","url":"https://linear.app/acme/issue/NOC-151"},
              {"id":"NOC-148","title":"Smooth resize","priority":{"value":3,"name":"Medium"},"status":"In Review","statusType":"started","labels":["design","motion"],"assignee":"Marina Alves","project":"Beta"},
              {"id":"NOC-120","title":"Old idea","priority":{"value":0,"name":"None"},"status":"Someday","statusType":"backlog","project":"Beta"},
              {"id":"NOC-90","title":"No longer","priority":{"value":4,"name":"Low"},"status":"Canceled","statusType":"canceled","assignee":null,"project":"Beta"}
            ]}
            """#)
        #expect(found.issues.map(\.state) == [.todo, .review, .backlog, .cancelled])
        #expect(found.issues.map(\.key) == ["NOC-151", "NOC-148", "NOC-120", "NOC-90"] && found.issues.map(\.priority) == [1, 3, 0, 4])
        #expect(found.issues[1].labels.map(\.name) == ["design", "motion"] && found.issues[1].assignees == ["Marina Alves"])
        #expect(found.issues[0].due != nil && found.place == "Beta")
    }

    @Test func pullRequests() throws {
        let found = try made("github", #"""
            [{"number":88,"title":"Agenda on a line","state":"OPEN","isDraft":false,"url":"https://github.com/acme/app/pull/88","reviewDecision":"APPROVED","assignees":[],"author":{"login":"theo"},
              "statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"},{"status":"COMPLETED","conclusion":"FAILURE"}],"labels":[{"name":"ui","color":"d73a4a"}]},
             {"number":87,"title":"Wait","state":"open","draft":true,"html_url":"https://github.com/acme/app/pull/87","head":{"ref":"x"},"statusCheckRollup":{"state":"PENDING"}},
             {"number":80,"title":"In","state":"closed","merged_at":"2026-01-20T10:00:00Z","html_url":"https://github.com/acme/app/pull/80","requested_reviewers":[{"login":"ana"}]},
             {"number":79,"title":"Out","state":"closed","html_url":"https://github.com/acme/app/pull/79"}]
            """#)
        #expect(found.issues.map(\.state) == [.open, .draft, .merged, .cancelled] && found.issues.allSatisfy(\.isPullRequest))
        #expect(found.issues.map(\.checks) == [.failed, .running, nil, nil] && found.issues.map(\.review) == [.approved, nil, .waiting, nil])
        #expect(found.issues[0].labels == [.init("ui", colorHex: "#D73A4A")] && found.place == "acme/app")
        #expect(found.rows[0].url?.path == "/acme/app/pull/88")
    }

    @Test func issuesThatAreOnlyOpenOrClosed() throws {
        let found = try made("github", #"{"items":[{"number":1,"title":"A","state":"open"},{"number":2,"title":"B","state":"closed"},{"number":3,"title":"C","state":"closed","state_reason":"not_planned"}]}"#)
        #expect(found.issues.map(\.state) == [.open, .done, .cancelled] && !found.issues.contains(where: \.isPullRequest))
        #expect(found.issues.map(\.key) == ["#1", "#2", "#3"])
    }

    @Test func jiraKeepsItsFieldsBelow() throws {
        let found = try made(nil, #"""
            {"issues":[{"id":"10001","key":"WEB-31","self":"https://acme.atlassian.net/rest/api/3/issue/10001","fields":{"summary":"Slow login","status":{"name":"In Progress","statusCategory":{"key":"indeterminate","colorName":"yellow"}},"priority":{"name":"High"},"assignee":{"displayName":"Ana Souza"},"labels":["auth"],"duedate":"2026-01-30","project":{"key":"WEB","name":"Site"}}},
            {"id":"10002","key":"WEB-32","fields":{"summary":"Copy","status":{"name":"Shipped to all","statusCategory":{"key":"done"}},"priority":{"name":"Lowest"},"assignee":null}}]}
            """#, name: "Jira")
        #expect(found.rows.map(\.title) == ["Slow login", "Copy"] && found.issues.map(\.state) == [.started, .done])
        #expect(found.issues[0].priority == 2 && found.issues[0].assignees == ["Ana Souza"] && found.issues[0].project == "Site")
        #expect(found.issues[1].stateName == "Shipped to all" && found.place == "")
    }

    @Test func anyListOfWork() throws {
        let tasks = try made(nil, ##"[{"name":"Call the bank","status":{"status":"to do","color":"#d3d3d3","type":"open"},"assignees":[{"username":"Ana"}],"priority":{"priority":"urgent"},"due_date":"1769180400000"},{"name":"Pay","status":"done","assignees":[]}]"##)
        #expect(tasks.issues.map(\.state) == [.todo, .done] && tasks.issues[0].assignees == ["Ana"] && tasks.issues[0].priority == 1)
        #expect(tasks.issues[0].due == Date(timeIntervalSince1970: 1_769_180_400))
        // A state alone is not work: a server can be "active" too.
        let servers = try made(nil, #"[{"name":"api-1","status":"active","region":"gru"},{"name":"api-2","status":"done","region":"gru"}]"#)
        #expect(servers.issues.isEmpty && servers.rows.map(\.title) == ["api-1", "api-2"])
        let one = try made(nil, #"{"title":"Call the bank","status":"In progress","assignee":"Ana","description":"Ask about **fees**"}"#)
        #expect(one.markdown == "Ask about **fees**" && one.about?.title == "Call the bank")
    }

    /// Asana says when, and leaves it empty until then.
    @Test func theDayItWasDoneIsAState() throws {
        let tasks = try made(nil, #"[{"name":"Pay","completedAt":"2026-01-20T10:00:00Z","assignee":"Ana","dueDate":"2026-01-21"},{"name":"Call","completedAt":null,"assignee":"Ana","dueDate":"2026-01-23"}]"#)
        #expect(tasks.issues.map(\.state) == [.done, .todo])
    }

    @Test func stateNames() {
        let states: [String: WidgetModel.Issue.State?] = ["In Progress": .started, "in_review": .review, "Concluído": .done, "To Do": .todo, "Won't fix": .cancelled, "Esperando cliente": nil, "": nil]
        for (name, state) in states { #expect(WidgetModel.Issue.State(naming: name) == state, "\(name)") }
    }
}

@Suite struct TalkWidgetTests {
    @Test func slackMessages() throws {
        let found = try made("slack", #"""
            {"messages":[
             {"user_name":"Theo Brandt","text":"Done :tada: see <https://a.test/x|the plan>","ts":"1769088780.000100","reactions":[{"name":"thumbsup","count":3},{"name":"acme-party","users":["U1","U2"]}],"reply_count":4,"channel_name":"launch"},
             {"user_name":"Marina Alves","text":"<@U1|theo> how is it?","ts":"1769088660.000200","channel_name":"launch"}]}
            """#)
        // The oldest first, whichever way they came.
        #expect(found.rows.map(\.title) == ["Marina Alves", "Theo Brandt"] && found.place == "#launch")
        #expect(found.rows[1].subtitle == "Done 🎉 see the plan" && found.rows[0].subtitle == "@theo how is it?")
        #expect(found.messages[1].reactions == [.init("👍", 3), .init(":acme-party:", 2)] && found.messages[1].replies == 4)
        #expect(found.rows[1].date == Date(timeIntervalSince1970: 1_769_088_780.0001))
    }

    @Test func slackTextKnowsWhoWrote() throws {
        let text = "Channel: #launch (ID: C0123456)\\nFrom: Theo Brandt <@U0999999>\\nTime: 2026-01-22 10:33:00\\nReactions: eyes (2), :tada: (1)\\nThread: 3 replies\\nText:\\nLooks fine\\n---\\nChannel: #launch\\nFrom: Marina Alves <@U0123456>\\nTime: 2026-01-22 10:40:00\\nText:\\n<@U0999999> thanks"
        let found = try made("slack", #"{"results":"\#(text)"}"#)
        #expect(found.rows.map(\.subtitle) == ["Looks fine", "@Theo thanks"])
        #expect(found.messages[0] == .init(channel: "#launch", reactions: [.init("👀", 2), .init("🎉", 1)], replies: 3))
    }

    @Test func aLongConversationKeepsItsEnd() throws {
        let count = WidgetContext.rowLimit + 10
        let said = (0..<count).map { #"{"user_name":"Ana","text":"\#($0)","ts":"\#(1_769_088_000 + $0).000100"}"# }
        for items in [said, said.reversed()] {
            let found = try made("slack", #"{"messages":[\#(items.joined(separator: ","))]}"#)
            #expect(found.rows.first?.subtitle == "10" && found.rows.last?.subtitle == "\(count - 1)")
        }
        let mails = (0..<count).map { #"{"id":"\#($0)","subject":"Plan","sender":"ana@a.test","plaintextBody":"\#($0)"}"# }
        #expect(try made("gmail", #"{"messages":[\#(mails.joined(separator: ","))]}"#).rows.last?.subtitle == "\(count - 1)")
    }

    @Test func messagesOfAnyChat() throws {
        let found = try made(nil, #"[{"id":"1","author":{"username":"ana"},"content":"hi","timestamp":"2026-01-22T12:00:00Z"},{"id":"2","author":{"username":"theo"},"content":"hello","timestamp":"2026-01-22T12:01:00Z"}]"#)
        #expect(found.messages.count == 2 && found.rows.map(\.title) == ["ana", "theo"])
        // Articles have an author and a text too.
        let articles = try made(nil, #"[{"title":"One","author":"ana","content":"x","date":"2026-01-22"},{"title":"Two","author":"theo","content":"y","date":"2026-01-22"}]"#)
        #expect(articles.messages.isEmpty && articles.rows.map(\.title) == ["One", "Two"])
    }

    @Test func gmail() throws {
        let found = try made("gmail", #"""
            {"threads":[{"id":"t1","messages":[{"id":"m1","subject":"Contract","sender":"Marina Alves <marina@example.com>","snippet":"Here &amp; now","date":"2026-01-22T09:00:00Z","labelIds":["INBOX","UNREAD"],"attachments":[{"filename":"contract.pdf","mimeType":"application/pdf"}]}]},
             {"id":"t2","messages":[{"id":"m3","sender":"news@example.com","date":"2025-12-01","snippet":"News"}]}]}
            """#)
        #expect(found.mails.map(\.isUnread) == [true, false] && found.mails[0].attachments == ["contract.pdf"])
        #expect(found.mails[0].text == "Here & now" && found.mails.map(\.sender) == ["Marina Alves", "news@example.com"])
        let one = try made("gmail", ##"{"id":"m1","subject":"Hi","sender":"Ana <ana@a.test>","toRecipients":["Theo <theo@a.test>","x@a.test"],"plaintextBody":"# not a title\nbye"}"##)
        #expect(one.markdown == "# not a title\nbye" && one.about?.title == "Hi")
        guard case .mail(let mail)? = one.about?.detail else { return #expect(Bool(false)) }
        #expect(mail.sender == "Ana" && mail.recipients == ["Theo", "x@a.test"])
    }

    @Test func mailOfAnyService() throws {
        let found = try made(nil, #"{"value":[{"id":"1","subject":"Invoice","from":{"emailAddress":{"name":"Ana","address":"ana@a.test"}},"bodyPreview":"See it","isRead":false,"receivedDateTime":"2026-01-22T12:00:00Z","webLink":"https://outlook.test/1"}]}"#)
        #expect(found.mails == [.init(sender: "Ana", text: "See it", isUnread: true)] && found.rows[0].title == "Invoice")
    }
}

@Suite struct AgendaWidgetTests {
    @Test func googleEvents() throws {
        let found = try made("google-calendar", #"""
            {"events":[
             {"id":"a","summary":"Review","colorId":"7","start":{"dateTime":"2026-01-22T15:30:00-03:00","timeZone":"America/Sao_Paulo"},"end":{"dateTime":"2026-01-22T16:30:00-03:00"},"location":"Sala 3, 2º andar","htmlLink":"https://calendar.google.com/a","attendees":[{"email":"me@a.test","self":true},{"displayName":"Ana","email":"ana@a.test"},{"email":"room3@a.test","displayName":"Room 3","resource":true}]},
             {"id":"b","summary":"Gone","status":"cancelled","start":{"dateTime":"2026-01-22T17:00:00-03:00"},"end":{"dateTime":"2026-01-22T18:00:00-03:00"}}]}
            """#)
        #expect(found.events.map(\.id) == ["a"])
        #expect(found.events[0].attendees == ["Ana"] && found.events[0].location == "Sala 3, 2º andar" && found.events[0].colorHex == "#039BE5")
        #expect(found.events[0].url?.host == "calendar.google.com" && found.events[0].joinURL == nil)
    }

    @Test func startAndEndMakeAnEvent() throws {
        let found = try made(nil, #"{"value":[{"subject":"Sync","start":{"dateTime":"2026-01-22T15:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-01-22T15:30:00.0000000","timeZone":"UTC"},"onlineMeeting":{"joinUrl":"https://teams.microsoft.com/l/1"},"location":{"displayName":"Teams"}}]}"#)
        #expect(found.events[0].start == Date(timeIntervalSince1970: 1_769_094_000) && found.events[0].joinURL?.host == "teams.microsoft.com")
        // Projects start and end too, but not on the same days.
        let projects = try made(nil, #"[{"name":"Beta","start":"2026-01-01","end":"2026-03-01"},{"name":"Site","start":"2026-02-01","end":"2026-06-01"}]"#)
        #expect(projects.events.isEmpty && projects.rows.count == 2)
    }

    @Test func freeTimes() throws {
        let found = try made(nil, #"{"freeSlots":[{"start":"2026-01-23T16:00:00Z","end":"2026-01-23T17:00:00Z"},{"start":"2026-01-22T18:00:00Z","end":"2026-01-22T19:30:00Z"},{"start":"2026-01-22","end":"2026-01-23"}]}"#)
        #expect(found.freeTimes?.map(\.duration) == [5400, 3600] && found.events.isEmpty)
    }
}

@Suite struct PageWidgetTests {
    @Test func notion() throws {
        let list = try made("notion", #"{"results":[{"id":"1","title":"🚀 Launch","type":"page","path":"Product › Beta","timestamp":"2026-01-21T12:00:00Z"},{"id":"2","title":"Tasks","icon":{"type":"emoji","emoji":"✅"},"type":"database"},{"id":"3","title":"Hi","type":"slack-message"}]}"#)
        #expect(list.rows.map(\.title) == ["Launch", "Tasks", "Hi"])
        #expect(list.pages == [.init(emoji: "🚀", place: "Product › Beta"), .init(kind: .database, emoji: "✅")] && list.rows[0].date != nil)
        let page = try made("notion", #"{"title":"Launch plan","url":"https://www.notion.so/p1","text":"<page url=\"https://www.notion.so/p1\" icon=\"🚀\">\n<ancestor-path>\n<parent-page title=\"Beta\"/>\n<ancestor-2-page title=\"Product\"/>\n</ancestor-path>\n<content>\nHello\n</content>\n</page>"}"#)
        #expect(page.about?.detail == .page(.init(emoji: "🚀", place: "Product › Beta")) && page.markdown == "Hello")
    }

    @Test func rowsOfADatabase() throws {
        let work = try made("notion", #"{"results":[{"Name":"Site","Status":"In progress","Assignee":["Ana"],"url":"https://www.notion.so/1"},{"Name":"Blog","Status":"Done","Assignee":["Theo"],"url":"https://www.notion.so/2"}]}"#)
        #expect(work.issues.map(\.state) == [.started, .done])
        let table = try made("notion", #"{"results":[{"Name":"Site","City":"Recife","Plan":"Pro"},{"Name":"Blog","City":"Natal","Plan":"Free"}]}"#)
        #expect(table.isTable)
    }

    @Test func files() throws {
        let list = try made("google-drive", #"{"files":[{"title":"Budget","mimeType":"application/vnd.google-apps.spreadsheet"},{"title":"deck.pdf","mimeType":"application/pdf"},{"title":"Pictures","mimeType":"application/vnd.google-apps.folder"},{"title":"notes.md"}]}"#)
        #expect(list.pages.map(\.kind) == [.sheet, .pdf, .folder, .page])
    }

    @Test func obsidian() throws {
        let list = try made("obsidian", #"{"files":["Projects/Nocthly/🚀 Launch.md","Daily/2026-01-22.md","Projects/"]}"#)
        #expect(list.rows.map(\.title) == ["Launch", "2026-01-22", "Projects"])
        #expect(list.pages.map(\.place) == ["Projects › Nocthly", "Daily", nil] && list.pages[2].kind == .folder)
        let note = try made("obsidian", #"{"path":"Daily/Today.md","content":"---\ntags: [a]\n---\n# Today\nRun"}"#)
        #expect(note.about?.title == "Today" && note.markdown == "# Today\nRun")
        let text = try made("obsidian", "# Today\nRun", arguments: ["filepath": "Daily/Today.md"])
        #expect(text.about?.title == "Today" && text.markdown == "# Today\nRun")
    }

    @Test func codeIsNotATag() throws {
        let page = try made("linear", #"{"identifier":"A-1","title":"Types","status":"Todo","description":"<b>Use</b> `Array<String>` <br/>and `<div>`, not <span>it</span>"}"#)
        #expect(page.markdown == "Use `Array<String>` and `<div>`, not it")
    }

    @Test func meetingsAreCounted() {
        let notes = """
            ### Decisões
            - Lançar na quinta
              - Só no Brasil
            - Preço fica
            ### Próximos passos
            1. Ana escreve o roteiro
            * Theo testa
            ### Ideias
            - Vídeo
            - [ ] Comprar microfone
            """
        let count = MeetingMapper.count(notes)
        #expect(count.decisions == 2 && count.tasks == 3)
        #expect(MeetingMapper.count("Just talk\n- a\n- b").tasks == nil)
        #expect(MeetingMapper.names(in: "Marina Alves (note creator) from Acme <m@acme.com>,\nTheo Brandt") == ["Marina Alves", "Theo Brandt"])
    }
}

@Suite struct NumberWidgetTests {
    @Test func numbersOverDatesMakeALine() throws {
        let found = try made(nil, #"{"rows":[{"day":"2026-01-22","signups":"30"},{"day":"2026-01-20","signups":"12"},{"day":"2026-01-21","signups":"18"}]}"#)
        #expect(found.figure?.style == .line && found.figure?.points.map(\.value) == [12, 18, 30] && found.figure?.label == "Signups")
        guard case .table(_, let rows) = found.content else { return #expect(Bool(false)) }
        #expect(rows.map { $0[1] } == ["12", "18", "30"])
    }

    @Test func numbersOverNamesMakeBars() throws {
        let found = try made(nil, #"[{"country":"Brasil","total_brl":1200.5},{"country":"Chile","total_brl":300},{"country":"Peru","total_brl":80}]"#)
        #expect(found.figure?.style == .bars && found.figure?.prefix == "R$ " && found.figure?.points.map(\.label) == ["Brasil", "Chile", "Peru"])
        #expect(try made(nil, #"[{"name":"A","forks":1,"stars":3},{"name":"B","forks":2,"stars":9},{"name":"C","forks":0,"stars":1}]"#).isTable)
        // Two bars say less than two rows, and a phone is not a quantity.
        #expect(try made(nil, #"[{"country":"Brasil","total":12},{"country":"Chile","total":3}]"#).figure == nil)
        #expect(try made(nil, #"[{"name":"A","phone":"+55 11"},{"name":"B","phone":"+55 12"},{"name":"C","phone":"+55 13"}]"#).figure == nil)
    }

    @Test func oneNumber() throws {
        let revenue = try made(nil, #"{"metric":"Receita","value":48200,"previous":43000,"currency":"BRL","series":[{"date":"2026-01-20","value":43000},{"date":"2026-01-21","value":48200}]}"#)
        #expect(revenue.figure == .init(style: .number, label: "Receita", value: 48_200, change: 5200, prefix: "R$ ", points: revenue.figure?.points ?? []))
        #expect(revenue.figure?.points.map(\.value) == [43_000, 48_200])
        let share = try made(nil, #"{"label":"Conversion","value":4.2,"unit":"%","changePercent":-8}"#)
        #expect(share.figure?.suffix == "%" && share.figure?.change == -8 && share.figure?.isRelative == true)
        // More is known than a number could show.
        #expect(try made(nil, #"{"name":"Mac","value":3,"color":"blue","seller":"Ana"}"#).figure == nil)
    }
}

@Suite struct MediaWidgetTests {
    @Test func whatIsBeingMade() throws {
        let found = try made("higgsfield", #"""
            {"items":[
             {"id":"a","type":"video","status":"in_progress","progress":42,"params":{"prompt":"a slow pan","aspect_ratio":"16:9"}},
             {"id":"b","type":"video","status":"failed","params":{"prompt":"x"}},
             {"id":"c","type":"video","status":"completed","results":{"rawUrl":"https://cdn.higgsfield.ai/c.mp4","minUrl":"https://cdn.higgsfield.ai/c.webp"},"params":{"prompt":"y","duration":8,"width":720,"height":1280}}]}
            """#)
        #expect(found.media.map(\.state) == [.making(progress: 0.42), .failed, nil])
        #expect(found.media[0].aspect == 16.0 / 9 && found.media[0].caption == "a slow pan")
        #expect(found.media[2].duration == 8 && found.media[2].aspect == 0.5625)
    }
}
