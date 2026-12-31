import Foundation
import NocthlyCore
#if canImport(Vision)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision
#endif

/// Pictures: small enough for every service, without what the camera wrote about the place, and with what is written in them.
enum PictureReader {
    struct Found: Sendable {
        var text = ""
        var image: ImageAttachment?
    }

    /// An image that was attached. The text is for models that do not see.
    static func content(of data: Data) async throws -> FileContent {
        guard let found = await look(at: data), let image = found.image else { throw FileReadingError.damaged }
        return FileContent(text: found.text, images: [image])
    }

    #if canImport(Vision)
    private static let longestSide = 2000
    /// A small file can hold a picture that needs all the memory there is.
    private static let maximumPixels = FileContent.mostPixels

    static func look(at data: Data) async -> Found? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= maximumPixels / height else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), longestSide),
        ]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        var found = await look(at: picture)
        // Screenshots stay sharp, and may be see-through.
        let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        if isPNG, max(width, height) <= longestSide, data.count <= 3_000_000 { found.image = ImageAttachment(data: data, mimeType: "image/png") }
        return found
    }

    static func look(at picture: CGImage) async -> Found {
        Found(text: await text(in: picture), image: encoded(picture))
    }

    static func encoded(_ picture: CGImage) -> ImageAttachment? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, picture, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? ImageAttachment(data: output as Data, mimeType: "image/jpeg") : nil
    }

    /// In the order a person reads it, columns included. Empty when nothing is written there.
    private static func text(in picture: CGImage) async -> String {
        var request = RecognizeDocumentsRequest()
        // The first language decides close calls, so it follows the interface.
        let languages = AppLanguage.current == .portuguese ? ["pt-BR", "en-US"] : ["en-US", "pt-BR"]
        request.textRecognitionOptions.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        request.textRecognitionOptions.automaticallyDetectLanguage = true
        request.textRecognitionOptions.useLanguageCorrection = true
        let documents = try? await request.perform(on: picture, orientation: nil)
        return documents?.first?.document.text.transcript.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    #else
    /// Without the frameworks of the Mac, only what every service takes as it is.
    static func look(at data: Data) async -> Found? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return Found(image: ImageAttachment(data: data, mimeType: "image/png")) }
        return data.starts(with: [0xFF, 0xD8, 0xFF]) ? Found(image: ImageAttachment(data: data, mimeType: "image/jpeg")) : nil
    }
    #endif
}
