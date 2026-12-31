import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct ClipStoreTests {
    let database: NocthlyDatabase
    let store: ClipStore

    init() throws {
        database = try .inMemory()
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

    @Test func aFolderWithoutAClipIsRemovedAndTheOthersStay() async throws {
        let clip = try await store.save(Clip(kind: .image), payload: payload(Data(repeating: 1, count: 9), type: "public.png"))
        let lost = database.clipsFolder.appending(path: UUID().uuidString.lowercased())
        try FileManager.default.createDirectory(at: lost, withIntermediateDirectories: true)
        #expect(try await store.removeOrphanedFolders(olderThan: -10) == 1)
        #expect(!FileManager.default.fileExists(atPath: lost.path))
        #expect(store.imageURL(for: clip.id) != nil)
    }
}
