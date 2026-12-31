import Foundation
import NocthlyCore
import Testing
@testable import NocthlyDesign

struct WidgetLogicTests {
    @Test func mosaicFillsTheWidthWithoutOverlaps() {
        for count in 1...14 {
            let frames = Mosaic.frames(count: count, width: 632)
            #expect(frames.count == count && frames.allSatisfy { $0.width > 40 && $0.height > 40 && $0.minX >= 0 && $0.maxX <= 632.5 })
            for (index, frame) in frames.enumerated() {
                #expect(!frames.dropFirst(index + 1).contains { $0.insetBy(dx: 0.5, dy: 0.5).intersects(frame.insetBy(dx: 0.5, dy: 0.5)) })
            }
            #expect(frames.dropFirst().allSatisfy { $0.width * $0.height <= frames[0].width * frames[0].height + 1 })
        }
        #expect(Mosaic.frames(count: 0, width: 632).isEmpty && Mosaic.frames(count: 3, width: 0).isEmpty)
        let tall = Mosaic.frames(count: 1, width: 632, aspect: 0.5)[0]
        #expect(tall.width == tall.height / 2 && tall.height <= 230)
    }

    @Test func wrapBreaksLinesAndCentresThem() {
        let sizes = [CGSize(width: 60, height: 20), CGSize(width: 60, height: 10), CGSize(width: 60, height: 20), CGSize(width: 500, height: 20)]
        let frames = Wrap.frames(of: sizes, width: 140, spacing: 10, lineSpacing: 4)
        #expect(frames.map(\.minX) == [0, 70, 0, 0] && frames.map(\.minY) == [0, 5, 24, 48] && frames[3].width == 140)
        let trailing = Wrap.frames(of: sizes, width: 140, spacing: 10, lineSpacing: 4, isTrailing: true)
        #expect(trailing.map(\.maxX) == [70, 140, 140, 140])
    }

    @Test func messagesOfOnePersonStayTogether() {
        func row(_ author: String, _ minute: Double, channel: String? = nil) -> WidgetModel.Row {
            .init(id: "\(minute)", title: author, date: Date(timeIntervalSince1970: minute * 60), detail: .message(.init(channel: channel)))
        }
        let groups = MessageGroup.groups(of: [row("Ana", 0), row("Ana", 2), row("Theo", 3), row("Ana", 4), row("Ana", 40), row("Ana", 41, channel: "#x")])
        #expect(groups.map { $0.messages.count } == [2, 1, 1, 1, 1] && MessageGroup.groups(of: []).isEmpty)
    }

    @Test func chatMarks() {
        func looks(_ text: String) -> [ChatText.Piece] { ChatText.pieces(text) }
        #expect(looks("a *b c* `d` @ana.") == [
            .init(text: "a "), .init(text: "b c", look: .bold), .init(text: " "), .init(text: "d", look: .code), .init(text: " "),
            .init(text: "@ana", look: .mention), .init(text: "."),
        ])
        #expect(looks("2*3*4") == [.init(text: "2*3*4")] && looks("ana@acme.test") == [.init(text: "ana@acme.test")])
        #expect(looks("https://a.test/#x").first?.link?.absoluteString == "https://a.test/#x")
        for text in ["", "*", "**", "`", "@", "#", "* a *", "*a\nb*"] { #expect(looks(text).map(\.text).joined() == text) }
        #expect(ChatText.color(ofMention: "@Ana", people: ["Ana Souza"]) == ServiceStyle.color(for: "Ana Souza"))
    }

    @Test func pagesDoNotRepeatTheirTitle() {
        #expect(PageReader.withoutTitle("\n# Plan\n\nText", "plan") == "Text")
        #expect(PageReader.withoutTitle("# Other\nText", "Plan") == "# Other\nText")
        #expect(PageReader.withoutTitle("## Plan\nText", "Plan") == "## Plan\nText")
    }

    /// Conversations keep their widgets, so those saved before a kind had details of its own must still open.
    @Test func widgetsOfOldConversationsOpen() throws {
        let saved = """
        {"title":"Bugs","serviceName":"Linear","serviceID":"linear","content":{"list":{"_0":[{"id":"1","title":"A","trailing":"done"}]}}}
        """
        let widget = try JSONDecoder().decode(WidgetModel.self, from: Data(saved.utf8))
        #expect(widget == WidgetModel(title: "Bugs", serviceName: "Linear", serviceID: "linear", content: .list([.init(id: "1", title: "A", trailing: "done")])))
        let media = try JSONDecoder().decode(WidgetModel.Media.self, from: Data(#"{"kind":"image","url":"https://a.test/1.png"}"#.utf8))
        #expect(media.state == nil && media.kind == .image)
        let event = try JSONDecoder().decode(CalendarEvent.self, from: Data(##"{"id":"1","title":"A","start":0,"end":60,"isAllDay":false,"calendarName":"","colorHex":"#FFFFFF","attendees":[]}"##.utf8))
        #expect(event.location == nil && event.url == nil)
    }

    // MARK: Numbers

    @Test func barsStartAtZero() {
        let bars = SeriesMath.bars(of: [10, 5, -5, 0], in: CGSize(width: 400, height: 90))
        #expect(bars.map(\.height) == [60, 30, 30, 0])
        #expect(bars[0].maxY == 60 && bars[1].maxY == 60 && bars[2].minY == 60)
        #expect(SeriesMath.bars(of: [0, 0], in: CGSize(width: 10, height: 10)).allSatisfy { $0.height == 0 })
    }

    @Test func linesGoFromEdgeToEdge() {
        let frame = CGRect(x: 4, y: 5, width: 100, height: 50)
        let places = SeriesMath.places(of: [1, 3, 2], in: frame)
        #expect(places == [CGPoint(x: 4, y: 55), CGPoint(x: 54, y: 5), CGPoint(x: 104, y: 30)])
        #expect(SeriesMath.places(of: [2, 2], in: frame).allSatisfy { $0.y == 30 } && SeriesMath.places(of: [], in: frame).isEmpty)
        // Flat at the top, so that the curve never rises above the highest value.
        #expect(SeriesMath.slopes(places)[1] == 0)
    }

    @Test func thePointerFindsTheNearest() {
        #expect([-5, 0, 26, 74, 99, 200].map { SeriesMath.index(at: $0, width: 100, count: 3, isBars: false) } == [0, 0, 1, 1, 2, 2])
        #expect([0, 34, 99, 100].map { SeriesMath.index(at: $0, width: 100, count: 3, isBars: true) } == [0, 1, 2, 2])
        #expect(SeriesMath.index(at: 0, width: 100, count: 0, isBars: true) == nil)
    }

    @Test func numbersHaveTheDigitsOfTheirData() {
        func format(_ figure: WidgetModel.Figure) -> FigureFormat { FigureFormat(figure, locale: Locale(identifier: "pt_BR")) }
        #expect(format(.init(style: .number, prefix: "R$ ")).text(48_230) == "R$ 48.230")
        #expect(format(.init(style: .line, suffix: "%", points: [.init("a", 1.5), .init("b", 2)])).text(2) == "2,0%")
        #expect(format(.init(style: .number)).text(2_400_000).hasPrefix("2,4"))
        #expect(format(.init(style: .number, value: 10, isRelative: true, prefix: "R$ ")).change(-12.4) == "12,4%")
        #expect(format(.init(style: .number, value: 4, suffix: "%")).change(0.5) == "0,5" + L(" pt", " pt"))
    }
}
