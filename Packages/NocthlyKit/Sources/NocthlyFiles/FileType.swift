import Foundation
import NocthlyCore

/// What a file is. Its first bytes decide, and its name only between the kinds that begin the same way: a name can say anything.
struct FileType: Hashable, Sendable {
    enum Format: Hashable, Sendable { case pdf, word, workbook, slides, richText, oldWord, webPage, webArchive, table, text, image, recording }

    var format: Format
    var kind: FileAttachment.Kind
    /// With the names Gemini gives them, the only service that takes more than PDF.
    var mimeType: String

    private init(_ format: Format, _ kind: FileAttachment.Kind, _ mimeType: String) {
        self.format = format
        self.kind = kind
        self.mimeType = mimeType
    }

    /// - Parameter head: the first few thousand bytes.
    init(name: String, head: Data) throws {
        let ending = Self.ending(of: name)
        func begins(_ bytes: String, at offset: Int = 0) -> Bool { head.dropFirst(offset).starts(with: bytes.utf8) }

        // Some programs write a few lines before the mark.
        if head.prefix(1024).range(of: Data("%PDF-".utf8)) != nil {
            self.init(.pdf, .document, "application/pdf")
        } else if head.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            try self.init(package: ending)
        } else if head.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
            try self.init(compound: ending)
        } else if begins("{\\rtf") {
            self.init(.richText, .document, "application/rtf")
        } else if begins("bplist"), ending == "webarchive" {
            self.init(.webArchive, .document, "application/x-webarchive")
        } else if let picture = Self.picture(head) {
            self.init(.image, .image, picture)
        } else if let recording = Self.recording(head, ending: ending) {
            self.init(.recording, recording.kind, recording.mimeType)
        } else {
            guard TextDecoding.isText(head) else { throw FileReadingError.unsupported }
            self.init(text: ending, head: head)
        }
    }

    /// Whether a folder with this name is one document, which only looks like a file.
    static func isPackage(_ name: String) -> Bool { exported.contains(ending(of: name)) }

    private static func ending(of name: String) -> String {
        name.lastIndex(of: ".").map { name[name.index(after: $0)...].lowercased() } ?? ""
    }

    // MARK: Kinds that share a beginning

    /// What only its own app opens, and exports to PDF.
    private static let exported: Set<String> = ["pages", "numbers", "key", "xls", "ppt", "pps", "xlsb", "rtfd", "odt", "ods", "odp"]

    private init(package ending: String) throws {
        switch ending {
        case "docx", "docm", "dotx", "dotm":
            self.init(.word, .document, "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
        case "xlsx", "xlsm", "xltx", "xltm":
            self.init(.workbook, .sheet, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        case "pptx", "pptm", "potx", "ppsx", "ppsm":
            self.init(.slides, .slides, "application/vnd.openxmlformats-officedocument.presentationml.presentation")
        default: throw Self.exported.contains(ending) ? FileReadingError.needsExport : .unsupported
        }
    }

    private init(compound ending: String) throws {
        switch ending {
        case "doc", "dot": self.init(.oldWord, .document, "application/msword")
        // Office wraps a file with a password in this older kind.
        case "docx", "docm", "xlsx", "xlsm", "pptx", "pptm": throw FileReadingError.locked
        default: throw Self.exported.contains(ending) ? FileReadingError.needsExport : .unsupported
        }
    }

    private init(text ending: String, head: Data) {
        let start = String(decoding: head.prefix(512), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch ending {
        case "html", "htm", "xhtml": self.init(.webPage, .document, "text/html")
        case "csv", "tsv": self.init(.table, .sheet, ending == "tsv" ? "text/tab-separated-values" : "text/csv")
        case "" where start.hasPrefix("<!doctype html") || start.hasPrefix("<html"): self.init(.webPage, .document, "text/html")
        case "md", "markdown": self.init(.text, .text, "text/markdown")
        default: self.init(.text, .text, "text/plain")
        }
    }

    private static func picture(_ head: Data) -> String? {
        func begins(_ bytes: [UInt8], at offset: Int = 0) -> Bool { head.dropFirst(offset).starts(with: bytes) }
        if begins([0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if begins([0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if begins(Array("GIF8".utf8)) { return "image/gif" }
        if begins(Array("RIFF".utf8)), begins(Array("WEBP".utf8), at: 8) { return "image/webp" }
        if begins([0x49, 0x49, 0x2A, 0x00]) || begins([0x4D, 0x4D, 0x00, 0x2A]) { return "image/tiff" }
        if begins(Array("BM".utf8)), head.count > 14, head[head.startIndex + 6] == 0, head[head.startIndex + 7] == 0 { return "image/bmp" }
        guard begins(Array("ftyp".utf8), at: 4) else { return nil }
        let brand = String(decoding: head.dropFirst(8).prefix(4), as: UTF8.self)
        if ["heic", "heix", "hevc", "heim", "heis", "mif1", "msf1"].contains(brand) { return "image/heic" }
        return ["avif", "avis"].contains(brand) ? "image/avif" : nil
    }

    private static func recording(_ head: Data, ending: String) -> (kind: FileAttachment.Kind, mimeType: String)? {
        func begins(_ bytes: String, at offset: Int = 0) -> Bool { head.dropFirst(offset).starts(with: bytes.utf8) }
        let first = head.first ?? 0, second = head.dropFirst().first ?? 0
        if begins("RIFF") {
            if begins("WAVE", at: 8) { return (.audio, "audio/wav") }
            return begins("AVI ", at: 8) ? (.video, "video/avi") : nil
        }
        if begins("ID3") { return (.audio, "audio/mpeg") }
        if begins("FORM"), begins("AIF", at: 8) { return (.audio, "audio/aiff") }
        if begins("fLaC") { return (.audio, "audio/flac") }
        if begins("caff") { return (.audio, "audio/x-caf") }
        if begins("OggS") { return (.audio, ending == "opus" ? "audio/opus" : "audio/ogg") }
        // FF FE begins a text in UTF-16.
        if first == 0xFF, second != 0xFE, second & 0xE0 == 0xE0 { return (.audio, second & 0x06 == 0 ? "audio/aac" : "audio/mpeg") }
        if head.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) { return (.video, ending == "webm" ? "video/webm" : "video/x-matroska") }
        if head.starts(with: [0x30, 0x26, 0xB2, 0x75]) { return ending == "wma" ? (.audio, "audio/x-ms-wma") : (.video, "video/wmv") }
        if head.starts(with: [0, 0, 1, 0xBA]) || head.starts(with: [0, 0, 1, 0xB3]) { return (.video, "video/mpeg") }
        // The other boxes are words too: "The free plan…". Before a real one comes its size, in bytes that no text has.
        let isMovie = begins("ftyp", at: 4) || ["moov", "mdat", "wide", "free"].contains { begins($0, at: 4) } && !TextDecoding.isText(head)
        guard isMovie else { return nil }
        let brand = String(decoding: head.dropFirst(8).prefix(4), as: UTF8.self)
        if ["m4a", "m4b", "m4r"].contains(ending) || brand.hasPrefix("M4A") || brand.hasPrefix("M4B") { return (.audio, "audio/m4a") }
        if brand.hasPrefix("3g") { return (.video, "video/3gpp") }
        return (.video, ending == "mov" || brand.hasPrefix("qt") || !begins("ftyp", at: 4) ? "video/mov" : "video/mp4")
    }
}
