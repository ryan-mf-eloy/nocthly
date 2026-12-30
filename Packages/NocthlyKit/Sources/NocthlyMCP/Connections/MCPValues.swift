import Foundation
import MCP
import NocthlyCore

extension JSONValue {
    init(_ value: MCP.Value) {
        self = switch value {
        case .null: .null
        case .bool(let value): .bool(value)
        case .int(let value): .int(value)
        case .double(let value): .double(value)
        case .string(let value): .string(value)
        case .array(let values): .array(values.map(JSONValue.init))
        case .object(let values): .object(values.mapValues(JSONValue.init))
        }
    }
}

extension Value {
    init(_ value: JSONValue) {
        self = switch value {
        case .null: .null
        case .bool(let value): .bool(value)
        case .int(let value): .int(value)
        case .double(let value): .double(value)
        case .string(let value): .string(value)
        case .array(let values): .array(values.map(Value.init))
        case .object(let values): .object(values.mapValues(Value.init))
        }
    }
}

extension ToolResult {
    init(callID: String, _ result: CallTool.Result) {
        self.init(
            callID: callID, content: result.content.compactMap(ToolContent.init),
            structured: result.structuredContent.map(JSONValue.init), isError: result.isError,
            meta: result.meta.flatMap { try? JSONValue(encoding: $0) }
        )
    }
}

extension ToolContent {
    /// `nil` for what no model or widget can use.
    init?(_ block: Tool.Content) {
        switch block {
        case .text(let text, _, _):
            self = .text(text)
        case .image(let data, let mimeType, _, _):
            self = .image(ImageAttachment(data: data, mimeType: mimeType))
        case .resourceLink(let resource):
            guard URL(string: resource.uri) != nil else { return nil }
            self = .link(url: resource.uri, title: resource.title ?? resource.name)
        case .resource(let content, _, _):
            // A view belongs in a frame. As text it is a page of markup.
            guard !content.uri.hasPrefix("ui://") else { return nil }
            switch content.body {
            case .text(let text): self = .text(text)
            case .blob(let data):
                guard let type = content.mimeType, type.hasPrefix("image/") else { return nil }
                self = .image(ImageAttachment(data: data, mimeType: type))
            }
        case .audio, .unknown:
            return nil
        }
    }
}
