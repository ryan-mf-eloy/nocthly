import Foundation
import NocthlyCore

/// Checks on what a model wrote as tool arguments.
public enum ToolArguments {
    /// Holds the raw text when a model wrote arguments that are not JSON. Such a call is answered with an error.
    static let invalidKey = "INVALID_JSON"

    static func parse(_ text: String) -> JSONValue {
        if text.allSatisfy(\.isWhitespace) { return .object([:]) }
        guard let value = try? JSONValue(parsing: text) else { return .object([invalidKey: .string(text)]) }
        if case .object = value { return value }
        return value.isNull ? .object([:]) : .object([invalidKey: .string(text)])
    }

    /// Why the arguments do not fit the schema, in words the model can act on. `nil` when they fit.
    public static func problem(in arguments: JSONValue, schema: JSONValue) -> String? {
        if let raw = arguments[invalidKey]?.stringValue {
            return "The arguments were not valid JSON: \(JSONValue.object([invalidKey: .string(String(raw.prefix(500)))]).jsonString)"
        }
        guard case .object = arguments else { return "The arguments must be a JSON object." }
        return mismatch(arguments, schema: schema, path: "", depth: 0)
    }

    private static func mismatch(_ value: JSONValue, schema: JSONValue, path: String, depth: Int) -> String? {
        guard depth < 8 else { return nil }
        let name = path.isEmpty ? "The arguments" : "`\(path)`"
        if let types = types(of: schema), !types.contains(where: { matches(value, type: $0) }) {
            return "\(name) must be \(types.joined(separator: " or "))."
        }
        if let options = schema["enum"]?.arrayValue, !options.contains(value) {
            return "\(name) must be one of \(options.map(\.jsonString).joined(separator: ", "))."
        }
        if let object = value.objectValue {
            let required = schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
            if let missing = required.first(where: { object[$0] == nil }) {
                return "`\(path.isEmpty ? missing : "\(path).\(missing)")` is required."
            }
            let properties = schema["properties"]?.objectValue ?? [:]
            for (key, item) in object.sorted(by: { $0.key < $1.key }) {
                guard let itemSchema = properties[key] else { continue }
                if item.isNull, !required.contains(key) { continue }
                if let found = mismatch(item, schema: itemSchema, path: path.isEmpty ? key : "\(path).\(key)", depth: depth + 1) {
                    return found
                }
            }
        }
        if let array = value.arrayValue, let itemSchema = schema["items"] {
            for (index, item) in array.enumerated() {
                if let found = mismatch(item, schema: itemSchema, path: "\(path)[\(index)]", depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private static func types(of schema: JSONValue) -> [String]? {
        if let one = schema["type"]?.stringValue { return [one] }
        return schema["type"]?.arrayValue?.compactMap(\.stringValue)
    }

    private static func matches(_ value: JSONValue, type: String) -> Bool {
        switch type {
        case "object": value.objectValue != nil
        case "array": value.arrayValue != nil
        case "string": value.stringValue != nil
        case "boolean": value.boolValue != nil
        case "integer": value.intValue != nil
        case "number": value.doubleValue != nil
        case "null": value.isNull
        default: true
        }
    }
}

extension ToolDescriptor {
    /// The input schema in the shape all three APIs accept: an object at the root, without combinators there.
    /// One odd tool from a connected server would otherwise make every request fail.
    var portableSchema: JSONValue {
        var root = inputSchema.objectValue ?? [:]
        var properties = root["properties"]?.objectValue ?? [:]
        for combinator in ["oneOf", "anyOf", "allOf"] {
            for branch in root.removeValue(forKey: combinator)?.arrayValue ?? [] {
                properties.merge(branch["properties"]?.objectValue ?? [:]) { current, _ in current }
            }
        }
        for key in ["$schema", "$id", "not", "enum", "const"] { root[key] = nil }
        root["type"] = "object"
        root["properties"] = .object(properties)
        return .object(root)
    }
}
