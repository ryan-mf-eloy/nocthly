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

    static func kind(of url: URL) -> Kind? { InlinePictures.isAddress(url) ? .image : extensions[url.pathExtension.lowercased()] }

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
            var media = WidgetModel.Media(kind: kind, url: url, caption: self.caption(of: object) ?? caption)
            describe(&media, with: object)
            return media
        }
        // An address says where to look, but the picture itself needs no telling name.
        for (_, value) in (object.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let url = InlinePictures.address(value.stringValue) else { continue }
            var media = WidgetModel.Media(kind: .image, url: url, caption: self.caption(of: object) ?? caption)
            describe(&media, with: object)
            return media
        }
        return nil
    }

    /// A still, a length and a shape, wherever the object keeps them.
    private static func describe(_ media: inout WidgetModel.Media, with object: JSONValue) {
        let places = [object, object.find("results", "metadata", "videoMetadata"), object.find("params", "input")].compactMap { $0 }
        if media.kind == .video, media.posterURL == nil {
            media.posterURL = places.lazy.compactMap { WebAddress.media($0.find("posterUrl", "poster", "thumbnailUrl", "thumbnail", "coverUrl", "previewUrl", "minUrl")) }
                .first { $0 != media.url && kind(of: $0) != .video }
        }
        if media.kind != .image, media.duration == nil {
            media.duration = places.lazy.compactMap { $0.find("durationSeconds", "duration", "length")?.doubleValue }.first { $0 > 0 && $0 < 86_400 }
        }
        media.aspect = media.aspect ?? places.lazy.compactMap(aspect).first
    }

    private static func aspect(_ object: JSONValue) -> Double? {
        let sides: (Double, Double)?
        if let width = object.find("width")?.doubleValue, let height = object.find("height")?.doubleValue {
            sides = (width, height)
        } else {
            let parts = object.text("aspectRatio", "aspect")?.split(whereSeparator: { ":/x".contains($0) }).compactMap { Double($0) } ?? []
            sides = parts.count == 2 ? (parts[0], parts[1]) : nil
        }
        guard let sides, sides.0 > 0, sides.1 > 0, sides.0.isFinite, sides.1.isFinite else { return nil }
        return min(max(sides.0 / sides.1, 0.1), 10)
    }

    /// Something that a service is still making, or could not make. It has no address yet, so it stands under its id.
    private static func unfinished(_ object: JSONValue, kind inherited: Kind?, caption: String?) -> WidgetModel.Media? {
        guard let kind = kind(named: object.text("type", "mediaType", "kind")) ?? inherited, let id = object.text("id", "jobId", "uuid"),
            let url = URL(string: "job:" + id.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(80))
        else { return nil }
        let state: WidgetModel.Media.State
        switch object.text("status", "state")?.lowercased() {
        case "queued", "pending", "in_progress", "processing", "running", "generating", "waiting":
            let progress = object.find("progress", "percent")?.doubleValue.map { $0 > 1 ? $0 / 100 : $0 }
            state = .making(progress: progress.map { min(max($0, 0), 1) })
        case "failed", "error", "canceled", "cancelled", "nsfw", "rejected": state = .failed
        default: return nil
        }
        var media = WidgetModel.Media(kind: kind, url: url, caption: self.caption(of: object) ?? caption, state: state)
        describe(&media, with: object)
        return media
    }

    /// Everything in `value`, one for each object however many copies it lists.
    static func all(in value: JSONValue, includingUnfinished: Bool = false) -> [WidgetModel.Media] {
        var seen: Set<URL> = []
        return bounded(search(value, kind: nil, caption: nil, depth: 0, includingUnfinished).filter { seen.insert($0.url).inserted })
    }

    /// As much as a widget shows. It is saved with its conversation, so only a few may bring their picture with them.
    static func bounded(_ media: [WidgetModel.Media]) -> [WidgetModel.Media] {
        var inline = 0
        return Array(media.filter { item in
            guard InlinePictures.isAddress(item.url) else { return true }
            inline += 1
            return inline <= InlinePictures.countLimit
        }.prefix(limit))
    }

    private static func search(_ value: JSONValue, kind: Kind?, caption: String?, depth: Int, _ includingUnfinished: Bool) -> [WidgetModel.Media] {
        guard depth < 8 else { return [] }
        switch value {
        case .string:
            guard let url = WebAddress.media(value), let kind = self.kind(of: url) ?? kind else { return [] }
            return [.init(kind: kind, url: url, caption: caption)]
        case .array(let values):
            return values.flatMap { search($0, kind: kind, caption: caption, depth: depth + 1, includingUnfinished) }
        case .object(let object):
            if let own = own(value, kind: kind, caption: caption) { return [own] }
            if includingUnfinished, let made = unfinished(value, kind: kind, caption: caption) { return [made] }
            let kind = self.kind(named: value.text("mimeType", "contentType", "mediaType", "type", "kind")) ?? kind
            let caption = self.caption(of: value) ?? caption
            var found = object.sorted { $0.key < $1.key }.filter { $0.value.arrayValue != nil || $0.value.objectValue != nil }
                .flatMap { search($0.value, kind: kind, caption: caption, depth: depth + 1, includingUnfinished) }
            // What a job was asked for stands beside its one result.
            if found.count == 1 { describe(&found[0], with: value) }
            return found
        case .null, .bool, .int, .double:
            return []
        }
    }

    private static func caption(of object: JSONValue) -> String? {
        (object.find("caption", "title", "prompt", "name", "alt") ?? object.find("params", "input")?.find("prompt"))?
            .displayText.map { String($0.prefix(140)) }
    }

    /// Pictures that came inside the result.
    static func inline(_ images: [ImageAttachment]) -> [WidgetModel.Media] {
        images.filter { $0.data.count <= InlinePictures.byteLimit && $0.mimeType.hasPrefix("image/") }.prefix(InlinePictures.countLimit)
            .compactMap { InlinePictures.address(of: $0).map { .init(kind: .image, url: $0) } }
    }
}
