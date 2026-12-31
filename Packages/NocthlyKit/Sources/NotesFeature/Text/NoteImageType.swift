import Foundation
import NocthlyCore

/// The format of an image, read from its first bytes: a pasted image has no file name.
nonisolated enum NoteImageType {
    struct Unsupported: LocalizedError {
        var errorDescription: String? { L("Este formato de imagem não é aceito", "This image format is not supported") }
    }

    static func mimeType(of data: Data) -> String? {
        let head = Array(data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if head.starts(with: "GIF8".utf8) { return "image/gif" }
        if head.starts(with: [0x49, 0x49, 0x2A, 0x00]) || head.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) { return "image/tiff" }
        guard head.count == 12 else { return nil }
        if head.starts(with: "RIFF".utf8), head[8...].elementsEqual("WEBP".utf8) { return "image/webp" }
        let brands = ["heic", "heix", "hevc", "mif1", "msf1"]
        if head[4..<8].elementsEqual("ftyp".utf8), brands.contains(String(decoding: head[8...], as: UTF8.self)) { return "image/heic" }
        return nil
    }

    /// Off the main actor: the file can be large or on a slow disk.
    static func contents(of url: URL) async -> Data? { try? Data(contentsOf: url) }
}
