import Foundation
import NocthlyCore
@testable import NocthlyFiles

/// Writes a ZIP the simplest way there is. What a hostile file would say about itself can be changed.
struct ZipBuilder {
    struct Entry {
        var name: String
        var data: Data
        var method = 0
        var flags = 0
        var claimedSize: Int?
    }

    var entries: [Entry] = []

    init(_ parts: [String: String] = [:]) { entries = parts.sorted { $0.key < $1.key }.map { Entry(name: $0.key, data: Data($0.value.utf8)) } }

    var data: Data {
        var file = Data(), directory = Data()
        func number(_ value: Int, _ length: Int) -> Data { Data((0..<length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        for entry in entries {
            let name = Data(entry.name.utf8), offset = file.count, size = entry.claimedSize ?? entry.data.count
            let shared = number(entry.flags, 2) + number(entry.method, 2) + number(0, 8) + number(entry.data.count, 4) + number(size, 4) + number(name.count, 2) + number(0, 2)
            file += number(0x0403_4B50, 4) + number(20, 2) + shared + name + entry.data
            directory += number(0x0201_4B50, 4) + number(20, 2) + number(20, 2) + shared + number(0, 10) + number(offset, 4) + name
        }
        let start = file.count
        return file + directory + number(0x0605_4B50, 4) + number(0, 4) + number(entries.count, 2) + number(entries.count, 2)
            + number(directory.count, 4) + number(start, 4) + number(0, 2)
    }
}

enum Office {
    static func links(_ links: [(id: String, type: String, target: String)]) -> String {
        "<?xml version=\"1.0\"?><Relationships>" + links.map {
            "<Relationship Id=\"\($0.id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\($0.type)\" Target=\"\($0.target)\"/>"
        }.joined() + "</Relationships>"
    }

    static func word(_ body: String, extra: [String: String] = [:]) -> Data {
        ZipBuilder(["word/document.xml": "<w:document><w:body>\(body)</w:body></w:document>"].merging(extra) { $1 }).data
    }
}

/// A folder that goes away with the test.
final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "nocthly-files-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ data: Data, as name: String) throws -> URL {
        let file = url.appending(path: name)
        try data.write(to: file)
        return file
    }
    func write(_ text: String, as name: String) throws -> URL { try write(Data(text.utf8), as: name) }
}

func data(_ base64: String) throws -> Data {
    guard let data = Data(base64Encoded: base64) else { throw FileReadingError.damaged }
    return data
}
