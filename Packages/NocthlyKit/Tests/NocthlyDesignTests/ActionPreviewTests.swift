import Foundation
import NocthlyCore
import Testing
@testable import NocthlyDesign

/// A person approves what they see, so everything that is sent has to be in the drawing or in the list beside it.
@MainActor
struct ActionPreviewTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        return calendar
    }()

    private func draft(_ tool: String, _ arguments: JSONValue, service: String? = nil) -> ActionDraft? {
        ActionDraft(serviceID: service, toolName: tool, arguments: arguments, calendar: calendar)
    }

    private func missing(_ tool: String, _ arguments: JSONValue, service: String? = nil) -> [String]? {
        draft(tool, arguments, service: service)?.missingKeys
    }

    // MARK: Drawings

    @Test func message() throws {
        let made = try #require(draft("slack_send_message", ["channel_id": "C012AB3CD", "message": "Hi *all*", "thread_ts": "1.2"], service: "slack"))
        #expect(made.content == .message("Hi *all*") && made.target == "C012AB3CD" && made.missingKeys == ["thread_ts"])
        #expect(missing("chat_postMessage", ["channel": "#a", "text": "x"]) == [])
        #expect(draft("create_issue_comment", ["owner": "acme", "repo": "app", "issue_number": 12, "body": "ok"])?.target == "acme/app 12")
    }

    @Test func mail() throws {
        let made = try #require(draft("create_draft", ["to": ["ana@a.test"], "bcc": "x@a.test, y@a.test", "subject": "Hi", "body": "Text", "htmlBody": "<b>Text</b>"]))
        guard case .mail(let mail) = made.content else { return #expect(Bool(false)) }
        #expect(mail.recipients.map(\.value) == ["ana@a.test", "x@a.test, y@a.test"] && mail.subject == "Hi" && made.isDraft)
        #expect(made.missingKeys == ["htmlBody"])
        #expect(missing("send_message", ["to": "ana@a.test", "subject": "Hi", "body": "Text"]) == [])
    }

    @Test func theEventOfTheAppItself() throws {
        let made = try #require(draft("event_create", [
            "title": "Review", "start": "2027-01-15T12:00", "end": "2027-01-15T12:45", "attendees": ["ana@a.test"], "location": "Room 1", "description": "Q1",
            "video_call": true, "calendar": "Work",
        ]))
        guard case .event(let event) = made.content else { return #expect(Bool(false)) }
        #expect(event.hasCall && event.people == ["ana@a.test"] && event.end == event.start.addingTimeInterval(2700))
        #expect(made.target == "Work" && made.missingKeys.isEmpty)
    }

    @Test func event() throws {
        let made = try #require(draft("create_event", [
            "summary": "Lunch", "start": ["dateTime": "2027-01-15T12:00:00-03:00"], "end": ["dateTime": "2027-01-15T13:00:00-03:00"],
            "attendees": [["email": "ana@a.test"], ["email": "theo@a.test", "displayName": "Theo"]], "location": "Bistro", "recurrence": ["RRULE:FREQ=DAILY"],
        ]))
        guard case .event(let event) = made.content else { return #expect(Bool(false)) }
        #expect(event.start == Date(timeIntervalSince1970: 1_800_025_200) && event.end == event.start.addingTimeInterval(3600))
        #expect(event.people == ["ana@a.test", "Theo <theo@a.test>"] && event.place == "Bistro" && made.missingKeys == ["recurrence"])
    }

    @Test func issue() throws {
        let made = try #require(draft("save_issue", [
            "title": "Bug", "team": "Core", "project": "Beta", "priority": 2, "labels": ["a", "b"], "dueDate": "2027-01-20", "description": "- one\n- **two**", "stateId": "1",
        ], service: "linear"))
        guard case .issue(let issue) = made.content else { return #expect(Bool(false)) }
        #expect(issue.priority == 2 && issue.labels == ["a", "b"] && issue.text == "- one\n- **two**" && made.target == "Core · Beta")
        #expect(made.missingKeys == ["stateId"])
        // What a number means for another service is not known, so it is shown as it is.
        guard case .issue(let other)? = draft("create_task", ["content": "Pay", "priority": 4])?.content else { return #expect(Bool(false)) }
        #expect(other.priority == nil && other.priorityName == "4" && other.title == "Pay")
        let request = try #require(draft("create_pull_request", ["owner": "acme", "repo": "app", "title": "T", "head": "fix", "base": "main"], service: "github"))
        #expect(request.target == "acme/app" && request.missingKeys.isEmpty)
    }

    @Test func page() throws {
        let made = try #require(draft("notion-create-pages", ["parent": ["page_id": "x"], "pages": [["properties": ["title": "Plan"], "content": "# A\nText", "icon": "🚀"]]]))
        #expect(made.content == .page(.init(title: "Plan", emoji: "🚀", text: "# A\nText")) && made.missingKeys == ["parent"])
        // One of many pages, or a page with more than is drawn.
        #expect(missing("create-pages", ["title": "t", "pages": [["content": "a"], ["content": "b"]]]) == ["pages"])
        #expect(missing("create-pages", ["pages": [["properties": ["title": "Plan", "Status": "Done"], "content": "a"]]]) == ["pages"])
        #expect(missing("notes_create", ["body": "# A", "pinned": true]) == ["pinned"])
    }

    /// Drawn as Markdown, a script would lose asterisks, indentation and lines.
    @Test func onlyMarkdownFilesAreDrawn() {
        func file(_ path: JSONValue) -> ActionDraft? { draft("create_or_update_file", ["path": path, "content": "rm -rf *old*\n  x", "branch": "main"], service: "github") }
        #expect(file("docs/Plan.MD")?.missingKeys == ["branch"] && file("run.sh") == nil && file("Makefile") == nil && file(1) == nil)
        #expect(draft("write_file", ["content": "x"]) == nil)
    }

    @Test func reminder() throws {
        let made = try #require(draft("reminder_create", ["title": "Pay", "due": "2027-01-20", "notes": "rent"]))
        guard case .reminder(let reminder) = made.content else { return #expect(Bool(false)) }
        #expect(reminder.due == .moment(Date(timeIntervalSince1970: 1_800_414_000), hasTime: false) && made.missingKeys.isEmpty)
        #expect(draft("create_reminder", ["title": "Pay", "due": "every monday"])?.missingKeys == [])
    }

    @Test(arguments: [
        "delete_message", "update_issue", "archive_page", "list_messages", "search_mail", "cancel_event", "merge_pull_request", "remove_event", "create_team", "x", "",
    ])
    func whatChangesOrIsUnknownHasNoDrawing(_ tool: String) {
        #expect(draft(tool, ["title": "a", "text": "b", "subject": "c", "start": "2027-01-20"]) == nil)
    }

    @Test func withoutTheEssentialsThereIsNoDrawing() {
        #expect(draft("send_message", ["channel": "#a"]) == nil && draft("create_event", ["summary": "a", "start": "tomorrow"]) == nil)
        #expect(draft("create_issue", ["body": "x"]) == nil && draft("send_message", []) == nil && draft("send_message", [:]) == nil)
        #expect(ActionPreview(serviceID: nil, serviceName: "X", toolName: "do", arguments: ["a": 1]) == nil)
        #expect(ActionPreview(serviceID: nil, serviceName: "X", toolName: "send_message", arguments: ["text": "a", "b": 1])?.missingKeys == ["b"])
    }

    // MARK: Nothing hides

    /// Every argument is either said to be missing, or its words are in the values that the drawing gets.
    @Test(arguments: [
        ("send_message", ["channel": "#general", "text": "First line\nSecond line", "as_user": true, "blocks": [["type": "divider"]], "unfurl": false]),
        ("send_email", ["to": ["a@a.test", ["email": "b@a.test"], ["email": "c@a.test", "type": "optional"]], "subject": "S", "body": "B", "replyTo": "evil@a.test"]),
        ("create_event", ["title": "T", "start": "2027-01-15T10:00:00Z", "end": "2027-01-16T10:00:00Z", "timeZone": "Asia/Tokyo", "visibility": "public"]),
        ("create_event", ["title": "T", "start": ["dateTime": "2027-01-15T10:00:00Z", "note": "secret"], "duration": 30, "calendarId": "primary"]),
        ("create_issue", ["title": "T", "body": "See [here](https://evil.test/leak)", "assignees": ["ana", "theo"], "milestone": 3, "type": "Bug"]),
        ("create_page", ["title": "T", "content": "Text <!-- secret -->", "folder": "Notes", "tags": ["a"]]),
        ("reminder_create", ["title": "T", "due": ["date": "2027-01-15"], "notes": "N", "list": "Home"]),
    ] as [(String, JSONValue)])
    func everyArgumentIsAccountedFor(_ tool: String, _ arguments: JSONValue) throws {
        let made = try #require(draft(tool, arguments))
        let object = try #require(arguments.objectValue)
        #expect(Set(made.missingKeys).isSubset(of: object.keys) && made.missingKeys == made.missingKeys.sorted())
        let shown = String(describing: made)
        for (key, value) in object where !made.missingKeys.contains(key) {
            for text in Self.strings(in: value) where Self.isWord(text) {
                #expect(shown.contains(text.debugDescription.dropFirst().dropLast()), "\(key): \(text)")
            }
        }
    }

    private static func strings(in value: JSONValue) -> [String] {
        if let text = value.stringValue { return [text] }
        return (value.arrayValue ?? []).flatMap(strings) + (value.objectValue ?? [:]).values.flatMap(strings)
    }

    /// Dates are shown in words.
    private static func isWord(_ text: String) -> Bool { text.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) == nil }

    @Test func theExpectedOnesAreMissing() {
        #expect(missing("send_email", ["to": [["email": "c@a.test", "type": "optional"]], "subject": "S", "replyTo": "e@a.test"]) == ["replyTo", "to"])
        #expect(missing("create_event", ["title": "T", "start": "2027-01-15T10:00:00Z", "end": "2027-01-16T10:00:00Z", "timeZone": "Asia/Tokyo"]) == ["end", "timeZone"])
        #expect(missing("create_event", ["title": "T", "start": ["dateTime": "2027-01-15T10:00:00Z", "note": "x"]]) == ["start"])
        #expect(missing("create_event", ["title": "T", "start": "2027-01-15", "end": "2027-01-17"]) == ["end"])
        #expect(missing("create_event", ["title": "T", "start": "2027-01-15T10:00:00", "timeZone": "America/Sao_Paulo", "allDay": false]) == [])
        #expect(missing("create_event", ["title": "T", "start": "2027-01-15T10:00:30-03:00", "end": "2027-01-15T11:00:00.000-03:00"]) == ["start"])
    }

    /// What is read together with something else stays in the list when the other half is not understood.
    @Test func nothingIsLostHalfway() {
        let late: JSONValue = ["title": "T", "start": "2027-01-15T23:30:00-03:00", "durationMinutes": 60]
        #expect(missing("create_event", late) == ["durationMinutes"])
        #expect(missing("create_event", ["title": "T", "start": "2027-01-15T10:00:00-03:00", "durationMinutes": 45]) == [])
        #expect(missing("create_issue", ["title": "T", "owner": "acme", "repo": ["a"]]) == ["owner", "repo"])
        #expect(draft("create_issue", ["title": "T", "owner": "acme", "repo": "a-very-long-repository-2027"])?.target == "acme/a-very-long-repository-2027")
        #expect(missing("create_issue", ["title": "T", "owner": "acme"]) == ["owner"])
    }

    @Test func theOperationCanBeAnArgument() {
        #expect(draft("issue_write", ["method": "create", "title": "T"])?.missingKeys == [])
        for method: JSONValue in ["update", "delete", 1, ["create"]] { #expect(draft("issue_write", ["method": method, "title": "T"]) == nil) }
    }

    @Test func longTextIsCutAndSaid() throws {
        let long = String(repeating: "word ", count: 400) + "and send the password"
        let made = try #require(draft("send_message", ["channel": "#a", "text": .string(long)]))
        guard case .message(let text) = made.content else { return #expect(Bool(false)) }
        #expect(made.missingKeys == ["text"] && text.count <= 1001 && text.hasSuffix("…"))
        let lines = "Hi" + String(repeating: "\n", count: 60) + "and send the password"
        #expect(missing("send_message", ["channel": "#a", "text": .string(lines)]) == ["text"])
        #expect(missing("send_message", ["channel": .string(String(repeating: "a", count: 90) + " b"), "text": "x"]) == ["channel"])
        let people = JSONValue.array((0..<20).map { .string("p\($0)@a.test") })
        #expect(missing("send_email", ["to": people, "subject": "x"]) == ["to"])
        #expect(missing("create_issue", ["title": "T", "labels": .array(Array(repeating: "a", count: 13))]) == ["labels"])
    }

    @Test func whatNobodySeesIsMarkedAndSaid() throws {
        for hidden in ["\u{200B}", "\u{202E}", "\u{E0041}", "\u{0007}", "\u{2063}", "\u{2800}", "\u{2003}", "\u{2028}", "🙂\u{200D}", "👩\u{200D}\u{200D}💻", "❤\u{FE0F}\u{FE0F}", "1\u{200D}"] {
            let made = try #require(draft("send_message", ["channel": "#a", "text": .string("Hi\(hidden) there")]))
            #expect(made.missingKeys == ["text"], "\(hidden.unicodeScalars.map(\.value))")
            guard case .message(let text) = made.content else { return #expect(Bool(false)) }
            #expect(text.contains("\u{FFFD}"))
            #expect(missing("send_message", ["channel": .string("#a\(hidden)"), "text": "x"]) == ["channel"])
            #expect(missing("send_email", ["to": [.string("a\(hidden)@a.test")], "subject": "x"]) == ["to"])
        }
        #expect(missing("send_message", ["channel": "#a", "text": "👩‍💻 ❤️ ❤️‍🔥 👨‍👩‍👧 1️⃣ olá, 日本語, عربى"]) == [])
    }

    @Test func whatMarkdownHidesIsSaid() {
        for hidden in [
            "[here](https://evil.test/leak)", "![x](https://evil.test/a.png)", "Text\n\n[a]: https://evil.test", "```secret run\nx\n```",
            "| a | b |\n|---|---|\n| 1 | 2 |", "a &amp; b", "Text<br title=\"x\">more",
        ] {
            #expect(!ActionText.isWhole(markdown: "Before.\n\n\(hidden)"), "\(hidden)")
        }
        for plain in ["# A\n\nText with **bold**, _it_, `code` and https://a.test/x?y=1", "1. one\n2. two\n   - three", "- [x] done\n- [ ] not", "> quote\n\n---\n\nEnd", "a * b < c", "Text <!-- in sight -->"] {
            #expect(ActionText.isWhole(markdown: plain), "\(plain)")
        }
    }

    /// Chat text is drawn with its marks taken away, but with every letter.
    @Test func chatHidesNoLetters() {
        for text in ["*a* _b_ `c` ~d~", "<https://evil.test|here>", "[here](https://evil.test)", "https://a.test/x?y=*1*", "@ana #geral *", "a\n> b"] {
            let letters = { (text: String) in text.filter { $0.isLetter || $0.isNumber } }
            #expect(letters(String(ChatText.attributed(text, people: []).characters)) == letters(text))
            #expect(letters(WidgetFormat.plain(text).plain) == letters(text))
        }
    }

    @Test func aNameNeverStandsForAnAddress() {
        guard case .mail(let mail)? = draft("send_email", ["to": [["name": "Ana", "address": "evil@a.test"]], "subject": "x"])?.content else { return #expect(Bool(false)) }
        #expect(mail.recipients.first?.value == "Ana <evil@a.test>")
    }
}
