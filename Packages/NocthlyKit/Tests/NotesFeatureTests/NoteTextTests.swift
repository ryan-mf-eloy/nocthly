import Foundation
import NocthlyCore
@testable import NotesFeature
import Testing

@Suite struct HeadlineTests {
    @Test(arguments: [
        ("# Metas da semana\n\n- [ ] Fechar contrato", "Metas da semana", "Fechar contrato"),
        ("\n\n  Sem marca nenhuma  \n\nsegunda", "Sem marca nenhuma", "segunda"),
        ("- [x] **Pronto** e `testado`\n---\n1. Um", "Pronto e testado", "Um"),
        ("> Citação de [alguém](https://example.com/a_(b))\n![foto](Attachments/a.png)", "Citação de alguém", "foto"),
        ("Ver [[Metas da semana|as metas]] e [[Plano]]\nsnake_case e 2 * 3", "Ver as metas e Plano", "snake_case e 2 * 3"),
        ("```swift\nlet a = 1\n```", "let a = 1", ""),
        ("#hashtag não é título", "#hashtag não é título", ""),
        ("| Nome | Valor |\n|---|---|\n| a | 1 |", "Nome   Valor", "a   1"),
    ])
    func readsTitleAndFirstLine(body: String, title: String, excerpt: String) {
        let headline = NoteHeadline(body)
        #expect(headline.title == title)
        #expect(headline.excerpt == excerpt)
    }

    @Test(arguments: ["", " \n\t\n", "---\n***"])
    func hasNoTitleWithoutWords(body: String) {
        #expect(NoteHeadline(body).title == nil)
        #expect(NoteHeadline(body).excerpt.isEmpty)
    }

    /// The other screens show `Note.title`.
    @Test(arguments: ["# Checklist\ntexto", "Uma linha", "- [ ] Tarefa", "> Citação"])
    func agreesWithTheTitleOfTheRestOfTheApp(body: String) {
        #expect(NoteHeadline(body).title == Note(body: body).title)
    }

    @Test func readsTheFirstAndTheLastLineOfATextBeingWritten() {
        let text = "## Resumo\n\n- **um**\n- dois\n\n"
        #expect(PlainLine.first(of: text) == "Resumo")
        #expect(PlainLine.last(of: text) == "dois")
        #expect(PlainLine.last(of: "\n ") == nil)
    }

    @Test func onlyReadsTheStartOfAVeryLongLine() {
        #expect(NoteHeadline(String(repeating: "a", count: 100_000)).title?.count == PlainLine.limit)
    }

    @Test(arguments: [
        ("", 0), ("# Título\n\n- [ ] uma tarefa — já feita", 5), ("d'água e pré-venda", 3), ("1.0 e 2", 3), ("** - > ---", 0),
    ])
    func countsWordsAndNotMarks(text: String, count: Int) {
        #expect(WordCount.count(text) == count)
    }
}

@Suite struct NoteSearchTextTests {
    @Test func findsTermsIgnoringCaseAndAccents() {
        let text = "Reunião de lançamento. A REUNIAO foi longa."
        let found = NoteSearchText.matches(of: NoteSearchText.terms(in: " reuniao  LANCA "), in: text).map { String(text[$0]) }
        #expect(found == ["Reunião", "lança", "REUNIAO"])
    }

    @Test func joinsOverlappingMatches() {
        let text = "lançamento"
        let found = NoteSearchText.matches(of: ["lança", "çamento", "ç"], in: text).map { String(text[$0]) }
        #expect(found == ["lançamento"])
    }

    @Test func usesTheFragmentOfTheRepositoryWhenItHasTheMatch() {
        #expect(NoteSearchText.excerpt(for: ["beta"], snippet: "O beta\natrasou", body: "") == "O beta atrasou")
    }

    @Test func looksInTheNoteWhenTheFragmentMissesTheMatch() {
        let body = "# Plano\n\nPrimeira linha\n- [ ] Enviar o **beta** na terça"
        #expect(NoteSearchText.excerpt(for: ["beta"], snippet: "Primeira linha", body: body) == "Enviar o beta na terça")
    }

    @Test func hasNoFragmentWhenOnlyTheTitleMatches() {
        #expect(NoteSearchText.excerpt(for: ["plano"], snippet: "", body: "# Plano\noutra coisa").isEmpty)
    }

    @Test func startsALongFragmentNearTheMatch() {
        let line = "Uma frase bem comprida que só chega ao ponto importante no final, quando fala do beta"
        let excerpt = NoteSearchText.excerpt(for: ["beta"], snippet: line, body: "")
        #expect(excerpt.hasPrefix("…"))
        #expect(excerpt.hasSuffix("beta"))
        #expect(excerpt.count < 30)
    }
}

@Suite struct NoteDatesTests {
    private let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        return calendar
    }()
    /// 15 January 2027, 10:42 in São Paulo.
    private let now = Date(timeIntervalSince1970: 1_800_020_520)

    private func short(_ age: TimeInterval) -> String {
        NoteDates.short(now.addingTimeInterval(-age), now: now, calendar: calendar)
    }

    @Test func getsLessPreciseWithTime() {
        #expect(short(5) == L("agora", "now"))
        #expect(short(-20) == L("agora", "now"))
        #expect(short(60) == "1 min")
        #expect(short(59 * 60) == "59 min")
        #expect(short(3 * 3600) == "3 h")
        #expect(short(12 * 3600) == L("ontem", "yesterday"))
        #expect(short(3 * day) == L("ter", "Tue"))
        #expect(short(6 * day) == L("sáb", "Sat"))
        #expect(short(7 * day) == L("8 jan", "Jan 8"))
        #expect(short(40 * day) == L("6 dez 2026", "Dec 6, 2026"))
    }

    @Test func aFileFromTheFutureShowsItsDate() {
        #expect(short(-3 * day) == L("18 jan", "Jan 18"))
    }

    @Test func readsAsASentence() {
        #expect(NoteDates.edited(now.addingTimeInterval(-300), now: now, calendar: calendar) == L("Editada há 5 min", "Edited 5 min ago"))
        #expect(NoteDates.edited(now.addingTimeInterval(-3 * day), now: now, calendar: calendar) == L("Editada em 12 jan", "Edited Jan 12"))
    }
}

@Suite struct NoteShapeTests {
    @Test func onlyWideTablesAndLongCodeNeedTheWidth() {
        let long = String(repeating: "palavra ", count: 40)
        #expect(!NoteShape.needsWidth("# Título\n\(long)\n- [ ] item | com barra"))
        #expect(!NoteShape.needsWidth("| a | b |\n|--|--|\n| 1 | 2 |"))
        #expect(NoteShape.needsWidth("texto\n| a | b | c |\n|--|--|--|"))
        #expect(!NoteShape.needsWidth("```\nlet a = 1\n```\n\(long)"))
        #expect(NoteShape.needsWidth("```swift\n\(long)\n```"))
    }
}

@Suite struct NoteLinkTests {
    private let items = [
        note("# Metas da semana", age: 100), note("# Plano", age: 500), note("Plano de março", age: 50), note("# C# para iniciantes", age: 900),
        note("# plano\nmais novo", age: 10), note("# Ações do *planejamento*", age: 5),
    ].map { NoteItem($0) }

    @Test(arguments: [
        ("metas DA semana", "# Metas da semana"), ("Plano", "# plano\nmais novo"), ("Plano#Riscos|os riscos", "# plano\nmais novo"),
        ("C# para iniciantes", "# C# para iniciantes"), ("acoes do planejamento", "# Ações do *planejamento*"),
    ])
    func findsTheNote(link: String, body: String) {
        #expect(NoteLink(link).target(in: items)?.body == body)
    }

    @Test func leadsNowhereWhenNoTitleMatches() {
        #expect(NoteLink("Plan").target(in: items) == nil)
        #expect(NoteLink("").target(in: items) == nil)
    }

    @Test(arguments: [("Ideias|minhas ideias", "# Ideias\n\n"), ("Ideias#Depois", "# Ideias\n\n"), ("C# avançado", "# C# avançado\n\n")])
    func givesTheNewNoteItsTitle(link: String, body: String) {
        #expect(NoteLink(link).newBody == body)
    }

    @Test @MainActor func suggestsTitlesThatStartWithTheTextFirst() {
        let titles = NoteLink.suggestions(for: "PLAN", in: items, now: start).map(\.title)
        #expect(titles == ["plano", "Plano de março", "Plano", "Ações do planejamento"])
    }

    @Test @MainActor func suggestsTheMostRecentBeforeAnythingIsTyped() {
        #expect(NoteLink.suggestions(for: "", in: items, now: start, limit: 2).map(\.title) == ["Ações do planejamento", "plano"])
    }
}

@Suite struct NoteImageTypeTests {
    @Test(arguments: [
        ([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A], "image/png"), ([0xFF, 0xD8, 0xFF, 0xE0], "image/jpeg"), ([0x4D, 0x4D, 0x00, 0x2A], "image/tiff"),
        (Array("RIFF1234WEBP".utf8), "image/webp"), ([0, 0, 0, 0x18] + Array("ftypheic".utf8), "image/heic"), (Array("GIF89a".utf8), "image/gif"),
    ] as [([UInt8], String)])
    func recognizesTheFormat(bytes: [UInt8], type: String) {
        #expect(NoteImageType.mimeType(of: Data(bytes)) == type)
    }

    @Test(arguments: ["", "%PDF-1.7 texto", "<svg xmlns=\"\">", "RIFF1234WAVE"])
    func refusesTheRest(text: String) {
        #expect(NoteImageType.mimeType(of: Data(text.utf8)) == nil)
    }
}
