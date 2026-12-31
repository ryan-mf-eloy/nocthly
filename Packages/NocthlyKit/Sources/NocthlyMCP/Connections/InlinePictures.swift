import Foundation
import NocthlyCore

/// Pictures that servers write into their text as `data:` addresses. As text they are only thousands of characters that
/// no model can see and that push everything else out of the result.
enum InlinePictures {
    /// What models and the panel can show, in a size that may be saved with a conversation.
    static let types: Set<String> = ["png", "jpeg", "jpg", "gif", "webp"]
    static let byteLimit = 2 << 20
    static let countLimit = 4

    private static let start = "data:image"

    /// The result with its pictures as pictures. Data keeps its addresses in `structured`, so that a widget still knows
    /// which picture belongs to what.
    static func taken(from result: ToolResult) -> ToolResult {
        var result = result
        if result.content.isEmpty, let structured = result.structured, mayHold(structured) {
            result.content = [.text(structured.jsonString)]
        }
        var pictures: [ImageAttachment] = []
        result.content = result.content.map { item in
            guard case .text(let text) = item, text.contains(start) else { return item }
            if result.structured == nil, let data = Payload.parsed(text) { result.structured = data }
            return .text(replaced(text, into: &pictures))
        }
        // One that the server also sent on its own is not shown twice.
        result.content += pictures.filter { !result.content.contains(.image($0)) }.map(ToolContent.image)
        return result
    }

    private static func mayHold(_ value: JSONValue) -> Bool {
        switch value {
        case .string(let text): text.contains(start)
        case .array(let values): values.contains(where: mayHold)
        case .object(let object): object.values.contains(where: mayHold)
        case .null, .bool, .int, .double: false
        }
    }

    /// Each picture gives its place to `[image 1]`, with the number it has among `pictures`.
    private static func replaced(_ text: String, into pictures: inout [ImageAttachment]) -> String {
        var output = ""
        var rest = text[...]
        while let found = rest.range(of: start) {
            output += rest[..<found.lowerBound]
            guard let (picture, end) = read(rest[found.lowerBound...]) else {
                output += rest[found]
                rest = rest[found.upperBound...]
                continue
            }
            rest = rest[end...]
            guard let picture, pictures.count < countLimit || pictures.contains(where: { $0.data == picture.data }) else {
                output += "[image left out]"
                continue
            }
            if !pictures.contains(where: { $0.data == picture.data }) { pictures.append(picture) }
            output += "[image \((pictures.firstIndex { $0.data == picture.data } ?? 0) + 1)]"
        }
        output += rest
        // `![Chart]([image 1])` is no longer an address.
        return output.replacing(/!\[([^\]\n]*)\]\((\[image [^\]\n]*\])\)/) { $0.1.isEmpty ? "\($0.2)" : "\($0.1) \($0.2)" }
    }

    /// The picture at the start of `text` and where it ends. No picture when it is of a kind or size that is not passed on.
    private static func read(_ text: Substring) -> (picture: ImageAttachment?, end: Substring.Index)? {
        // JSON may write a slash as "\/".
        guard let comma = text.prefix(64).firstIndex(of: ",") else { return nil }
        let head = text[..<comma].replacingOccurrences(of: "\\", with: "").lowercased()
        guard head.hasPrefix(start + "/"), head.hasSuffix(";base64") else { return nil }
        let type = String(head.dropFirst(start.count + 1).prefix { $0 != ";" })
        let body = text.utf8[text.index(after: comma)...]
        let end = body.firstIndex { !isBase64($0) } ?? body.endIndex
        guard types.contains(type), body.distance(from: body.startIndex, to: end) <= byteLimit / 3 * 4 + 1024 else { return (nil, end) }
        let letters = body[..<end].filter { $0 != UInt8(ascii: "\\") }
        guard let data = Data(base64Encoded: Data(letters)), !data.isEmpty, data.count <= byteLimit else { return (nil, end) }
        return (ImageAttachment(data: data, mimeType: "image/" + (type == "jpg" ? "jpeg" : type)), end)
    }

    private static func isBase64(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
            UInt8(ascii: "+"), UInt8(ascii: "/"), UInt8(ascii: "="), UInt8(ascii: "\\"):
            true
        default: false
        }
    }

    /// The address of a picture inside the data itself, for a widget. Nothing leaves the Mac to show it.
    static func address(_ text: String?) -> URL? {
        guard let text, text.hasPrefix(start), let found = read(text[...]), found.end == text.endIndex else { return nil }
        return found.picture.flatMap(address(of:))
    }

    static func address(of picture: ImageAttachment) -> URL? {
        URL(string: "data:\(picture.mimeType);base64,\(picture.data.base64EncodedString())")
    }

    static func isStart(of text: String) -> Bool { text.hasPrefix(start + "/") }
    static func isAddress(_ url: URL) -> Bool { url.scheme?.lowercased() == "data" }
}
