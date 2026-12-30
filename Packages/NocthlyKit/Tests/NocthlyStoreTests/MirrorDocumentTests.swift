import Foundation
import Testing
@testable import NocthlyStore

struct MirrorDocumentTests {
    let id = UUID()

    @Test(arguments: ["", "uma linha", "com fim\n", "\n\ncom começo", "---\nregra no começo", "a\u{2028}b", "# T\n\n```\n---\n```"])
    func bodiesSurviveTheRoundTrip(body: String) throws {
        let parsed = try #require(MirrorDocument(parsing: MirrorDocument(id: id, body: body).text))
        #expect(parsed.id == id)
        #expect(parsed.body == body)
    }

    @Test func keepsWhatOtherAppsWroteInTheFrontMatter() throws {
        let text = "---\ntags: [a, b]\nnocthly_id: \"\(id.uuidString.lowercased())\"   # não mexer\naliases:\n  - Plano\n---\ncorpo\n"
        var document = try #require(MirrorDocument(parsing: text))
        #expect(document.id == id)
        document.body = "novo"
        #expect(document.text == text.replacingOccurrences(of: "corpo", with: "novo"))
    }

    @Test func readsFilesFromOtherSystems() throws {
        let text = "\u{FEFF}---\r\nnocthly_id: \(id.uuidString)\r\n---\r\num\r\ndois\r\n"
        #expect(try #require(MirrorDocument(parsing: text)).body == "um\ndois")
    }

    @Test(arguments: [
        "", "sem cabeçalho", "---\ntitle: x\n---\ncorpo", "---\nnocthly_id: não-é-id\n---\n", "texto\n---\nnocthly_id: 5F0C1B5E-5B0B-4E0C-9D0B-0C1B5E5F0C1B\n---",
        "---\nnocthly_id: 5F0C1B5E-5B0B-4E0C-9D0B-0C1B5E5F0C1B\nsem fim",
    ])
    func ignoresFilesWithoutAnID(text: String) {
        #expect(MirrorDocument(parsing: text) == nil)
    }

    @Test func fingerprintsIgnoreOnlyInvisibleDifferences() {
        let base = MirrorDocument.fingerprint(of: "um\ndois")
        for same in ["um\r\ndois", "um\ndois\n\n", "\num\ndois"] { #expect(MirrorDocument.fingerprint(of: same) == base) }
        for other in ["um dois", "um\n\ndois", "umdois", "um\ndois "] { #expect(MirrorDocument.fingerprint(of: other) != base) }
    }
}
