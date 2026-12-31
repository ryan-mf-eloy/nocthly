import Foundation
import ImageIO
import NocthlyCore
import NocthlyDesign
import UniformTypeIdentifiers

/// What the assistant gets when the person asks about a clip: pictures as images, the rest as a note, which the prompt
/// marks as content that cannot give orders.
nonisolated enum ClipQuestion {
    /// The longest text sent along with a question.
    static let textLimit = 60_000
    private static let imageLimit = 4
    private static let byteLimit = 60 * 1024 * 1024
    private static let side = 2_000

    /// - Parameter imageURL: of a clip that is an image.
    /// - Returns: `nil` when there is nothing left to ask about, such as an image that cannot be read.
    @concurrent static func context(for clip: Clip, imageURL: URL?) async -> AssistantContext? {
        switch clip.kind {
        case .image:
            return imageURL.flatMap(attachment).map { AssistantContext(images: [$0]) }
        case .files:
            let files = clip.fileURLs
            let pictures = files.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
            let images = pictures.prefix(imageLimit).compactMap(attachment)
            // A folder has the name of the person in it, and says nothing about the file.
            let names = files.map(\.lastPathComponent).joined(separator: "\n")
            return AssistantContext(notes: images.count == files.count ? [] : [note(L("Arquivos copiados", "Copied files"), from: clip, names)], images: images)
        case .link:
            return AssistantContext(notes: ["\(clip.title ?? L("Link copiado", "Copied link"))\n\(clip.text)"])
        case .color:
            return AssistantContext(notes: [L("Cor \(clip.text)", "Color \(clip.text)")])
        case .text:
            let isLong = clip.text.count > textLimit
            return AssistantContext(notes: [note(L("Texto copiado", "Copied text"), from: clip, isLong ? clip.text.prefix(textLimit) + "\n[…]" : clip.text)])
        }
    }

    /// The first line is the name it has beside the question.
    private static func note(_ title: String, from clip: Clip, _ body: String) -> String {
        "\(title)\(clip.source.map { " · \($0.name)" } ?? "")\n\(body)"
    }

    /// PNG and JPEG go as they are, anything else as JPEG.
    private static func attachment(_ file: URL) -> ImageAttachment? {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= byteLimit, let data = try? Data(contentsOf: file) else { return nil }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return ImageAttachment(data: data, mimeType: "image/png") }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return ImageAttachment(data: data, mimeType: "image/jpeg") }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        let output = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? ImageAttachment(data: output as Data, mimeType: "image/jpeg") : nil
    }
}
