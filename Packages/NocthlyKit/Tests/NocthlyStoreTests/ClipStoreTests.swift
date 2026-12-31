import Foundation
import GRDB
import NocthlyCore
import Testing
@testable import NocthlyStore

struct ClipStoreTests {
    let app: TemporaryFolder
    let database: NocthlyDatabase
    let store: ClipStore

    init() throws {
        app = try TemporaryFolder()
        database = try NocthlyDatabase(folder: app.url)
        store = ClipStore(database: database)
    }

    private func payload(_ data: Data, type: String = "public.utf8-plain-text") -> ClipPayload {
        ClipPayload(items: [.init(representations: [.init(type: type, data: data)])])
    }

    @discardableResult
    private func copy(_ text: String, kind: Clip.Kind = .text, app: String = "Mail", ago: TimeInterval = 0, pinned: Bool = false) async throws -> Clip {
        try await store.save(
            Clip(kind: kind, text: text, source: .init(bundleID: "test.\(app)", name: app), copiedAt: Date(timeIntervalSinceReferenceDate: 1_000_000 - ago), isPinned: pinned),
            payload: payload(Data(text.utf8))
        )
    }

    private func files() -> [String] {
        (try? FileManager.default.subpathsOfDirectory(atPath: database.clipsFolder.path)) ?? []
    }

    @Test func comesBackWithEverythingItHad() async throws {
        let content = ClipPayload(items: [
            .init(representations: [.init(type: "public.rtf", data: Data("{\\rtf1}".utf8)), .init(type: "public.utf8-plain-text", data: Data("oi".utf8))]),
            .init(representations: [.init(type: "public.utf8-plain-text", data: Data("tchau".utf8))]),
        ])
        let clip = Clip(
            kind: .link, text: "https://example.com", title: "Exemplo", source: .init(bundleID: "a.b", name: "B"),
            copiedAt: Date(timeIntervalSinceReferenceDate: 5), hasFormatting: true, byteCount: 14
        )
        #expect(try await store.save(clip, payload: content) == clip)
        #expect(try await store.clip(id: clip.id) == clip)
        #expect(try await store.payload(of: clip.id) == content)
        #expect(files().isEmpty)
    }

    @Test func anImageAndWhatIsHeavyAreFilesThatGoWithTheClip() async throws {
        let picture = Data(repeating: 7, count: 200), heavy = Data(repeating: 9, count: ClipStore.inlineLimit + 1)
        let content = ClipPayload(items: [.init(representations: [.init(type: "public.png", data: picture), .init(type: "public.tiff", data: heavy)])])
        let clip = try await store.save(Clip(kind: .image, pixelWidth: 10, pixelHeight: 20), payload: content)
        #expect(try await store.payload(of: clip.id) == content)
        let url = try #require(store.imageURL(for: clip.id))
        #expect(try Data(contentsOf: url) == picture)
        try await store.delete(id: clip.id)
        #expect(files().isEmpty)
        #expect(store.imageURL(for: clip.id) == nil)
    }

    @Test func copyingAgainBringsTheOldOneToTheTop() async throws {
        let first = try await copy("primeiro", ago: 100, pinned: true)
        try await copy("segundo", ago: 50)
        let again = try await copy("primeiro", app: "Safari")
        #expect(again.id == first.id)
        #expect(again.isPinned)
        #expect(again.source?.name == "Safari")
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).map(\.text) == ["primeiro", "segundo"])
    }

    @Test func longTextsThatOnlyBeginTheSameAreDifferent() async throws {
        let start = String(repeating: "linha de um relatório\n", count: 5_000)
        for end in ["um", "dois", "um"] {
            try await store.save(Clip(kind: .text, text: String(start.prefix(100_000))), payload: payload(Data((start + end).utf8)))
        }
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).count == 2)
    }

    @Test func differentImagesAreNotTheSame() async throws {
        for byte in UInt8(0)..<3 { try await store.save(Clip(kind: .image), payload: payload(Data(repeating: byte, count: 9), type: "public.png")) }
        try await store.save(Clip(kind: .image), payload: payload(Data(repeating: 0, count: 10), type: "public.png"))
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).count == 4)
    }

    @Test func findsByTextByAppAndByKind() async throws {
        try await copy("Reunião na segunda", app: "Mail")
        try await copy("https://example.com/reuniao", kind: .link, app: "Safari")
        try await copy("Bolo 🎂 de cenoura", app: "Notas")
        func find(_ query: String, _ kind: Clip.Kind? = nil) async throws -> [String] {
            try await store.clips(matching: query, kind: kind, limit: 10).map(\.text)
        }
        #expect(try await find("reuniao").count == 2)
        #expect(try await find("reuniao", .link) == ["https://example.com/reuniao"])
        #expect(try await find("safari") == ["https://example.com/reuniao"])
        #expect(try await find("🎂") == ["Bolo 🎂 de cenoura"])
        #expect(try await find("nada disso").isEmpty)
        #expect(try await find("\u{1}").isEmpty)
        #expect(try await find("  ").count == 3)
        #expect(try await store.kinds() == [.text, .link])
    }

    @Test func forgetsWhatIsOldOrTooMuchButNeverWhatIsPinned() async throws {
        try await copy("fixado", ago: 9_000, pinned: true)
        try await copy("velho", ago: 5_000)
        for number in 1...4 { try await copy("novo \(number)", ago: Double(number)) }
        try await store.prune(copiedBefore: Date(timeIntervalSinceReferenceDate: 1_000_000 - 1_000), keeping: 3)
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).map(\.text) == ["fixado", "novo 1", "novo 2", "novo 3"])
        try await store.prune(copiedBefore: nil, keeping: 1)
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).map(\.text) == ["fixado", "novo 1"])
        // What was forgotten is not in the search either.
        #expect(try await store.clips(matching: "velho", kind: nil, limit: 10).isEmpty)
    }

    /// The clipboard is read again and again, and the person may copy the same thing in a hurry.
    @Test func theSameThingCopiedTwiceAtOnceIsOneClip() async throws {
        let saved = try await withThrowingTaskGroup(of: UUID.self) { group in
            for _ in 0..<8 {
                group.addTask { try await store.save(Clip(kind: .image), payload: payload(Data(repeating: 3, count: 90), type: "public.png")).id }
            }
            return try await group.reduce(into: Set<UUID>()) { $0.insert($1) }
        }
        #expect(saved.count == 1)
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).count == 1)
        #expect(files().count == 2, "its folder and its image")
    }

    @Test func onlyThePersonCanReadTheFiles() async throws {
        let heavy = Data(repeating: 9, count: ClipStore.inlineLimit + 1)
        try await store.save(Clip(kind: .image), payload: ClipPayload(items: [.init(representations: [
            .init(type: "public.png", data: pngBytes), .init(type: "public.tiff", data: heavy),
        ])]))
        #expect(try permissions(of: database.clipsFolder) == 0o700)
        let modes = try Dictionary(grouping: files()) { try permissions(of: database.clipsFolder.appending(path: $0)) }.mapValues(\.count)
        #expect(modes == [0o700: 1, 0o600: 2])
        // The texts are in there.
        for suffix in ["", "-wal", "-shm"] { #expect(try permissions(of: app.url.appending(path: NocthlyDatabase.fileName + suffix)) == 0o600) }
    }

    @Test func copiedAgainWithOtherFormatsLeavesNothingOfTheOldOnes() async throws {
        let plain = ClipPayload.Representation(type: "public.utf8-plain-text", data: Data("igual".utf8))
        func rich(_ byte: UInt8) -> ClipPayload {
            ClipPayload(items: [.init(representations: [.init(type: "public.rtf", data: Data(repeating: byte, count: ClipStore.inlineLimit + 1)), plain])])
        }
        let clip = try await store.save(Clip(kind: .text, text: "igual", hasFormatting: true), payload: rich(1))
        try await store.save(Clip(kind: .text, text: "igual", hasFormatting: true), payload: rich(2))
        #expect(try await store.payload(of: clip.id) == rich(2))
        #expect(files().count == 2, "its folder and the new file")
        try await store.save(Clip(kind: .text, text: "igual"), payload: ClipPayload(items: [.init(representations: [plain])]))
        #expect(try await store.payload(of: clip.id)?.items == [.init(representations: [plain])])
        #expect(files().isEmpty)
    }

    @Test func aSaveThatFailsLeavesNoFile() async throws {
        try await database.write([]) { try $0.execute(sql: "CREATE TRIGGER full BEFORE INSERT ON clip BEGIN SELECT raise(ABORT, 'full'); END") }
        await #expect(throws: StoreError.self) { try await store.save(Clip(kind: .image), payload: payload(pngBytes, type: "public.png")) }
        #expect(files().isEmpty)
    }

    /// More than sixty times, because SQLite's own way to tidy the index stops working then.
    @Test func nothingOfADeletedOneCanBeRead() async throws {
        try await copy("fica guardado")
        func stored() throws -> Data {
            try ["", "-wal"].reduce(into: Data()) { $0.append(try Data(contentsOf: app.url.appending(path: NocthlyDatabase.fileName + $1))) }
        }
        for number in 0..<70 {
            let clip = try await copy("correcthorse battery \(number)", app: "Cofre")
            if number == 0 { #expect(try stored().range(of: Data("correcthorse".utf8)) != nil) }
            try await store.delete(id: clip.id)
        }
        // The index leaves out what two words have in common, so an end is looked for too.
        for word in ["correcthorse", "orrecthorse", "attery", "ofre"] { #expect(try stored().range(of: Data(word.utf8)) == nil, "\(word)") }
        #expect(try await store.clips(matching: "guardado", kind: nil, limit: 5).count == 1)
        try await database.write([]) { try $0.execute(sql: "INSERT INTO clip_search(clip_search, rank) VALUES ('integrity-check', 1)") }
    }

    @Test(arguments: [
        ("\"", ["diz \"oi\" => C++"]), ("\"oi\"", ["diz \"oi\" => C++"]), ("\"oi", ["diz \"oi\" => C++"]), ("=>", ["diz \"oi\" => C++"]),
        ("*", ["5 * 3 = {x}"]), ("5 *", ["5 * 3 = {x}"]), ("5 {", ["5 * 3 = {x}"]), ("{", ["5 * 3 = {x}"]), ("{x}", ["5 * 3 = {x}"]), ("*5", ["5 * 3 = {x}"]),
        ("a", ["AÇÃO", "a"]), ("acao", ["AÇÃO"]), ("ação", ["AÇÃO"]), ("ç", ["diz \"oi\" => C++"]), ("🎂", ["receita"]), ("bolo 🎂", ["receita"]),
        ("NEAR(a b)", []), ("a OR 5", []), ("text:oi", []), ("%", []), ("' OR 1=1 --", []),
    ] as [(String, [String])])
    func whateverIsTypedIsJustWords(query: String, texts: [String]) async throws {
        for text in ["a", "AÇÃO", "diz \"oi\" => C++", "5 * 3 = {x}"] { try await copy(text) }
        try await store.save(Clip(kind: .link, text: "receita", title: "Bolo 🎂"), payload: payload(Data("receita".utf8)))
        #expect(Set(try await store.clips(matching: query, kind: nil, limit: 10).map(\.text)) == Set(texts))
    }

    @Test func pinnedOnesDoNotTakeThePlaceOfOthers() async throws {
        for number in 1...3 { try await copy("fixado \(number)", ago: Double(number), pinned: true) }
        for number in 1...3 { try await copy("solto \(number)", ago: 10 + Double(number)) }
        try await store.prune(copiedBefore: nil, keeping: 2)
        #expect(try await store.clips(matching: "", kind: nil, limit: 10).map(\.text) == ["fixado 1", "fixado 2", "fixado 3", "solto 1", "solto 2"])
        let changes = store.changes()
        try await store.prune(copiedBefore: .distantPast, keeping: 2)
        #expect(await !receivesChange(changes))
    }

    /// With thousands of them no question goes through the whole table or puts all of it in order.
    @Test func everyQuestionHasItsIndex() async throws {
        func plan(_ search: String, _ kind: Clip.Kind? = nil) async throws -> String {
            let request = ClipStore.request(SearchQuery(search), kind: kind, limit: 9)
            return try await database.plan(request.sql, request.arguments)
        }
        let (all, links, word) = (try await plan(""), try await plan("", .link), try await plan("a"))
        #expect(all.contains("USING INDEX clip_order") && !all.contains("TEMP B-TREE"))
        #expect(links.contains("SEARCH clip USING INDEX clip_kind (kind=?") && !links.contains("TEMP B-TREE"))
        #expect(word.contains("SEARCH clip USING INTEGER PRIMARY KEY"))
        #expect(try await database.plan("SELECT DISTINCT kind FROM clip").contains("USING COVERING INDEX clip_kind"))
        let old = try await database.plan(ClipStore.old, [0, 9])
        #expect(old.contains("SEARCH clip USING INDEX clip_order (isPinned=?)") && !old.contains("TEMP B-TREE"))
    }

    // MARK: Links

    private let page = LinkPreview(title: "Pão de fermentação natural", summary: "Do começo ao fim", siteName: "Exemplo")

    @Test func whatASiteSaysOfALinkStaysWithTheClipAndLeavesWithIt() async throws {
        let link = try await copy("https://example.com/pao", kind: .link), other = try await copy("https://example.com/bolo", kind: .link)
        let kept = try #require(try await store.save(page, picture: pngBytes, of: link.id))
        #expect(try Data(contentsOf: try #require(kept.imageURL)) == pngBytes)
        #expect(try await store.previews(of: [link.id, other.id]) == [link.id: kept])
        #expect(try await store.previews(of: []).isEmpty)
        #expect(try permissions(of: try #require(kept.imageURL)) == 0o600)
        try await store.delete(id: link.id)
        #expect(files().isEmpty)
        #expect(try await store.previews(of: [link.id]).isEmpty)
        #expect(try await database.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM link_preview") } == 0)
    }

    @Test func aSiteWithNothingToSayIsRemembered() async throws {
        let link = try await copy("https://example.com", kind: .link)
        #expect(try await store.save(LinkPreview(), picture: nil, of: link.id) == LinkPreview())
        #expect(try await store.previews(of: [link.id]) == [link.id: LinkPreview()])
        #expect(files().isEmpty)
    }

    /// The clip may have been erased while its site was answering.
    @Test func nothingIsKeptOfAClipThatIsGone() async throws {
        let link = try await copy("https://example.com", kind: .link)
        try await store.delete(id: link.id)
        #expect(try await store.save(page, picture: pngBytes, of: link.id) == nil)
        #expect(files().isEmpty)
    }

    @Test func copyingALinkAgainKeepsItsPictureAndItsTitle() async throws {
        let link = try await copy("https://example.com/pao", kind: .link)
        let kept = try await store.save(page, picture: pngBytes, of: link.id)
        let again = try await copy("https://example.com/pao", kind: .link)
        #expect(again.title == page.title)
        #expect(try await store.previews(of: [link.id])[link.id] == kept)
        #expect(files().count == 2, "its folder and its picture")
    }

    @Test func aLinkIsFoundByTheTitleOfItsPageUnlessTheAppSaidOne() async throws {
        let plain = try await copy("https://example.com/1", kind: .link)
        let named = try await store.save(Clip(kind: .link, text: "https://example.com/2", title: "Do app"), payload: payload(Data("2".utf8)))
        let changes = store.changes()
        for clip in [plain, named] { try await store.save(page, picture: nil, of: clip.id) }
        #expect(try await store.clips(matching: "fermentacao", kind: nil, limit: 5).map(\.id) == [plain.id])
        #expect(try await store.clip(id: named.id)?.title == "Do app")
        #expect(await !receivesChange(changes), "the list is the same")
    }

    @Test func aPictureLeftOutOfABackupIsOnlyMissing() async throws {
        let link = try await copy("https://example.com/pao", kind: .link)
        try await store.save(page, picture: pngBytes, of: link.id)
        try FileManager.default.removeItem(at: database.clipsFolder)
        #expect(try await store.removeLeftovers() == 0)
        #expect(try await store.previews(of: [link.id]) == [link.id: page])
    }

    @Test func aPreviewThatCannotBeWrittenLeavesNoFile() async throws {
        let link = try await copy("https://example.com/pao", kind: .link)
        try await database.write([]) { try $0.execute(sql: "CREATE TRIGGER full BEFORE INSERT ON link_preview BEGIN SELECT raise(ABORT, 'full'); END") }
        await #expect(throws: StoreError.self) { try await store.save(page, picture: pngBytes, of: link.id) }
        #expect(files().filter { $0.hasSuffix(ClipStore.previewName) }.isEmpty)
    }

    // MARK: After a crash

    @Test func aFolderWithoutAClipIsRemovedAndTheOthersStay() async throws {
        let clip = try await store.save(Clip(kind: .image), payload: payload(Data(repeating: 1, count: 9), type: "public.png"))
        let lost = database.clipsFolder.appending(path: UUID().uuidString.lowercased())
        try FileManager.default.createDirectory(at: lost, withIntermediateDirectories: true)
        // Right after it happened, and even while a damaged database waits for somebody to look at it.
        try app.write("x", to: "damaged-1-\(NocthlyDatabase.fileName)")
        #expect(try await database.removeOrphanedFiles() == 1)
        #expect(!FileManager.default.fileExists(atPath: lost.path))
        #expect(store.imageURL(for: clip.id) != nil)
    }

    /// A backup leaves the files of what is not pinned out.
    @Test func whatLostItsFilesIsStillPastedAsFarAsPossible() async throws {
        let plain = ClipPayload.Representation(type: "public.utf8-plain-text", data: Data("oi".utf8))
        let heavy = ClipPayload.Representation(type: "public.rtf", data: Data(repeating: 9, count: ClipStore.inlineLimit + 1))
        let text = try await store.save(Clip(kind: .text, text: "oi"), payload: ClipPayload(items: [.init(representations: [heavy, plain])]))
        let image = try await store.save(Clip(kind: .image), payload: payload(pngBytes, type: "public.png"))
        try FileManager.default.removeItem(at: database.clipsFolder)
        #expect(try await store.payload(of: text.id)?.items == [.init(representations: [plain])])
        #expect(try await store.payload(of: image.id) == nil)
        #expect(try await store.removeLeftovers() == 1)
        #expect(try await store.clips(matching: "", kind: nil, limit: 5) == [text])
    }

    #if os(macOS)
    @Test func backupsTakeWhatIsPinned() async throws {
        let clip = try await store.save(Clip(kind: .image), payload: payload(pngBytes, type: "public.png"))
        func isLeftOut() throws -> Bool? {
            let folder = try #require(store.imageURL(for: clip.id)).deletingLastPathComponent().path
            return try URL(filePath: folder).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        #expect(try isLeftOut() == true)
        try await store.setPinned(true, id: clip.id)
        #expect(try isLeftOut() == false)
        try await store.setPinned(false, id: clip.id)
        #expect(try isLeftOut() == true)
    }
    #endif
}
