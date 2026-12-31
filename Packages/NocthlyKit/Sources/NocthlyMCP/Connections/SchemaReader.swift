import Foundation
import NocthlyCore

/// Makes the input schema of a tool stand on its own, as every model reads it.
///
/// Servers that are generated from a description of their API, Google's among them, keep the shapes they repeat in `$defs`
/// and point there, and mark what only an answer has. Not every model follows the pointers, and one that does not calls the
/// tool with the wrong shape.
struct SchemaReader {
    private static let depthLimit = 12
    /// Shapes inside shapes can multiply. Past this the schema stays as it came.
    private static let sizeLimit = 6000

    private let root: JSONValue
    private var size = 0

    static func standalone(_ schema: JSONValue) -> JSONValue {
        guard schema.objectValue != nil else { return schema }
        var reader = SchemaReader(root: schema)
        let read = reader.read(schema, inside: [])
        return reader.size > sizeLimit ? schema : read
    }

    private init(root: JSONValue) { self.root = root }

    private mutating func read(_ node: JSONValue, inside path: [String]) -> JSONValue {
        size += 1
        guard size <= Self.sizeLimit else { return node }
        guard var object = node.objectValue else {
            return node.arrayValue.map { .array($0.map { read($0, inside: path) }) } ?? node
        }
        var path = path
        if let pointer = object["$ref"]?.stringValue {
            object["$ref"] = nil
            if !path.contains(pointer), path.count < Self.depthLimit, let shape = target(of: pointer)?.objectValue {
                // What is said beside the pointer is about this use of the shape.
                object = shape.merging(object) { _, own in own }
                path.append(pointer)
                // A pointer to a pointer.
                if object["$ref"] != nil { return read(.object(object), inside: path) }
            } else if object["type"] == nil {
                object["type"] = "object"
            }
        }
        for key in ["$defs", "definitions", "$comment", "readOnly", "deprecated"] { object[key] = nil }
        for key in object.keys where key.hasPrefix("x-") { object[key] = nil }
        for (key, value) in object {
            switch key {
            case "properties", "patternProperties", "dependentSchemas":
                // These are names of the service, and not words of the language of schemas.
                guard let fields = value.objectValue else { continue }
                let required = Set((object["required"]?.arrayValue ?? []).compactMap(\.stringValue))
                object[key] = .object(fields.reduce(into: [:]) { kept, field in
                    let isForAnswers = field.value["readOnly"] == true || field.value["deprecated"] == true
                    guard !isForAnswers || required.contains(field.key) else { return }
                    kept[field.key] = read(field.value, inside: path)
                })
            case "items", "prefixItems", "additionalProperties", "anyOf", "oneOf", "allOf", "not", "contains", "if", "then", "else", "propertyNames":
                object[key] = read(value, inside: path)
            default: continue
            }
        }
        return .object(object)
    }

    /// `#/$defs/Reminder`. Whatever is outside of the schema is not fetched.
    private func target(of pointer: String) -> JSONValue? {
        guard pointer.hasPrefix("#/") else { return nil }
        return pointer.dropFirst(2).split(separator: "/").reduce(root as JSONValue?) { node, name in
            let name = (String(name).removingPercentEncoding ?? String(name)).replacing("~1", with: "/").replacing("~0", with: "~")
            return node?[name] ?? Int(name).flatMap { index in node?.arrayValue.flatMap { $0.indices.contains(index) ? $0[index] : nil } }
        }
    }
}
