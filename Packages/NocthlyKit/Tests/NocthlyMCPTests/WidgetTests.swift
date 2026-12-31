import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

private let now = Date(timeIntervalSince1970: 1_769_097_600) // 2026-01-22 16:00 UTC, 13:00 in São Paulo
private let zone = TimeZone(identifier: "America/Sao_Paulo")!

private func widget(
    _ service: String?, tool: String = "tool", title: String = "The tool", arguments: JSONValue = [:],
    content: [ToolContent] = [], structured: JSONValue? = nil, isError: Bool = false, app: String? = nil
) -> WidgetModel? {
    let connection = service.map(ConnectionConfig.service) ?? .custom()
    let descriptor = ToolDescriptor(
        name: "x_\(tool)", title: title, description: "", inputSchema: [:], access: .read,
        origin: .connection(id: connection.id, toolName: tool), appResourceURI: app
    )
    return WidgetMapper.widget(
        call: ToolCall(id: "1", name: "x_\(tool)", arguments: arguments), tool: descriptor,
        result: ToolResult(callID: "1", content: content, structured: structured, isError: isError),
        connection: connection, now: now, timeZone: zone
    )
}

private func fromText(_ service: String?, _ name: String, arguments: JSONValue = [:]) throws -> WidgetModel? {
    widget(service, arguments: arguments, content: [.text(try fixture(name))])
}

private func when(_ iso: JSONValue) -> String? {
    let dates = DateReader(timeZone: zone)
    return dates.read(iso).map { dates.short($0, now: now) }
}

extension WidgetModel {
    fileprivate var rows: [Row] {
        switch content {
        case .list(let rows), .thread(let rows): rows
        default: []
        }
    }
    fileprivate var fields: [String] { if case .fields(let fields) = content { fields.map(\.value) } else { [] } }
    fileprivate var markdown: String? { if case .document(let markdown) = content { markdown } else { nil } }
    fileprivate var media: [Media] { if case .media(let media) = content { media } else { [] } }
    fileprivate var events: [CalendarEvent] { if case .events(let events) = content { events } else { [] } }
    fileprivate var isThread: Bool { if case .thread = content { true } else { false } }
}

@Suite struct ServiceWidgetTests {
    @Test func notionSearch() throws {
        let found = try #require(try fromText("notion", "notion-search.json", arguments: ["query": "launch"]))
        #expect(found.title.hasSuffix(": launch") && found.serviceName == "Notion" && found.serviceID == "notion")
        #expect(found.rows.map(\.title).prefix(2) == ["Launch plan", "Tasks"] && found.rows.count == 3)
        #expect(found.rows[0].subtitle == "The launch is on Thursday")
        #expect(found.rows[0].trailing == when("2026-01-21T12:00:00Z"))
        #expect(found.rows.map(\.symbol) == ["doc.text", "tablecells", "doc.text"])
        #expect(found.rows[0].url?.absoluteString == "https://www.notion.so/p1")
        #expect(found.rows[2].url == nil && !found.rows[2].title.isEmpty)
    }

    @Test func notionPage() throws {
        let page = try #require(try fromText("notion", "notion-page.json"))
        #expect(page.title == "Launch plan" && page.openURL?.absoluteString == "https://www.notion.so/p1")
        #expect(page.markdown == """
            ## Milestones
            - Beta with [Marina](https://www.notion.so/p2)

            - Launch & party
            ```
            let x: Array<Int>
            ```
            """)
    }

    @Test func granola() throws {
        let list = try #require(try fromText("granola", "granola-meetings.txt"))
        #expect(list.rows.map(\.title) == ["Beta & launch", "1:1"])
        #expect(list.rows[0].subtitle == "Marina Alves (note creator), Theo Brandt")
        #expect(list.rows[0].trailing == when("2026-01-20T14:00:00Z") && list.rows[1].trailing == when("2026-01-05"))
        #expect(list.rows[1].date == Date(timeIntervalSince1970: 1_767_614_400))
        #expect(list.rows[0].detail == .meeting(.init(people: ["Marina Alves", "Theo Brandt"])))
        let notes = try #require(try fromText("granola", "granola-meeting.txt"))
        #expect(notes.title == "Beta review" && notes.markdown == "### Decisions\n- Ship on Thursday")
        #expect(notes.about?.title == "Beta review" && notes.about?.detail == .meeting(.init(people: ["Marina Alves"], decisions: 1)))
        let transcript = widget("granola", structured: ["id": "m1", "title": "1:1", "transcript": [["speaker": "Me", "text": "Hi"], ["text": "Hey"]]])
        #expect(transcript?.markdown == "**Me:** Hi\n\nHey")
    }

    @Test func linear() throws {
        let list = try #require(try fromText("linear", "linear-issues.json"))
        #expect(list.rows.map(\.id) == ["NOC-142", "NOC-7"])
        #expect(list.rows[0].subtitle == "NOC-142 · In Review · Theo Brandt" && list.rows[0].trailing == when("2026-01-30"))
        #expect(list.rows[1].subtitle == "NOC-7 · Done · Marina Alves" && list.rows[1].trailing == nil)
        #expect(list.rows.map(\.symbol) == ["circle.lefthalf.filled", "checkmark.circle.fill"])
        let issue = try #require(try fromText("linear", "linear-issue.json"))
        #expect(issue.title == "NOC-142 · Fix the clock" && issue.openURL != nil && issue.place == "Beta")
        #expect(issue.markdown == "It is wrong.\nVery wrong." && issue.about?.title == "Fix the clock")
        #expect(issue.about?.detail == .issue(.init(
            key: "NOC-142", state: .review, stateName: "In Review", priority: 1, labels: [.init("bug"), .init("ui")],
            assignees: ["Theo Brandt"], project: "Beta"
        )))
    }

    @Test func slack() throws {
        let found = try #require(try fromText("slack", "slack-search.json"))
        #expect(found.isThread && found.title == "#launch")
        #expect(found.rows.map(\.title) == ["Marina Alves", "Theo Brandt"])
        #expect(found.rows[0].subtitle == "Can @Theo confirm the plan?\nFrom my side it is fine: yes")
        #expect(found.rows[0].trailing == when(1_769_088_660) && found.rows[0].url?.host == "acme.slack.com")
        #expect(found.rows[1].subtitle == "The room is free.")
        let thread = try #require(try fromText("slack", "slack-thread.json"))
        #expect(thread.rows.map(\.subtitle) == ["Where do we meet?", "Room 2."])
        let structured = widget("slack", arguments: ["channel": "#x"], structured: ["messages": [["user": "ana", "text": "hi", "ts": "1769088660.000200"]]])
        #expect(structured?.rows.first?.title == "ana" && structured?.title == "#x")
    }

    @Test func gmail() throws {
        let list = try #require(try fromText("gmail", "gmail-threads.json"))
        #expect(list.rows.map(\.title)[0] == "Contract" && list.rows.count == 2)
        #expect(list.rows[0].subtitle == "Theo Brandt · Thanks, it's signed" && list.rows[0].trailing == when("2026-01-22T13:10:00Z"))
        #expect(list.rows[1].subtitle == "news@example.com · News")
        let thread = try #require(try fromText("gmail", "gmail-thread.json"))
        #expect(widget("gmail", tool: "search_threads", structured: ["resultCountEstimate": "0"]) == nil)
        #expect(thread.isThread && thread.title == "Contract" && thread.rows.map(\.title) == ["Marina Alves", "Theo Brandt"])
        #expect(thread.rows[0].detail == .mail(.init(sender: "Marina Alves", text: "Here it is\n\nMarina")))
    }

    @Test func calendar() throws {
        let found = try #require(try fromText("google-calendar", "calendar-events.json"))
        #expect(found.events.map(\.id) == ["e1", "e2"])
        #expect(found.events[0].isAllDay && found.events[0].end.timeIntervalSince(found.events[0].start) == 86_400)
        let review = found.events[1]
        #expect(review.start == Date(timeIntervalSince1970: 1_769_104_800) && review.attendees == ["Theo Brandt", "ana@example.com"])
        #expect(review.joinURL?.host == "meet.google.com" && review.colorHex == "#33B679")
        let created = widget("google-calendar", structured: ["id": "e", "summary": "Lunch", "start": ["dateTime": "2026-01-23T12:00:00-03:00"], "htmlLink": "https://calendar.google.com/e"])
        #expect(created?.events.count == 1 && created?.title == "Lunch" && created?.openURL != nil)
        let slots = widget("google-calendar", structured: ["timeSlots": [["start": "2026-01-23T12:00:00-03:00", "end": "2026-01-23T13:00:00-03:00"]]])
        #expect(slots?.events.isEmpty == true && slots?.freeTimes == [DateInterval(start: Date(timeIntervalSince1970: 1_769_180_400), duration: 3600)])
        #expect(widget("google-calendar", structured: ["events": []]) == nil)
        // A free day still comes with the calendar it was looked for in, with or without the empty list.
        let empty: JSONValue = ["summary": "ana@example.com", "timeZone": "America/Sao_Paulo", "accessRole": "owner", "events": []]
        #expect(widget("google-calendar", tool: "list_events", structured: empty) == nil)
        #expect(widget("google-calendar", tool: "list_events", structured: ["summary": "ana@example.com", "accessRole": "owner"]) == nil)
    }

    @Test func drive() throws {
        let list = try #require(try fromText("google-drive", "drive-files.json"))
        #expect(list.rows.map(\.symbol) == ["tablecells", "photo"] && list.rows[0].subtitle == "Marina Alves")
        let file = widget("google-drive", structured: ["title": "Doc", "fileContent": "# Hi", "viewUrl": "https://docs.google.com/d"])
        #expect(file?.markdown == "# Hi" && file?.title == "Doc" && file?.openURL != nil && file?.about?.title == "Doc")
    }

    @Test func github() throws {
        let list = try #require(try fromText("github", "github-issues.json"))
        #expect(list.rows.map(\.subtitle) == ["acme/app · #12 · theo", "acme/app · #13 · marina"])
        #expect(list.rows.map(\.symbol) == ["smallcircle.filled.circle", "arrow.triangle.pull"])
        #expect(list.rows[0].url?.absoluteString == "https://github.com/acme/app/issues/12")
        let issue = try #require(try fromText("github", "github-issue.json"))
        #expect(issue.title == "#12 · Crash on launch" && issue.place == "acme/app" && issue.markdown == "It crashes when\nit opens.")
    }

    @Test func higgsfield() throws {
        let found = try #require(try fromText("higgsfield", "higgsfield.json"))
        #expect(found.media.map(\.kind) == [.image, .video, .image])
        #expect(found.media.map(\.url.absoluteString) == ["https://cdn.higgsfield.ai/g1.png", "https://cdn.higgsfield.ai/g2", "job:g3"])
        #expect(found.media.map(\.caption) == ["a red moon", "a slow pan", nil])
        #expect(found.media.map(\.state) == [nil, nil, .making(progress: nil)])
    }

    @Test(arguments: ConnectionCatalog.entries.map(\.id), [
        JSONValue.null, [:], [], [1, "a", nil], ["results": nil], ["results": 3], ["results": [1, [2], nil]],
        ["issues": [["title": ["a": 1]]]], ["events": [["start": 3], ["start": ["date": "2026-99-99"]]]],
        ["messages": [["text": 1.5]]], ["items": ["number": "x"]], ["title": "x", "url": 4], ["meetings": [[:]]],
        ["threads": [["messages": [nil]]]], ["text": "<page <content> </content", "url": "x"], "plain", ["a": ["b": ["c": []]]],
    ])
    func strangeShapesNeverCrash(_ service: String, _ json: JSONValue) {
        _ = widget(service, structured: json)
        _ = widget(service, content: [.text(json.jsonString)])
        _ = widget(service, content: [.text(json.jsonString), .text("From: \n<meeting <page url=>")])
    }
}

@Suite struct GenericWidgetTests {
    @Test func appsComeFirst() {
        let made = widget("notion", arguments: ["a": 1], content: [.text("x")], app: "ui://n/v")
        guard case .app(_, "ui://n/v", ["a": 1], let result)? = made?.content else { return #expect(Bool(false)) }
        #expect(result.text == "x")
        #expect(widget(nil, content: [.text("x")], app: "https://evil.test") == nil)
        #expect(widget("notion", content: [.text("x")], isError: true, app: "ui://n/v") == nil)
    }

    @Test func titledObjectsMakeAList() {
        let made = widget(nil, structured: ["items": [
            ["id": 1, "name": "One", "description": "First", "updated_at": "2026-01-21T10:00:00Z", "link": "https://a.test/1", "avatar_url": "https://a.test/1.png"],
            ["id": 1, "name": "Two", "url": "javascript:x"],
        ], "total": 2])
        #expect(made?.serviceName == "Acme" && made?.serviceID == nil && made?.title == "The tool")
        #expect(made?.rows.map(\.title) == ["One", "Two"] && Set(made?.rows.map(\.id) ?? []).count == 2)
        #expect(made?.rows[0].subtitle == "First" && made?.rows[0].trailing == when("2026-01-21T10:00:00Z"))
        #expect(made?.rows[0].imageURL != nil && made?.rows[0].url != nil && made?.rows[1].url == nil)
    }

    @Test func otherObjectsMakeATable() {
        let made = widget(nil, content: [.text(#"[{"week":1,"errors":1.94,"row_id":"a"},{"week":2,"errors":1.2,"ok":true}]"#)])
        guard case .table(let columns, let rows)? = made?.content else { return #expect(Bool(false)) }
        #expect(columns.count == 3 && columns.contains("Errors") && columns.contains("Week"))
        #expect(rows.count == 2 && rows[0].contains("1"))
    }

    @Test func oneObjectMakesFields() {
        let made = widget(nil, structured: ["result": ["title": "Mac", "status": "ready", "lastSeenAt": "2026-01-21T10:00:00Z", "owner": ["name": "Ana"], "url": "https://a.test", "serial_id": "z"]])
        #expect(made?.title == "Mac" && made?.openURL != nil)
        guard case .fields(let fields)? = made?.content else { return #expect(Bool(false)) }
        #expect(fields.map(\.value) == ["ready", "Ana", when("2026-01-21T10:00:00Z")])
        #expect(fields[2].label == "Last seen at")
    }

    @Test func textMakesADocument() {
        let long = String(repeating: "word ", count: 60)
        #expect(widget(nil, content: [.text(long)])?.markdown?.hasPrefix("word word") == true)
        #expect(widget(nil, content: [.text("# A\n\n<div>b</div>")])?.markdown == "# A\n\nb")
        #expect(widget(nil, structured: ["title": "T", "content": .string("a\nb")])?.markdown == "a\nb")
        #expect(widget(nil, content: [.text(String(repeating: "x", count: 50_000))])?.markdown?.count == WidgetContext.documentLimit + 1)
    }

    @Test func mediaMakesAGallery() {
        #expect(widget(nil, content: [.text("https://a.test/x.png\nhttps://a.test/y.mp4")])?.media.map(\.kind) == [.image, .video])
        #expect(widget(nil, structured: ["images": [["url": "https://a.test/1.webp"], ["url": "https://a.test/2.webp"]]])?.media.count == 2)
        #expect(widget(nil, structured: ["status": "done", "video_url": "https://a.test/v?sig=1"])?.media.map(\.kind) == [.video])
        // Not encrypted, so not loaded.
        #expect(widget(nil, structured: ["image_url": "http://a.test/v.png"])?.media.isEmpty != false)
        let picture = widget(nil, content: [.image(ImageAttachment(data: Data([1, 2]), mimeType: "image/png"))])
        #expect(picture?.media.first?.url.absoluteString == "data:image/png;base64,AQI=")
        #expect(picture?.media.first?.needsClick == false)
    }

    /// The outline of a picture: how it starts and how it ends.
    private static func png(_ byte: UInt8 = 0) -> Data {
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, byte, 0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
    }
    private static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0xFF, 0xD9])

    /// Some servers write the picture itself where others write its address.
    @Test func picturesInsideTheDataAreShown() {
        let first = "data:image/png;base64,\(Self.png().base64EncodedString())", second = "data:image/jpeg;base64,\(Self.jpeg.base64EncodedString())"
        let chart = widget(nil, structured: ["title": "Sales", "chart": .string(first)])
        #expect(chart?.media.map(\.url.absoluteString) == [first] && chart?.media.first?.needsClick == false)
        #expect(widget(nil, structured: ["images": [.string(first), .string(second)]])?.media.count == 2)
        let people = widget(nil, structured: ["results": [["title": "A", "avatar_url": .string(first)], ["title": "B"]]])
        #expect(people?.rows.map { $0.imageURL?.absoluteString } == [first, nil])
        // One of many values is not shown as a wall of letters, and what can run a program is not a picture.
        let fields = widget(nil, structured: ["title": "T", "size": "10 x 10", "icon": "data:image/svg+xml;base64,PHN2Zz4="])
        #expect(fields?.media.isEmpty != false && "\(String(describing: fields))".contains("svg") == false)
        let many = JSONValue.array((0..<9).map { .object(["image": .string("data:image/png;base64,\(Self.png(UInt8($0)).base64EncodedString())")]) })
        #expect(widget(nil, structured: ["images": many])?.media.count == InlinePictures.countLimit)
    }

    @Test func picturesInTextBecomePictures() throws {
        func taken(_ text: String) -> ToolResult { InlinePictures.taken(from: .text(text, callID: "1")) }
        func pictures(_ result: ToolResult) -> [Data] {
            result.content.compactMap { if case .image(let image) = $0 { image.data } else { nil } }
        }
        let png = Self.png().base64EncodedString(), jpeg = Self.jpeg.base64EncodedString()
        let note = taken("Sales grew.\n\n![Chart](data:image/png;base64,\(png))\n\nAgain: ![](data:image/png;base64,\(png))")
        #expect(note.text == "Sales grew.\n\nChart [image 1]\n\nAgain: [image 1]" && pictures(note) == [Self.png()])

        let data = taken(#"{"name": "Chart", "image": "data:image\/jpg;base64,\#(jpeg)"}"#)
        #expect(data.text.contains("[image 1]") && !data.text.contains(jpeg) && pictures(data) == [Self.jpeg])
        #expect(data.content.last == .image(ImageAttachment(data: Self.jpeg, mimeType: "image/jpeg")))
        #expect(widget(nil, content: data.content, structured: data.structured)?.media.count == 1)

        let huge = taken("data:image/png;base64," + String(repeating: "A", count: InlinePictures.byteLimit * 2) + " end")
        #expect(huge.text == "[image left out] end" && pictures(huge).isEmpty)
        for plain in ["Use a data:image/png;base64 address", "data:image", "see data:image/png,abc"] {
            #expect(taken(plain) == .text(plain, callID: "1"))
        }
    }

    /// Providers refuse a request with a picture that is not one, and it would come back in every later question.
    @Test func onlyWholePicturesReachTheModel() {
        func image(_ address: String) -> ImageAttachment? {
            InlinePictures.taken(from: .text(address, callID: "1")).content.lazy.compactMap { if case .image(let image) = $0 { image } else { nil } }.first
        }
        // The kind is that of the bytes.
        #expect(image("data:image/png;base64,\(Self.jpeg.base64EncodedString())")?.mimeType == "image/jpeg")
        #expect(image("data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")?.mimeType == "image/gif")
        #expect(image("data:image/webp;base64,UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==")?.mimeType == "image/webp")
        // Cut short, as in documentation, or something else.
        for text in ["iVBORw0KGgoAAAANSUhEUgAAAAUA...", "iVBORw0KGgo=", "AQI=", "PGh0bWw+", "UklGRhoAAABXRUJQVlA4"] {
            #expect(image("data:image/png;base64," + text) == nil)
        }
    }

    /// The data is saved with its conversation.
    @Test func dataOnlyKeepsThePicturesThatAreShown() {
        let good = "data:image/png;base64,\(Self.png().base64EncodedString())"
        let huge = "data:image/png;base64," + String(repeating: "A", count: InlinePictures.byteLimit * 2)
        let result = InlinePictures.taken(from: .text(#"{"name": "Two", "images": ["\#(good)", "\#(huge)"]}"#, callID: "1"))
        #expect(result.structured == ["name": "Two", "images": [.string(good), .null]])
    }

    /// Loading a picture tells its server where the person is and that the page or message was just read.
    @Test(arguments: [
        ("https://cdn.higgsfield.ai/a.png", false), ("https://AVATARS.githubusercontent.com/u/1", false),
        ("https://lh3.googleusercontent.com/a", false), ("https://a.test/a.png", true), ("https://higgsfield.ai.a.test/a.png", true),
        ("https://nothiggsfield.ai/a.png", true), ("https://1.2.0.192.bc.googleusercontent.com/a.png", true),
        ("https://cdn.higgsfield.ai@a.test/a.png", true),
    ])
    func picturesFromElsewhereWaitForAClick(_ address: String, _ needsClick: Bool) {
        let gallery = widget("notion", structured: ["images": [["url": .string(address), "type": "image"]]])
        #expect(gallery?.media.map(\.needsClick) == [needsClick])
        let list = widget("notion", structured: ["results": [["title": "A", "avatar_url": .string(address)], ["title": "B"]]])
        #expect(list?.rows.map(\.imageNeedsClick) == [needsClick, false])
    }

    @Test func linksMakeAList() {
        let made = widget(nil, content: [.link(url: "https://a.test/doc", title: "Doc"), .link(url: "file:///x", title: "Bad")])
        #expect(made?.rows.map(\.title) == ["Doc"])
    }

    @Test(arguments: [
        #"{"success":true}"#, #"{"ok":true,"id":"123"}"#, #"{"status":"ok","message":"Created"}"#, "Page created.", "", "[]", "{}",
        #"{"results":[],"total":0}"#, #"{"data":{"items":[]}}"#, "null", "42",
    ])
    func confirmationsShowNothing(_ text: String) {
        #expect(widget(nil, content: [.text(text)]) == nil)
        #expect(widget("notion", content: [.text(text)]) == nil)
    }

    @Test func hugeResultsAreCut() {
        let item: JSONValue = ["title": .string(String(repeating: "word ", count: 2000)), "body": .string(String(repeating: "<b>x</b>\n", count: 2000))]
        let start = ContinuousClock.now
        for service in ["notion", "linear", "github", "gmail", nil] {
            let made = widget(service, structured: ["results": .array(Array(repeating: item, count: 3000))])
            #expect((made?.rows.count ?? 0) <= WidgetContext.rowLimit)
        }
        _ = widget("slack", content: [.text(String(repeating: "From: a\nhello\n", count: 50_000))])
        _ = widget(nil, content: [.text(String(repeating: "<p>hello</p>\n", count: 100_000))])
        #expect(ContinuousClock.now - start < .seconds(20))
    }

    @Test func dates() {
        let dates = DateReader(timeZone: zone)
        let noon = Date(timeIntervalSince1970: 1_769_083_200) // 2026-01-22 12:00 UTC
        for text: JSONValue in [
            "2026-01-22T12:00:00Z", "2026-01-22T12:00:00.123Z", "2026-01-22T09:00:00-03:00", "2026-01-22 09:00", "2026-01-22T09:00:00-0300",
            1_769_083_200, 1_769_083_200_000, "1769083200.000200",
        ] {
            let read = dates.read(text)
            #expect(abs((read?.date ?? .distantPast).timeIntervalSince(noon)) < 1 && read?.hasTime == true, "\(text)")
        }
        #expect(dates.read("2026-01-22")?.hasTime == false)
        for text: JSONValue in ["", "tomorrow", "2026-13-01", "2026-02-30", 12, true, ["a": 1], "2026-01-22T99:00:00Z"] {
            #expect(dates.read(text) == nil, "\(text)")
        }
    }
}
