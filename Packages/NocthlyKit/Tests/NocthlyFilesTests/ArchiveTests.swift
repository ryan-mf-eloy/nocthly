import Foundation
import NocthlyCore
import Testing
@testable import NocthlyFiles

struct ArchiveTests {
    // Written by zlib: a text with codes of its own, one with the fixed codes and one stored.
    private let dynamic = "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"
    private let fixed = "8885vFBHIR+JzC3NS8kHAA=="
    private let stored = "AQ8A8P9zdG9yZWQgYXMgaXQgaXM="

    private func open(_ base64: String, limit: Int = 1_000_000) throws -> (bytes: [UInt8], isWhole: Bool) {
        try Inflate.expand([UInt8](data(base64))[...], limit: limit)
    }

    @Test func opensEveryKindOfBlock() throws {
        #expect(try String(decoding: open(fixed).bytes, as: UTF8.self) == "Olá, olá, olá, mundo")
        #expect(try String(decoding: open(stored).bytes, as: UTF8.self) == "stored as it is")
        let text = try String(decoding: open(dynamic).bytes, as: UTF8.self)
        #expect(text == (0..<400).map { "Linha \($0): o relatório de março tem \($0 * 7 % 13) páginas e \($0 * $0 % 97) tabelas.\n" }.joined())
    }

    /// A small file that unfolds into a lot more stops where it is told.
    @Test func stopsAtTheLimit() throws {
        let part = try open(dynamic, limit: 1000)
        #expect(part.bytes.count == 1000)
        #expect(!part.isWhole)
        #expect(try open(stored, limit: 6).bytes == Array("stored".utf8))
    }

    @Test func refusesWhatIsBroken() throws {
        let whole = try [UInt8](data(dynamic))
        #expect(throws: FileReadingError.damaged) { try Inflate.expand(whole[..<(whole.count / 2)], limit: 1_000_000) }
        #expect(throws: FileReadingError.damaged) { try Inflate.expand([0x07][...], limit: 10) }
        #expect(throws: FileReadingError.damaged) { try Inflate.expand([][...], limit: 10) }
        // Whatever the bytes are, it ends: with an error or with something, never outside of them.
        var random = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var bytes = whole
            for _ in 0..<4 { bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(in: 0...255, using: &random) }
            #expect((try? Inflate.expand(bytes[...], limit: 50_000).bytes.count) ?? 0 <= 50_000)
        }
    }

    @Test func readsEntriesByNameInAnyCase() throws {
        var zip = ZipBuilder(["Word/Document.xml": "text", "b": ""])
        zip.entries.append(.init(name: "squeezed", data: try data(fixed), method: 8, claimedSize: 23))
        let archive = try ZipArchive(zip.data)
        #expect(archive.entries.count == 3)
        #expect(try archive.read("word/document.xml", limit: 100)?.bytes == Array("text".utf8))
        #expect(try archive.read("squeezed", limit: 100)?.bytes == Array("Olá, olá, olá, mundo".utf8))
        #expect(try archive.read("other", limit: 100) == nil)
        #expect(try archive.read("word/document.xml", limit: 2)?.isWhole == false)
    }

    @Test func refusesArchivesThatLie() throws {
        let whole = ZipBuilder(["a": "text"]).data
        #expect(throws: FileReadingError.damaged) { try ZipArchive(Data("PK".utf8)) }
        #expect(throws: FileReadingError.damaged) { try ZipArchive(whole.prefix(whole.count - 8)) }
        var locked = ZipBuilder(["a": "text"])
        locked.entries[0].flags = 1
        #expect(throws: FileReadingError.locked) { try ZipArchive(locked.data).read("a", limit: 10) }
        var unknown = ZipBuilder(["a": "text"])
        unknown.entries[0].method = 14
        #expect(throws: FileReadingError.damaged) { try ZipArchive(unknown.data).read("a", limit: 10) }
        for position in 0..<whole.count {
            var bytes = whole
            bytes[position] = 0xFF
            if let archive = try? ZipArchive(bytes) { _ = try? archive.read("a", limit: 100) }
        }
    }
}
