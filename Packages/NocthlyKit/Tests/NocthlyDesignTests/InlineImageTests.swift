import Foundation
import ImageIO
import NocthlyCore
import Testing
@testable import NocthlyDesign

struct InlineImageTests {
    private func contents(_ address: String) -> Data? { URL(string: address).flatMap(InlineImage.contents) }

    @Test func readsAPictureInsideTheAddress() {
        #expect(contents("data:image/png;base64,AQID") == Data([1, 2, 3]))
        #expect(contents("DATA:IMAGE/PNG;charset=x;BASE64,AQID") == Data([1, 2, 3]))
        #expect(contents("data:image/webp;base64,AQI%3D") == Data([1, 2]))
    }

    @Test(arguments: [
        "data:image/svg+xml;base64,PHN2Zy8+", "data:text/html;base64,PGI+", "data:application/pdf;base64,AQID", "data:image/png,AQID",
        "data:;base64,AQID", "data:image/png;base64,", "data:image/png;base64,%%%", "https://a.com/image/png;base64,AQID",
    ])
    func leavesTheRestOut(_ address: String) {
        #expect(contents(address) == nil)
    }

    @Test func hasALimitOfBytesAndOfPixels() {
        let long = Data(count: InlineImage.maximumBytes + 1_024).base64EncodedString()
        #expect(contents("data:image/png;base64," + long) == nil)
        #expect(InlineImage.fits(width: 8_000, height: 8_000))
        #expect(!InlineImage.fits(width: 8_001, height: 8_000))
        #expect(!InlineImage.fits(width: 0, height: 10))
        #expect(!InlineImage.fits(width: .max, height: 2))
    }

    #if os(macOS)
    @Test func aRealPictureIsRead() throws {
        let png = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGPorvkPRAANSQQNH+kqlQAAAABJRU5ErkJggg=="
        // The name is only a hint: the bytes decide.
        for type in ["png", "jpeg"] {
            let url = try #require(URL(string: "data:image/\(type);base64,\(png)"))
            #expect(CGImageSourceGetCount(try InlineImage.source(of: url)) == 1)
        }
    }
    #endif

    /// What it says it is does not count.
    @Test func bytesThatAreNotAPictureAreRefused() throws {
        let svg = Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8).base64EncodedString()
        let url = try #require(URL(string: "data:image/png;base64," + svg))
        #expect(throws: URLError.self) { try InlineImage.source(of: url) }
    }
}

@MainActor
struct ToastTimeTests {
    @Test func voiceOverHasTimeToReachTheButton() {
        let plain = NToastItem("Oi", duration: 4)
        let undo = NToastItem("Oi", actionTitle: "Desfazer", duration: 4) {}
        #expect(plain.time(withVoiceOver: true) == 4)
        #expect(undo.time(withVoiceOver: false) == 4)
        #expect(undo.time(withVoiceOver: true) == 30)
    }
}
