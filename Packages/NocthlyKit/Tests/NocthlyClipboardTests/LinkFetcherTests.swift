import Foundation
import NocthlyCore
import Testing
@testable import NocthlyClipboard

struct LinkFetcherTests {
    private let address = "https://exemplo.com.br/pao"
    private let html = "<head><title>Pão</title><meta property=og:image content=\"https://fotos.exemplo.com/pao.png\"></head>"
    private let picture = "https://fotos.exemplo.com/pao.png"

    private func ask(_ sites: FakeSites, _ address: String? = nil, fetcher: LinkFetcher? = nil) async throws -> LinkFetcher.Answer {
        let answer = try await (fetcher ?? sites.fetcher()).ask(try #require(LinkAddress(page: address ?? self.address)))
        #expect(sites.open == 0, "nothing stays connected")
        return answer
    }

    @Test func aPageAndItsPicture() async throws {
        let sites = FakeSites([address: .page(html), picture: .picture(Data("png".utf8))])
        #expect(try await ask(sites) == .page(LinkPreview(title: "Pão"), picture: Data("small png".utf8)))
        #expect(sites.asked == [address, picture])
        #expect(sites.names == ["exemplo.com.br", "fotos.exemplo.com"], "each name is looked at before anything is sent")
    }

    /// Who is asking is nobody in particular.
    @Test func aRequestSaysOnlyWhatItIs() async throws {
        let sites = FakeSites([address: .page(html), picture: .picture(Data("png".utf8))])
        _ = try await ask(sites)
        for request in sites.requests {
            #expect(request.httpMethod == "GET" && request.httpBody == nil)
            #expect(!request.httpShouldHandleCookies)
            let headers = request.allHTTPHeaderFields ?? [:]
            #expect(Set(headers.keys) == ["User-Agent", "Accept", "Accept-Language"])
            #expect(headers["User-Agent"] == "Mozilla/5.0 (compatible; LinkPreview)")
            #expect(!headers.values.contains { $0.localizedCaseInsensitiveContains("nocthly") || $0.localizedCaseInsensitiveContains("svg") })
        }
    }

    // MARK: Where a site sends

    @Test func itGoesWhereASiteSends() async throws {
        let sites = FakeSites([
            address: .to("https://www.exemplo.com.br/pao", status: 301), "https://www.exemplo.com.br/pao": .to("/receitas/pão", status: 308),
            "https://www.exemplo.com.br/receitas/p%C3%A3o": .page("<title>Pão</title>"),
        ])
        #expect(try await ask(sites) == .page(LinkPreview(title: "Pão"), picture: nil))
        #expect(sites.names == ["exemplo.com.br", "www.exemplo.com.br", "www.exemplo.com.br"])
    }

    @Test func fiveTimesAndNoMore() async throws {
        var answers = Dictionary(uniqueKeysWithValues: (0..<9).map { ("https://exemplo.com.br/\($0)", FakeSites.Answer.to("/\($0 + 1)")) })
        let circle = FakeSites(answers)
        #expect(try await ask(circle, "https://exemplo.com.br/0") == .nothing)
        #expect(circle.asked.count == 6)
        answers["https://exemplo.com.br/5"] = .page("<title>Pão</title>")
        #expect(try await ask(FakeSites(answers), "https://exemplo.com.br/0") == .page(LinkPreview(title: "Pão"), picture: nil))
    }

    @Test(arguments: [
        "http://127.0.0.1/", "https://192.168.0.1/admin", "http://roteador/", "https://exemplo.com:8443/", "https://exemplo.com.br/login?next=/pao", "https://exemplo.com.br/a?token=1",
        "https://ana:1@exemplo.com/", "file:///etc/passwd", "https://accounts.google.com/v3/signin", "//10.0.0.1/a", "javascript:1",
    ])
    func aPlaceThatIsNotToBeOpenedIsNotOpenedByAnotherWay(place: String) async throws {
        let sites = FakeSites([address: .to(place)])
        #expect(try await ask(sites) == .nothing)
        #expect(sites.asked == [address])
    }

    @Test func aPublicNameThatLeadsInsideThisNetworkIsNotAsked() async throws {
        let inside = FakeSites([address: .page(html)], inside: ["exemplo.com.br"])
        #expect(try await ask(inside) == .unreachable)
        #expect(inside.asked.isEmpty)
        let sent = FakeSites([address: .to("https://interno.exemplo.com/")], inside: ["interno.exemplo.com"])
        #expect(try await ask(sent) == .unreachable)
        #expect(sent.asked == [address])
        let shown = FakeSites([address: .page(html), picture: .picture(Data("png".utf8))], inside: ["fotos.exemplo.com"])
        #expect(try await ask(shown) == .page(LinkPreview(title: "Pão"), picture: nil))
        #expect(shown.asked == [address])
    }

    // MARK: What is read

    @Test func theRestOfThePageIsLeftWhereItIs() async throws {
        let pieces = ["<head><title>Pão", "</title></head>", "<body>", "<p>texto</p>"].map { Data($0.utf8) }
        let sites = FakeSites([address: .init(body: pieces)])
        #expect(try await ask(sites) == .page(LinkPreview(title: "Pão"), picture: nil))
        #expect(sites.pieces(of: address) == 2)
    }

    @Test func aPageWithoutAnEndIsReadUpToALimit() async throws {
        let piece = Data(String(repeating: "<p>texto</p>", count: 8_192).utf8)
        let sites = FakeSites([address: .init(body: Array(repeating: piece, count: 200))])
        #expect(try await ask(sites) == .nothing)
        #expect(sites.pieces(of: address) == LinkFetcher.Limit.page / piece.count + 1)
    }

    @Test(arguments: ["application/pdf", "image/png", "video/mp4", "text/plain; charset=utf-8", "application/octet-stream", "text/xml"])
    func whatIsNotAPageIsNotRead(type: String) async throws {
        let sites = FakeSites([address: .init(headers: ["content-type": type], body: [Data(html.utf8)])])
        #expect(try await ask(sites) == .nothing)
        #expect(sites.pieces(of: address) == 0)
    }

    @Test(arguments: [(404, LinkFetcher.Answer.nothing), (403, .nothing), (401, .nothing), (410, .nothing), (304, .nothing), (500, .unreachable), (503, .unreachable), (429, .unreachable), (408, .unreachable)])
    func aSiteThatSaysNo(status: Int, answer: LinkFetcher.Answer) async throws {
        let sites = FakeSites([address: .init(status: status, body: [Data(html.utf8)])])
        #expect(try await ask(sites) == answer)
        #expect(sites.pieces(of: address) == 0)
    }

    @Test func aSiteThatIsNotThereCanBeAskedLater() async throws {
        #expect(try await ask(FakeSites()) == .unreachable)
    }

    // MARK: Picture

    @Test func aPictureThatIsTooLargeOrNoPictureIsLeftOut() async throws {
        let piece = Data(count: 1 << 20), page = LinkFetcher.Answer.page(LinkPreview(title: "Pão"), picture: nil)
        let endless = FakeSites([address: .page(html), picture: .init(headers: ["content-type": "image/png"], body: Array(repeating: piece, count: 50))])
        #expect(try await ask(endless) == page)
        #expect(endless.pieces(of: picture) == 7)
        let honest = FakeSites([address: .page(html), picture: .init(headers: ["content-type": "image/png", "content-length": "90000000"], body: [piece])])
        #expect(try await ask(honest) == page)
        #expect(honest.pieces(of: picture) == 0)
        let drawing = FakeSites([address: .page(html), picture: .picture(Data("<svg/>".utf8), type: "image/svg+xml; charset=utf-8")])
        #expect(try await ask(drawing) == page)
        #expect(drawing.pieces(of: picture) == 0)
        let unreadable = FakeSites([address: .page(html), picture: .picture(Data("<svg/>".utf8))])
        #expect(try await ask(unreadable, fetcher: unreadable.fetcher(shrink: { _ in nil })) == page)
    }

    @Test func theSecondPictureIsTriedWhenTheFirstFails() async throws {
        let sites = FakeSites([
            address: .page("<title>Pão</title><meta property=og:image content=/1.png><meta name=twitter:image content=/2.png>"), "https://exemplo.com.br/1.png": .init(status: 404),
            "https://exemplo.com.br/2.png": .picture(Data("2".utf8)),
        ])
        #expect(try await ask(sites) == .page(LinkPreview(title: "Pão"), picture: Data("small 2".utf8)))
    }

    // MARK: Time

    @Test func aSlowSiteIsNotWaitedFor() async throws {
        let sites = FakeSites([address: .hanging]), limit = MutexBox<TimeInterval?>(nil)
        let fetcher = sites.fetcher(wait: { seconds in limit.withLock { $0 = seconds } })
        #expect(try await ask(sites, fetcher: fetcher) == .unreachable)
        #expect(limit.withLock { $0 } == 5)
        #expect(sites.waiting == 0)
    }

    @Test func aSlowPictureDoesNotHoldThePage() async throws {
        let sites = FakeSites([address: .page(html), picture: .hanging])
        // The page has all the time there is, and its picture none.
        let fetcher = sites.fetcher(wait: { _ in while sites.waiting == 0 { try await Task.sleep(for: .milliseconds(1)) } })
        #expect(try await ask(sites, fetcher: fetcher) == .page(LinkPreview(title: "Pão"), picture: nil))
    }

    @Test func beingToldToStopStopsTheRequest() async throws {
        let sites = FakeSites([address: .hanging]), address = try #require(LinkAddress(page: address))
        let task = Task { try await sites.fetcher().ask(address) }
        await eventually { sites.waiting == 1 }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(sites.waiting == 0 && sites.open == 0)
    }
}
