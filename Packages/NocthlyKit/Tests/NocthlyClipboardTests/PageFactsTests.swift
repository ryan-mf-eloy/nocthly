import Foundation
import Testing
@testable import NocthlyClipboard

/// Pages with the shapes that real ones have, written for this: the names and the words are made up.
struct PageFactsTests {
    /// Reads it in pieces of several sizes, which can never change what is found.
    private func facts(
        _ html: some Sequence<UInt8>, asked: String = "https://exemplo.com.br/receitas/pao", from: String? = nil, charset: String? = nil
    ) throws -> PageFacts {
        let asked = try #require(LinkAddress(page: asked)), address = try from.map { try #require(LinkAddress(page: $0)) } ?? asked, bytes = Array(html)
        let found = [bytes.count, 1_000, 37, 1].map { size in
            var head = PageHead()
            for start in stride(from: 0, to: bytes.count, by: max(size, 1)) { head.add(bytes[start..<min(start + size, bytes.count)]) }
            head.finish()
            return PageFacts(head, asked: asked, address: address, charset: charset)
        }
        #expect(Set(found).count == 1, "the size of the pieces makes no difference")
        return found[0]
    }

    private func facts(_ html: String, asked: String = "https://exemplo.com.br/receitas/pao", from: String? = nil, charset: String? = nil) throws -> PageFacts {
        try facts(Array(html.utf8), asked: asked, from: from, charset: charset)
    }

    // MARK: Whole pages

    @Test func aBlogWithEverythingInItsPlace() throws {
        let page = try facts("""
            <!DOCTYPE html>
            <html lang="pt-BR" prefix="og: https://ogp.me/ns#">
            <head>
            <meta charset="UTF-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1" />
            <!-- <meta property="og:title" content="De um comentário" /> -->
            <title>Pão de fermentação natural &#8211; Cozinha da Ana</title>
            <meta name="description" content="A descrição de sempre." />
            <link rel="canonical" href="https://exemplo.com.br/receitas/pao/" />
            <meta property="og:locale" content="pt_BR" />
            <meta property="og:title" content="Pão de fermentação natural, do começo ao fim &#8211; Cozinha da Ana" />
            <meta property="og:description" content="Três dias, farinha, água &amp; sal. Dona Benta dizia: &quot;sem pressa&quot;." />
            <meta property="og:url" content="https://exemplo.com.br/receitas/pao/" />
            <meta property="og:site_name" content="Cozinha da Ana" />
            <meta property="og:image" content="https://exemplo.com.br/fotos/pao-1200x630.jpg" />
            <meta property="og:image:width" content="1200" />
            <meta property="og:image" content="https://exemplo.com.br/fotos/segunda.jpg" />
            <script type="application/ld+json">{"@graph":[{"headline":"</title><meta property='og:title' content='De um script'>"}]}</script>
            </head>
            <body><h1>Pão</h1><meta property="og:title" content="Do corpo"></body></html>
            """)
        #expect(page.title == "Pão de fermentação natural, do começo ao fim")
        #expect(page.summary == "Três dias, farinha, água & sal. Dona Benta dizia: \"sem pressa\".")
        #expect(page.siteName == "Cozinha da Ana")
        #expect(page.pictures.map(\.url.absoluteString) == ["https://exemplo.com.br/fotos/pao-1200x630.jpg"])
    }

    @Test func aPageMinifiedWithoutQuotesNorTheEndOfAnything() throws {
        let page = try facts("""
            <!doctype html><html lang=pt><meta charset=utf-8><meta name=viewport content="width=device-width"><meta content="Mapas para caminhar" property=og:title>\
            <meta content='Trilhas "curtas", desenhadas à mão' property=og:description><meta property=og:image content=/img/capa.png><title>Norte</title><body class=home><p>Oi
            """)
        #expect(page.title == "Mapas para caminhar")
        #expect(page.summary == "Trilhas \"curtas\", desenhadas à mão")
        #expect(page.pictures.map(\.url.absoluteString) == ["https://exemplo.com.br/img/capa.png"])
    }

    /// Some write their head down after the page, when it was ready.
    @Test func aPageThatSaysWhatItIsAfterItsBody() throws {
        let filler = String(repeating: "<div class=\"c\"><p>Texto da página</p><svg><title>Seta</title><path d=\"M0 0\"/></svg></div>\n", count: 2_000)
        let page = try facts(Array("""
            <!DOCTYPE html><html><head><meta charSet="utf-8"/><link rel="preload" as="script" href="/a.js"/></head><body>\(filler)\
            <title>Conta digital</title><meta name="description" content="Sem tarifas"/><meta property="og:image" content="https://cdn.exemplo.com.br/og.png?w=1200&amp;h=630"/></body></html>
            """.utf8).suffix(200_000 * 10))
        #expect(page.title == "Conta digital")
        #expect(page.summary == "Sem tarifas")
        #expect(page.pictures.map(\.url.absoluteString) == ["https://cdn.exemplo.com.br/og.png?w=1200&h=630"])
    }

    @Test func onlyATitle() throws {
        let page = try facts("<html><head><title>\n   Notas\n   da versão\t2 </title></head><body>")
        #expect(page.title == "Notas da versão 2")
        #expect(page.summary == nil && page.siteName == nil && page.pictures.isEmpty)
    }

    @Test func whatIsAskedByXWhenOpenGraphIsMissing() throws {
        let page = try facts("""
            <head><meta name="twitter:title" content="Copiados"><meta name="twitter:description" content="O que foi copiado"><meta name="twitter:image:src" content="//img.exemplo.com.br/a.jpg">
            <meta property="og:title" content="   "><title>Outro</title></head>
            """)
        #expect(page.title == "Copiados")
        #expect(page.summary == "O que foi copiado")
        #expect(page.pictures.map(\.url.absoluteString) == ["https://img.exemplo.com.br/a.jpg"])
    }

    @Test(arguments: ["", "<html><head></head><body><h1>Oi</h1>", "{\"json\": true}", "<", "<!--", "<meta property=\"og:title\" content=\"Sem fim", "<title></title></head><p>Oi", "\u{0}\u{1}<<<>>>"])
    func aPageThatSaysNothing(html: String) throws {
        #expect(try facts(html) == PageFacts())
    }

    // MARK: Broken pages

    @Test(arguments: [
        ("<title>A</title>", "A"), ("<TITLE>A</TITLE >", "A"), ("<title>A<b>B</b></title>", "A<b>B</b>"), ("<title>A &lt;b&gt;</title>", "A <b>"), ("<title>A", "A"),
        ("<title class='x>y'>A</title>", "A"), ("<title/>A</title>", "A"), ("<title>Primeiro</title><title>Segundo</title>", "Primeiro"),
        ("<script>if (a<b) { document.write('<title>B</title>') }</script><title>A</title>", "A"), ("<style>a::before{content:'<title>B</title>'}</style><title>A</title>", "A"),
        ("<script>x</script\n><title>A</title>", "A"), ("<script>'</scripts>'<title>B</title></script><title>A</title>", "A"), ("<!-- > <title>B</title> --><title>A</title>", "A"),
        ("<noscript><meta http-equiv='refresh' content='0;url=/b'></noscript><title>A</title>", "A"), ("<svg><title>B</title></svg><title>A</title>", "A"),
        ("<template><title>B</title></template><title>A</title>", "A"), ("<?xml version='1.0'?><!DOCTYPE html [<!ENTITY a 'b'>]><title>A</title>", "A"),
        ("<meta property='og:title' content='A' content='B'>", "A"), ("<meta property = \"og:title\"\n  content = \"A\" / >", "A"), ("<META PROPERTY=OG:TITLE CONTENT=A>", "A"),
        ("<meta itemprop=\"name\" property=\"og:title\" content=\"A\">", "A"), ("<meta name=\"og:title\" content=\"A > B\">", "A > B"), ("<meta content=A property=og:title/><p>", "A"),
        ("<meta property=\"og:title\" content=A&amp;B>", "A&B"), ("< title>B</title><title>A</title>", "A"), ("<meta><meta content><meta =><title>A</title>", "A"),
    ])
    func mistakesAreReadAsBrowsersReadThem(html: String, title: String) throws {
        #expect(try facts(html).title == title)
    }

    @Test func aQuoteThatNeverClosesDoesNotTakeThePageAlong() throws {
        let html = "<head><meta name=\"a\" content=\"sem fim><title>A</title></head>" + String(repeating: "<p>texto</p>", count: 40_000)
        var head = PageHead()
        for start in stride(from: 0, to: html.utf8.count, by: 16_384) { head.add(Array(html.utf8.dropFirst(start).prefix(16_384))) }
        head.finish()
        #expect(head.title.map { String(decoding: $0, as: UTF8.self) } == "A")
    }

    /// The head of some is longer than the page.
    @Test func aBigHeadIsReadToItsEndAndNothingBeyondIt() {
        let script = "<script>" + String(repeating: "var a = '<meta>';\n", count: 40_000) + "</script>"
        let start = Array("<head><title>A</title>\(script)<meta property=\"og:title\" content=\"B\"></head><body>".utf8)
        var head = PageHead()
        for index in stride(from: 0, to: start.count, by: 16_384) {
            #expect(!head.isOver)
            head.add(start[index..<min(index + 16_384, start.count)])
        }
        #expect(head.isOver)
        #expect(head.meta["og:title"].map { String(decoding: $0, as: UTF8.self) } == "B")
        head.add("<meta property=\"og:description\" content=\"C\">".utf8)
        head.finish()
        #expect(head.meta["og:description"] == nil)
    }

    // MARK: Letters

    @Test(arguments: [
        ("&amp;", "e & você", "e &amp; você"), ("names", "Ação: “já” – só R$ 5 €", "A&ccedil;&atilde;o: &ldquo;j&aacute;&rdquo; &ndash; s&oacute; R$ 5 &euro;"),
        ("numbers", "Ana’s “café” – 1", "Ana&#8217;s &#x201C;caf&#xE9;&#x201d; &#150; 1"), ("no end", "Bed & Breakfast < 3", "Bed &amp Breakfast &lt 3"), ("twice", "D'Ávila & Cia", "D&amp;#39;&amp;Aacute;vila &amp;amp; Cia"),
        ("alone", "AT&T e R&D; &x; &;", "AT&T e R&D; &x; &;"), ("nothing", "a b", "a&#0; &#xFFFFFFFFFF;&#xD800;b"), ("emoji", "Bolo 🎂", "Bolo &#127874;"),
    ])
    func marksAreReadAsLetters(what: String, title: String, html: String) throws {
        #expect(try facts("<title>\(html)</title>").title == title, "\(what)")
    }

    @Test(arguments: [
        ("<meta charset=iso-8859-1>", nil), ("<meta http-equiv=\"Content-Type\" content=\"text/html; charset=windows-1252\">", nil), ("", "ISO-8859-1"), ("", nil), ("<meta charset=desconhecido>", nil),
    ] as [(String, String?)])
    func oldPagesInPortuguese(meta: String, header: String?) throws {
        let bytes = Array("<head>\(meta)<title>".utf8) + [0x50, 0xE3, 0x6F, 0x20, 0x96, 0x20, 0x93, 0x61, 0xE7, 0xE3, 0x6F, 0x94] + Array("</title></head>".utf8)
        #expect(try facts(bytes, charset: header).title == "Pão – “ação”")
    }

    @Test func aPageInAnotherAlphabet() throws {
        let russian = Array("<meta charset=\"windows-1251\"><title>".utf8) + [0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2] + Array("</title>".utf8)
        #expect(try facts(russian).title == "Привет")
        let japanese = Array("<title>".utf8) + [0x93, 0xFA, 0x96, 0x7B] + Array("</title>".utf8)
        #expect(try facts(japanese, charset: "Shift_JIS").title == "日本")
    }

    @Test func aPageInTwoBytesForEachLetter() throws {
        let html = "<html><head><title>Pão & água</title><meta property=\"og:image\" content=\"/a.png\"></head>"
        for (mark, encoding) in [([0xFF, 0xFE], String.Encoding.utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian)] as [([UInt8], String.Encoding)] {
            let page = try facts(mark + Array(try #require(html.data(using: encoding))))
            #expect(page.title == "Pão & água")
            #expect(page.pictures.count == 1)
        }
    }

    /// What the page says is often wrong, and a text cut in the middle of a letter still has all the others.
    @Test func whatReadsAsUTF8IsUTF8() throws {
        #expect(try facts("<meta charset=iso-8859-1><title>Pão</title>").title == "Pão")
        #expect(try facts(Array("<meta charset=utf-8><title>Pão e a".utf8) + [0xC3] + Array("</title>".utf8)).title == "Pão e a")
    }

    // MARK: Tricks

    @Test(arguments: [
        ("turned around", "exemplo.com gpj.exe", "exemplo.com \u{202E}gpj.exe\u{202C}"), ("isolated", "a b", "\u{2066}a\u{2069} \u{200F}b\u{061C}"), ("no place", "senha", "se\u{200B}n\u{FEFF}h\u{00AD}a\u{2060}"),
        ("lines", "a b c", "a\nb\u{2028}\tc\u{2029}"), ("controls", "a b", "a\u{7}\u{1B}\u{8}b"), ("tags", "oi", "oi\u{E0041}\u{E0042}"), ("fonts", "oi", "oi\u{F8FF}"), ("blank letters", "a b", "a \u{3164}\u{115F}b"),
        ("spaces", "a b", "\u{3000}a\u{A0}\u{2003} b "), ("persian", "می‌خواهم", "می‌خواهم"), ("family", "👩‍👩‍👧 ❤️", "👩‍👩‍👧 ❤️"),
    ])
    func aTitleIsOneLineThatStaysInItsPlace(what: String, title: String, written: String) throws {
        #expect(try facts("<title>\(written)</title>").title == title, "\(what)")
        let numbers = written.unicodeScalars.map { "&#\($0.value);" }.joined()
        #expect(try facts("<title>\(numbers)</title>").title == title, "\(what), by its numbers")
    }

    @Test func whatIsTooLongIsCut() throws {
        let page = try facts("<title>\(String(repeating: "palavra ", count: 200))</title><meta name=description content=\"\(String(repeating: "descrição ", count: 9_000))\">")
        #expect(page.title?.count ?? 0 <= PageFacts.longestTitle && page.title?.hasSuffix("…") == true)
        #expect(page.summary?.count ?? 0 <= PageFacts.longestSummary)
    }

    // MARK: Addresses

    @Test(arguments: [
        ("/a.png", "https://exemplo.com.br/a.png"), ("a.png", "https://exemplo.com.br/receitas/a.png"), ("../a.png", "https://exemplo.com.br/a.png"), ("//cdn.exemplo.com/a.png", "https://cdn.exemplo.com/a.png"),
        ("http://exemplo.com/a.png", "https://exemplo.com/a.png"), ("/foto do pão.png", "https://exemplo.com.br/foto%20do%20p%C3%A3o.png"), ("?id=1&amp;w=2", "https://exemplo.com.br/receitas/pao?id=1&w=2"),
        ("/_next/image?url=%2Fa.png&amp;amp;w=1200", "https://exemplo.com.br/_next/image?url=%2Fa.png&w=1200"),
    ])
    func thePictureIsFoundFromWhereThePageIs(written: String, address: String) throws {
        #expect(try facts("<title>A</title><meta property=og:image content=\"\(written)\">").pictures.map(\.url.absoluteString) == [address])
    }

    @Test(arguments: ["data:image/png;base64,iVBORw0KGgo=", "http://127.0.0.1/a.png", "https://10.0.0.1:8443/a.png", "http://roteador/a.png", "file:///etc/passwd", "javascript:alert(1)", "blob:https://exemplo.com/a", "  "])
    func aPictureInsideThisNetworkIsNotOne(written: String) throws {
        #expect(try facts("<title>A</title><meta property=og:image content=\"\(written)\">").pictures.isEmpty)
    }

    @Test func theSafeAddressComesFirstAndTheOneOfXIsTheOther() throws {
        let page = try facts("""
            <title>A</title><meta property="og:image" content="http://a.exemplo.com/1.png"><meta property="og:image:secure_url" content="https://a.exemplo.com/2.png">
            <meta name="twitter:image" content="https://a.exemplo.com/3.png"><link rel="image_src" href="https://a.exemplo.com/4.png">
            """)
        #expect(page.pictures.map(\.url.path) == ["/2.png", "/1.png"])
        #expect(try facts("<base href=\"https://cdn.exemplo.com/x/\"><title>A</title><link rel=image_src href=a.png>").pictures.map(\.url.absoluteString) == ["https://cdn.exemplo.com/x/a.png"])
    }

    // MARK: What is worth showing

    @Test(arguments: [
        ("Colinas | Revista", "Revista", "Colinas"), ("Colinas - Exemplo", nil, "Colinas"), ("Colinas – exemplo.com.br", nil, "Colinas"), ("Colinas · Parte 2 · Revista", "revista", "Colinas · Parte 2"),
        ("Revista | Colinas", "Revista", "Revista | Colinas"), ("Guarda-chuva", "chuva", "Guarda-chuva"), ("Colinas | Outra", "Revista", "Colinas | Outra"),
    ] as [(String, String?, String)])
    func theSiteIsNotSaidTwice(written: String, site: String?, title: String) throws {
        #expect(try facts("<title>\(written)</title>" + (site.map { "<meta property=og:site_name content=\"\($0)\">" } ?? "")).title == title)
    }

    /// What answers who did not sign in is the front door of the site, and the link says more than that.
    @Test(arguments: [
        ("https://linear.app/nocthly/issue/NOC-142/painel", "<title>Linear</title>"), ("https://x.com/exemplo/status/1790000000000000000", "<title>X</title>"),
        ("https://www.reddit.com/r/cafe/comments/1abcde/moedor", "<title>Reddit</title>"),
        ("https://trabalho.exemplo.com/equipe/plano", "<meta property=og:site_name content=Trabalho><meta property=og:url content=\"https://trabalho.exemplo.com\"><title>Trabalho | Onde a equipe se encontra</title><meta property=og:image content=/capa.png>"),
    ])
    func theFrontDoorOfASiteSaysNothingAboutAPage(asked: String, html: String) throws {
        #expect(try facts(html, asked: asked) == PageFacts())
    }

    @Test func theFrontDoorIsWorthShowingWhenItIsWhatWasCopied() throws {
        let page = try facts("<title>Norte</title><meta property=og:url content=\"https://norte.com.br/\"><meta property=og:description content=\"Mapas para caminhar\">", asked: "https://norte.com.br")
        #expect(page.title == "Norte")
        #expect(page.summary == "Mapas para caminhar")
    }

    @Test func aSummaryThatRepeatsTheTitleIsNotOne() throws {
        #expect(try facts("<title>Colinas</title><meta name=description content=Colinas>").summary == nil)
    }

    /// Each open tag would be read to the end of the page, again and again.
    @Test(.timeLimit(.minutes(1))) func tagsThatNeverEndDoNotTakeForever() {
        for piece in ["<a ", "<title>", "<a x='", "<p "] {
            var head = PageHead()
            let page = Array(String(repeating: piece, count: 1_000_000 / piece.utf8.count).utf8)
            for start in stride(from: 0, to: page.count, by: 16_384) { head.add(page[start..<min(start + 16_384, page.count)]) }
            head.finish()
        }
    }
}
