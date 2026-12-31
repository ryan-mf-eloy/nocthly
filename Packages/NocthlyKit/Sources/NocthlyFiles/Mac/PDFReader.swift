import Foundation
import NocthlyCore
#if canImport(PDFKit)
import AppKit
import PDFKit
#endif

/// The text of a PDF, page by page. Pages that are only a picture are looked at.
enum PDFReader {
    #if canImport(PDFKit)
    /// Fewer letters than this on a page are its number or a stamp on a scan.
    private static let fewLetters = 24
    private static let side: CGFloat = 1800

    static func pageCount(of url: URL) throws -> Int { try open(url).pageCount }

    static func content(of url: URL, pace: Pace) async throws -> FileContent {
        let document = try open(url)
        var pages = PicturePages(pace: pace)
        for index in 0..<document.pageCount {
            guard !pace.isOver else {
                pages.isPartial = true
                break
            }
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let heading = "## Page \(index + 1)"
            let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.count(where: { $0.isLetter || $0.isNumber }) >= fewLetters {
                guard pages.add("\(heading)\n\n\(text)") else { break }
            } else if let picture = page.thumbnail(of: CGSize(width: side, height: side), for: .cropBox).cgImage(forProposedRect: nil, context: nil, hints: nil) {
                guard pages.add(await PictureReader.look(at: picture), heading: heading, after: text.isEmpty ? [] : [text]) else { break }
            }
        }
        return pages.content
    }

    private static func open(_ url: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: url) else { throw FileReadingError.damaged }
        guard !document.isLocked else { throw FileReadingError.locked }
        guard document.pageCount > 0 else { throw FileReadingError.empty }
        return document
    }
    #else
    static func pageCount(of url: URL) throws -> Int? { nil }
    static func content(of url: URL, pace: Pace) async throws -> FileContent { throw FileReadingError.unsupported }
    #endif
}

/// Rich text and the older Word files, which macOS reads by itself.
enum RichTextReader {
    static func text(of data: Data, isOldWord: Bool) throws -> String {
        #if canImport(AppKit)
        let type: NSAttributedString.DocumentType = isOldWord ? .docFormat : .rtf
        guard let text = try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil) else { throw FileReadingError.damaged }
        // Where there was a picture there is a mark that says nothing.
        return text.string.replacingOccurrences(of: "\u{FFFC}", with: "").replacingOccurrences(of: "\u{2028}", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #else
        throw FileReadingError.unsupported
        #endif
    }
}
