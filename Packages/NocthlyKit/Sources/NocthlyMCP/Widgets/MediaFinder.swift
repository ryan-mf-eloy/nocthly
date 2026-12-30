import Foundation
import NocthlyCore

/// Finds pictures, videos and sounds in data.
enum MediaFinder {
    typealias Kind = WidgetModel.Media.Kind
    static let limit = 24

    private static let extensions: [String: Kind] = [
        "png": .image, "jpg": .image, "jpeg": .image, "gif": .image, "webp": .image, "heic": .image, "avif": .image,
        "mp4": .video, "mov": .video, "m4v": .video, "webm": .video,
        "mp3": .audio, "wav": .audio, "m4a": .audio, "aac": .audio, "ogg": .audio, "flac": .audio,
    ]

    /// Best first: the original before the reduced copy.
    private static let keys = [
        "rawUrl", "videoUrl", "video", "audioUrl", "audio", "imageUrl", "image", "outputUrl", "mediaUrl", "fileUrl",
        "downloadUrl", "url", "src", "uri", "minUrl", "previewUrl", "thumbnailUrl", "thumbnail",
    ]

    static func kind(of url: URL) -> Kind? { extensions[url.pathExtension.lowercased()] }

    static func kind(named text: String?) -> Kind? {
        guard let text = text?.lowercased() else { return nil }
        if text.hasPrefix("video") || text.hasSuffix("video") { return .video }
        if text.hasPrefix("image") || text.hasSuffix("image") || text == "photo" { return .image }
        if text.hasPrefix("audio") || ["music", "speech", "voice", "sound"].contains(text) { return .audio }
        return nil
    }

    /// The media `object` itself stands for, not what is inside it.
    static func own(_ object: JSONValue, kind inherited: Kind? = nil, caption: String? = nil) -> WidgetModel.Media? {
        let declared = kind(named: object.text("mimeType", "contentType", "mediaType", "type", "kind")) ?? inherited
        for key in keys {
            guard let url = WebAddress.media(object.find(key)) else { continue }
            let byName = kind(named: JSONValue.normalized(key).replacingOccurrences(of: "url", with: ""))
            guard let kind = kind(of: url) ?? byName ?? declared else { continue }
            return .init(kind: kind, url: url, caption: self.caption(of: object) ?? caption)
        }
        return nil
    }

    /// Everything in `value`, one for each object however many copies it lists.
    static func all(in value: JSONValue) -> [WidgetModel.Media] {
        var seen: Set<URL> = []
        return Array(search(value, kind: nil, caption: nil, depth: 0).filter { seen.insert($0.url).inserted }.prefix(limit))
    }

    private static func search(_ value: JSONValue, kind: Kind?, caption: String?, depth: Int) -> [WidgetModel.Media] {
        guard depth < 8 else { return [] }
        switch value {
        case .string:
            guard let url = WebAddress.media(value), let kind = self.kind(of: url) ?? kind else { return [] }
            return [.init(kind: kind, url: url, caption: caption)]
        case .array(let values):
            return values.flatMap { search($0, kind: kind, caption: caption, depth: depth + 1) }
        case .object(let object):
            if let own = own(value, kind: kind, caption: caption) { return [own] }
            let kind = self.kind(named: value.text("mimeType", "contentType", "mediaType", "type", "kind")) ?? kind
            let caption = self.caption(of: value) ?? caption
            return object.sorted { $0.key < $1.key }.filter { $0.value.arrayValue != nil || $0.value.objectValue != nil }
                .flatMap { search($0.value, kind: kind, caption: caption, depth: depth + 1) }
        case .null, .bool, .int, .double:
            return []
        }
    }

    private static func caption(of object: JSONValue) -> String? {
        (object.find("caption", "title", "prompt", "name", "alt") ?? object.find("params", "input")?.find("prompt"))?
            .displayText.map { String($0.prefix(140)) }
    }

    /// Pictures that came inside the result. A widget is saved with its conversation, so they must stay small.
    static func inline(_ images: [ImageAttachment]) -> [WidgetModel.Media] {
        images.filter { $0.data.count <= 2 << 20 && $0.mimeType.hasPrefix("image/") }.prefix(4).compactMap { image in
            URL(string: "data:\(image.mimeType);base64,\(image.data.base64EncodedString())").map {
                .init(kind: .image, url: $0)
            }
        }
    }
}
