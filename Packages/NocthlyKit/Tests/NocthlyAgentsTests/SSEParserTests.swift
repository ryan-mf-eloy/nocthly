import Foundation
import Testing
@testable import NocthlyAgents

@Suite struct SSEParserTests {
    private func parse(_ text: String, chunkSize: Int) -> [ServerSentEvent] {
        var parser = SSEParser()
        let bytes = Data(text.utf8)
        var events = stride(from: 0, to: bytes.count, by: chunkSize).flatMap { parser.feed(Data(bytes.dropFirst($0).prefix(chunkSize))) }
        if let last = parser.finish() { events.append(last) }
        return events
    }

    @Test(arguments: [1, 2, 3, 7, 1000], ["\n", "\r\n", "\r"])
    func survivesAnySplitAndLineEnding(chunkSize: Int, ending: String) {
        let text = [
            "\u{FEFF}event: first", "data: {\"olá\":\"👋🏽\"}", "", ": keep-alive", "", "id: 7", "retry: 100", "data:one", "data: two", "data", "", "event: empty", "",
            "data: last", "", "",
        ].joined(separator: ending)
        #expect(parse(text, chunkSize: chunkSize) == [
            ServerSentEvent(event: "first", data: "{\"olá\":\"👋🏽\"}"), ServerSentEvent(data: "one\ntwo\n"), ServerSentEvent(data: "last"),
        ])
    }

    @Test func emitsAnEventAsSoonAsItsBlankLineArrives() {
        var parser = SSEParser()
        #expect(parser.feed(Data("data: a\r".utf8)).isEmpty)
        #expect(parser.feed(Data("\n\r".utf8)) == [ServerSentEvent(data: "a")])
        #expect(parser.feed(Data("\ndata: b\n\n".utf8)) == [ServerSentEvent(data: "b")])
        #expect(parser.finish() == nil)
    }

    @Test func returnsTheLastEventWithoutItsBlankLine() {
        #expect(parse("data: a\n\ndata: b", chunkSize: 4).map(\.data) == ["a", "b"])
    }

    @Test func keepsOnlyOneSpaceAfterTheColon() {
        #expect(parse("data:  a:b \n\n", chunkSize: 5) == [ServerSentEvent(data: " a:b ")])
    }
}
