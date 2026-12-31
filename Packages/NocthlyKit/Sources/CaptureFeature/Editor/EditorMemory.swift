import CoreGraphics
import Foundation
import NocthlyCapture

/// How each kind of mark was drawn the last time, and which variant of each tool. The next capture starts with it.
@MainActor
final class EditorMemory {
    /// Without pixels: every display has its own.
    private struct Look: Codable {
        var color: AnnotationColor
        var weight: Int
        var isFilled: Bool
    }

    static let shared = EditorMemory(defaults: .standard)
    private static let looksKey = "capture.editorLooks"
    private static let toolsKey = "capture.editorTools"

    private let defaults: UserDefaults?
    private var looks: [String: Look]
    private var tools: [String: String]

    /// - Parameter defaults: `nil` forgets everything when the app quits.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        looks = defaults?.data(forKey: Self.looksKey).flatMap { try? JSONDecoder().decode([String: Look].self, from: $0) } ?? [:]
        tools = defaults?.dictionary(forKey: Self.toolsKey) as? [String: String] ?? [:]
    }

    func style(for kind: Annotation.Kind, scale: CGFloat) -> AnnotationStyle {
        guard let look = looks[kind.rawValue] else {
            return .standard(scale: scale, color: kind == .highlighter ? .yellow : .red)
        }
        var style = AnnotationStyle.standard(scale: scale, color: look.color)
        style.isFilled = look.isFilled
        return (EditorWeight(rawValue: look.weight) ?? .medium).applied(to: style, scale: scale)
    }

    func keep(_ style: AnnotationStyle, for kind: Annotation.Kind, scale: CGFloat) {
        let weight = EditorWeight(of: style, isSized: kind.isSized, scale: scale)
        looks[kind.rawValue] = Look(color: style.color, weight: weight.rawValue, isFilled: style.isFilled)
        if let data = try? JSONEncoder().encode(looks) { defaults?.set(data, forKey: Self.looksKey) }
    }

    func tool(of group: EditorToolGroup) -> EditorTool {
        tools[group.rawValue].flatMap(EditorTool.init).flatMap { group.tools.contains($0) ? $0 : nil } ?? group.tools[0]
    }

    func keep(_ tool: EditorTool) {
        tools[tool.group.rawValue] = tool.rawValue
        defaults?.set(tools, forKey: Self.toolsKey)
    }
}
