import Testing
@testable import NocthlyCore

@Suite("Meeting links")
struct MeetingLinkTests {
    @Test func findsTheCallAmongOtherLinks() {
        let notes = "Pauta: https://docs.example.com/x\nEntrar: <https://us02web.zoom.us/j/123?pwd=abc>"
        #expect(MeetingLink.find(in: [nil, "Sala 3", notes])?.absoluteString == "https://us02web.zoom.us/j/123?pwd=abc")
    }

    @Test func theEndOfASentenceIsNotPartOfTheLink() {
        #expect(MeetingLink.find(in: ["Entre em https://meet.google.com/abc-defg-hij."])?.absoluteString == "https://meet.google.com/abc-defg-hij")
    }

    @Test func ignoresLookalikeHosts() {
        #expect(MeetingLink.find(in: ["https://evilzoom.us/j/1", "https://zoom.us.example.com/j/1"]) == nil)
    }
}
