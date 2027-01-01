import Foundation
import NocthlyCore

/// What a layer of a design says to somebody who will talk about it or build it. Figma's own answer is many times longer.
struct FigmaNode {
    /// More than this is more than a model can use at once.
    static let limit = 400

    private(set) var isCut = false
    private var left = FigmaNode.limit

    mutating func brief(_ node: JSONValue) -> JSONValue? {
        guard node["visible"]?.boolValue != false else { return nil }
        guard left > 0 else {
            isCut = true
            return nil
        }
        left -= 1
        var made: [String: JSONValue] = [:]
        for key in ["id", "name", "type"] { made[key] = node[key] }
        if let box = node["absoluteBoundingBox"], let width = box["width"]?.doubleValue, let height = box["height"]?.doubleValue {
            made["size"] = .string("\(Self.number(width))×\(Self.number(height))")
        }
        made["text"] = node["characters"]
        made["fill"] = Self.paint(node["fills"])
        made["stroke"] = Self.paint(node["strokes"])
        made["font"] = Self.font(node["style"])
        made["layout"] = Self.layout(node)
        if let radius = node["cornerRadius"]?.doubleValue, radius > 0 { made["radius"] = .string(Self.number(radius)) }
        let effects = (node["effects"]?.arrayValue ?? []).filter { $0["visible"]?.boolValue != false }.compactMap { $0["type"]?.stringValue }
        if !effects.isEmpty { made["effects"] = .string(effects.joined(separator: ", ").lowercased()) }
        let children = (node["children"]?.arrayValue ?? []).compactMap { brief($0) }
        if !children.isEmpty { made["children"] = .array(children) }
        return .object(made)
    }

    private static func number(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1e9 else { return "0" }
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    static func paint(_ paints: JSONValue?) -> JSONValue? {
        let said = (paints?.arrayValue ?? []).filter { $0["visible"]?.boolValue != false }.compactMap { paint -> String? in
            guard let type = paint["type"]?.stringValue else { return nil }
            guard type == "SOLID", let color = paint["color"] else { return type.lowercased().replacingOccurrences(of: "_", with: " ") }
            let parts = ["r", "g", "b"].map { Int(((color[$0]?.doubleValue ?? 0) * 255).rounded()) }.map { String(format: "%02X", min(max($0, 0), 255)) }
            let alpha = (paint["opacity"]?.doubleValue ?? 1) * (color["a"]?.doubleValue ?? 1)
            return "#" + parts.joined() + (alpha < 0.995 ? " \(number(alpha * 100))%" : "")
        }
        return said.isEmpty ? nil : .string(said.joined(separator: ", "))
    }

    private static func font(_ style: JSONValue?) -> JSONValue? {
        guard let family = style?["fontFamily"]?.stringValue else { return nil }
        let size = style?["fontSize"]?.doubleValue.map(number), line = style?["lineHeightPx"]?.doubleValue.map(number)
        let measures = [size, line].compactMap { $0 }.joined(separator: "/")
        return .string([family, style?["fontWeight"]?.doubleValue.map(number), measures].compactMap { $0 }.joined(separator: " "))
    }

    private static func layout(_ node: JSONValue) -> JSONValue? {
        guard let mode = node["layoutMode"]?.stringValue, mode != "NONE" else { return nil }
        var said = [mode.lowercased()]
        if let gap = node["itemSpacing"]?.doubleValue, gap != 0 { said.append("gap \(number(gap))") }
        let sides = ["paddingTop", "paddingRight", "paddingBottom", "paddingLeft"].map { node[$0]?.doubleValue ?? 0 }
        if sides.contains(where: { $0 != 0 }) { said.append("padding " + sides.map(number).joined(separator: " ")) }
        return .string(said.joined(separator: ", "))
    }
}
