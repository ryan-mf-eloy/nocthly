import Foundation
import Testing
@testable import NocthlyClipboard

struct LinkAddressTests {
    @Test(arguments: [
        ("https://exemplo.com.br/receitas/pao-de-fermentacao-natural", "https://exemplo.com.br/receitas/pao-de-fermentacao-natural"),
        ("http://exemplo.com.br", "https://exemplo.com.br/"), ("HTTPS://Exemplo.COM.br./A?b=1#c", "https://exemplo.com.br/A?b=1"),
        ("https://exemplo.com:443/a", "https://exemplo.com/a"), ("http://exemplo.com:80/a", "https://exemplo.com/a"),
        ("https://pt.wikipedia.org/wiki/São_Paulo", "https://pt.wikipedia.org/wiki/S%C3%A3o_Paulo"),
        ("https://pt.wikipedia.org/wiki/S%C3%A3o_Paulo#Hist%C3%B3ria", "https://pt.wikipedia.org/wiki/S%C3%A3o_Paulo"),
        ("https://exemplo.com?p=1", "https://exemplo.com/?p=1"), ("https://exemplo.com/50%", "https://exemplo.com/50%25"),
        ("https://xn--exmplo-cva.com/a", "https://xn--exmplo-cva.com/a"),
    ])
    func aPublicPageIsAskedForOverHTTPS(text: String, asked: String) throws {
        #expect(try #require(LinkAddress(page: text)).url.absoluteString == asked)
    }

    @Test func aNameWithAccentsIsAskedForAsTheNetworkKnowsIt() throws {
        #expect(try #require(LinkAddress(page: "https://exémplo.com/a")).host == "xn--exmplo-cva.com")
    }

    @Test(arguments: [
        // Without a dot, or of this network
        "https://localhost/", "https://router/", "https://impressora.local/", "https://nas.lan/", "https://wiki.corp/", "https://painel.internal/", "https://a.home.arpa/",
        "https://servidor.localdomain/", "https://a.test/", "https://a.onion/", "https://printer.local./", "https://IMPRESSORA.LOCAL/",
        // Numbers, however they are written
        "https://127.0.0.1/", "https://10.0.0.1/", "https://8.8.8.8/", "https://2130706433/", "https://0x7f000001/", "https://0x7f.1/", "https://0177.0.0.1/", "https://127.1/",
        "https://127.0.0.1./", "https://[::1]/", "https://[::ffff:127.0.0.1]/", "https://[fe80::1%25en0]/", "https://１２７.０.０.１/", "https://①②⑦.⓪.⓪.①/", "https://127。0。0。1/",
        // Doors
        "https://exemplo.com:8080/", "https://exemplo.com:22/", "http://exemplo.com:443/", "https://exemplo.com:80/", "https://exemplo.com:0443/", "https://exemplo.com:443:80/",
        // Somebody in it
        "https://ana:segredo@exemplo.com/", "https://ana@exemplo.com/", "https://exemplo.com@10.0.0.1/", "https://@exemplo.com/",
        // Written to be read in two ways
        "https://exemplo.com\\@10.0.0.1/", "https://exem%70lo.com/", "https://exemplo .com/", "https://exemplo.com\t/", "https:/exemplo.com/", "https:///exemplo.com/",
        "https://exemplo..com/", "https://.exemplo.com/", "https://-a.com/", "https://exemplo.com\u{0}.br/",
        // Not of the web
        "ftp://exemplo.com/", "file:///etc/passwd", "javascript:alert(1)", "data:text/html,oi", "nocthly://abrir", "exemplo.com", "", "https://",
    ])
    func whatIsNotOnThePublicWebIsNeverOpened(text: String) {
        #expect(LinkAddress(page: text) == nil)
        #expect(LinkAddress(picture: text) == nil)
    }

    @Test func anAddressLongerThanAnyPageIsLeftAlone() {
        #expect(LinkAddress(page: "https://exemplo.com/" + String(repeating: "pagina/", count: 40)) != nil)
        #expect(LinkAddress(page: "https://exemplo.com/" + String(repeating: "pagina/", count: 400)) == nil)
    }

    // MARK: Doors

    @Test(arguments: [
        // By the name of what is in it
        "https://exemplo.com/entrar-no-app?token=1", "https://exemplo.com/a?access_token=abc", "https://exemplo.com/a?accessToken=abc", "https://exemplo.com/a?code=482913",
        "https://exemplo.com/a?verification-code=1", "https://exemplo.com/a?key=1", "https://exemplo.com/a?apikey=1", "https://exemplo.com/a?sig=1", "https://exemplo.com/a?X-Amz-Signature=1",
        "https://exemplo.com/a?X-Goog-Expires=60", "https://exemplo.com/a?otp=1", "https://exemplo.com/a?senha=1", "https://exemplo.com/a?SAMLRequest=1", "https://exemplo.com/a?sessionid=1",
        "https://exemplo.com/a?email=1", "https://exemplo.com/a?cpf=1", "https://exemplo.com/a?invite=1", "https://exemplo.com/a?unsubscribe", "https://exemplo.com/a?b=1&token=2",
        "https://exemplo.com/a?b=1;token=2", "https://exemplo.com/a?user[token]=2", "https://exemplo.com/a?%74oken=2", "https://exemplo.com/a#access_token=abc", "https://exemplo.com/a;jsessionid=1F",
        // By where it goes
        "https://exemplo.com/login", "https://exemplo.com/reset-password/abc", "https://exemplo.com/verify/482913", "https://exemplo.com/account/confirm_email/1", "https://exemplo.com/confirmEmail/1",
        "https://exemplo.com/unsubscribe/123", "https://exemplo.com/descadastrar/123", "https://exemplo.com/redefinir-senha/9", "https://exemplo.com/users/magic-link/9", "https://exemplo.com/convite/9",
        "https://exemplo.com/invite/abc", "https://exemplo.com/ativação/1", "https://exemplo.com/%61uth/1", "https://exemplo.com/%2561uth/1", "https://exemplo.com/#/reset/abc", "https://exemplo.com/oauth2/authorize?a=1",
        "https://login.exemplo.com/", "https://accounts.exemplo.com/a", "https://click.exemplo.com/a", "https://exemplo.com/confirm-order-3f9a8b7c6d5e",
        // By how it looks
        "https://exemplo.com/a?c=9f8b7a6c5d4e3f2a1b0c", "https://exemplo.com/s/550e8400-e29b-41d4-a716-446655440000", "https://exemplo.com/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms",
        "https://exemplo.com/a?x=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U", "https://exemplo.com/a?u=maria@exemplo.com", "https://exemplo.com/lista/maria%40exemplo.com",
        "https://exemplo.com/baixar/kT9-xQ2_vB7-mZ4_pL8", "https://exemplo.com/a#kT9xQ2vB7mZ4pL8w", "https://exemplo.com/a?9f8b7a6c5d4e3f2a1b0c", "https://9f8b7a6c5d4e3f2a1b0c.exemplo.com/",
        "https://exemplo.com/abcdef-ghijk1-lMnopq",
        // An address inside of another
        "https://exemplo.com/r?u=https%3A%2F%2Fexemplo.org%2Flogin", "https://exemplo.com/r?u=http://10.0.0.1/", "https://exemplo.com/r?u=https%3A%2F%2Fexemplo.org%2Fa%3Ftoken%3D1",
        // Files, messages and meetings for who has the link
        "https://docs.google.com/document/d/abc/edit", "https://www.dropbox.com/s/abc/a.pdf", "https://empresa.sharepoint.com/a", "https://discord.gg/abc", "https://chat.whatsapp.com/abc",
        "https://t.me/+AbCdEf", "https://t.me/joinchat/abc", "https://hooks.slack.com/services/T0/B0/x", "https://us02web.zoom.us/j/123", "https://empresa.atlassian.net/browse/A-1",
        "https://127.0.0.1.nip.io/", "https://meu-app.ngrok-free.app/", "https://vault.bitwarden.com/",
    ])
    func whatOpensADoorIsNeverOpened(text: String) {
        #expect(LinkAddress(page: text) == nil)
    }

    @Test(arguments: [
        "https://github.com/nocthly/nocthly/blob/0f1e2d3c4b5a69788796a5b4c3d2e1f001122334/Sources/Auth/Token.swift", "https://github.com/nocthly/nocthly/pull/42",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf", "https://youtu.be/dQw4w9WgXcQ",
        "https://open.spotify.com/track/6rqhFgbbKwnb9MLmUQDhG6", "https://www.instagram.com/p/C8abcDEfgHi/", "https://x.com/exemplo/status/1790000000000000000",
        "https://www.tiktok.com/@exemplo/video/7412345678901234567", "https://www.linkedin.com/posts/maria-souza_design-activity-7212345678901234567-AbCd",
        "https://www.amazon.com.br/dp/B0CHX1W1XY", "https://produto.mercadolivre.com.br/MLB-3456789012-tenis-de-corrida-azul-_JM", "https://news.ycombinator.com/item?id=41234567",
        "https://exemplo.com/2026/09/01/como-escolher-uma-boa-senha.html", "https://exemplo.com/blog/reset-your-router-in-three-easy-steps", "https://exemplo.com/a?page=2&sort=price_asc",
        "https://exemplo.com/busca?q=p%C3%A3o+de+queijo", "https://en.wikipedia.org/wiki/Login", "https://arxiv.org/abs/2606.01234", "https://doi.org/10.1000/xyz123",
        "https://exemplo.notion.site/Guia-de-viagem-para-Minas-0123456789abcdef0123456789abcdef", "https://medium.com/@maria/como-fazer-um-bom-cafe-3f2a1b4c5d6e", "https://exemplo.com/docs#session-tokens",
        "https://apps.apple.com/br/app/exemplo/id1234567890", "https://play.google.com/store/apps/details?id=com.exemplo.app", "https://maps.app.goo.gl/AbCdEfGh123",
        "https://developer.apple.com/documentation/swiftui/view/onscrollvisibilitychange(threshold:_:)", "https://exemplo.com/a#:~:text=token%20de%20acesso",
    ])
    func whatPeopleShareAllDayIsOpened(text: String) {
        #expect(LinkAddress(page: text) != nil)
    }

    // MARK: What is not sent

    @Test(arguments: [
        ("https://exemplo.com/a?utm_source=news&id=3&fbclid=IwAR0abcDEF123ghi456", "https://exemplo.com/a?id=3"), ("https://exemplo.com/a?gclid=x", "https://exemplo.com/a"),
        ("https://exemplo.com/a?mc_eid=9f8b7a6c5d4e3f2a1b0c", "https://exemplo.com/a"), ("https://youtu.be/dQw4w9WgXcQ?si=AbCdEfGhIjKlMnOp", "https://youtu.be/dQw4w9WgXcQ"),
        ("https://www.instagram.com/reel/C8abcDEfgHi/?igsh=MWQ1ZGUxMzBkMA==", "https://www.instagram.com/reel/C8abcDEfgHi/"),
        ("https://www.amazon.com.br/dp/B0CHX1W1XY/ref=sr_1_3?crid=2ABC3DEF4GHI5&keywords=x", "https://www.amazon.com.br/dp/B0CHX1W1XY/ref=sr_1_3"),
    ])
    func theSiteIsNotToldWhereTheLinkWasClicked(text: String, asked: String) throws {
        #expect(try #require(LinkAddress(page: text)).url.absoluteString == asked)
    }

    /// The site chose where its picture is, and pictures have long names.
    @Test func thePictureOfAPageCanBeAnywherePublic() throws {
        let address = try #require(LinkAddress(picture: "https://cdn.exemplo.com/9f8b7a6c5d4e3f2a1b0c/a b.jpg?sig=9f8b7a6c5d4e3f2a1b0c".replacing(" ", with: "%20")))
        #expect(address.url.absoluteString == "https://cdn.exemplo.com/9f8b7a6c5d4e3f2a1b0c/a%20b.jpg?sig=9f8b7a6c5d4e3f2a1b0c")
    }
}

struct NetworkAddressTests {
    private func address(_ text: String) -> NetworkAddress {
        if text.contains(".") { return NetworkAddress(bytes: text.split(separator: ".").compactMap { UInt8($0) }) }
        // Only what the tests need: groups, with "::" once.
        let halves = text.components(separatedBy: "::").map { $0.split(separator: ":").compactMap { UInt16($0, radix: 16) } }
        let middle = [UInt16](repeating: 0, count: 8 - halves.joined().count)
        return NetworkAddress(bytes: (halves[0] + middle + (halves.count > 1 ? halves[1] : [])).flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] })
    }

    @Test(arguments: [
        "0.0.0.0", "0.1.2.3", "10.0.0.1", "10.255.255.255", "100.64.0.1", "100.127.255.255", "127.0.0.1", "127.255.0.1", "169.254.169.254", "172.16.0.1", "172.31.255.255", "192.0.0.8",
        "192.0.2.1", "192.88.99.1", "192.168.1.1", "198.18.0.1", "198.19.255.255", "198.51.100.7", "203.0.113.7", "224.0.0.251", "239.255.255.250", "240.0.0.1", "255.255.255.255",
        "::", "::1", "::ffff:7f00:1", "::ffff:808:808", "::7f00:1", "fc00::1", "fd12:3456::1", "fe80::1", "febf::1", "fec0::1", "ff02::fb", "64:ff9b::7f00:1", "64:ff9b::a00:1", "64:ff9b:1::808:808",
        "100::1", "2001::1", "2001:0:4136:e378::1", "2001:2::1", "2001:db8::1", "2002:7f00:1::1", "2002:808:808::1", "3fff::1", "5f00::1", "4000::1", "8000::1",
    ])
    func insideThisNetworkOrNowhere(text: String) {
        #expect(!address(text).isPublic)
    }

    @Test(arguments: [
        "1.1.1.1", "8.8.8.8", "9.255.255.255", "11.0.0.1", "100.63.255.255", "100.128.0.1", "126.0.0.1", "128.0.0.1", "169.253.0.1", "172.15.0.1", "172.32.0.1", "192.167.0.1", "192.169.0.1",
        "198.17.0.1", "198.20.0.1", "223.255.255.255", "2606:4700::1111", "2001:4860:4860::8888", "2a00:1450::1", "2001:200::1", "2003::1", "2800:3f0::1", "64:ff9b::808:808",
    ])
    func onTheInternet(text: String) {
        #expect(address(text).isPublic)
    }

    @Test func whatIsNotUnderstoodIsNotPublic() {
        #expect(!NetworkAddress(bytes: []).isPublic)
        #expect(!NetworkAddress(bytes: [8, 8, 8]).isPublic)
    }

    /// Of this machine alone, so nothing is asked of the network.
    @Test func aNameThatLeadsHereIsRefused() async {
        await #expect(throws: HostLookup.Failure.self) { try await HostLookup.check("localhost") }
    }

    @Test func nobodyWaitsForANameAfterGivingUp() async {
        let task = Task { try await HostLookup.check("localhost") }
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
    }
}
