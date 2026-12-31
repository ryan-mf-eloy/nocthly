import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Puts the AppKit text inside SwiftUI.
struct EditorSurface: NSViewRepresentable {
    @Binding var text: String
    let model: EditorModel
    let controller: EditorController
    let fontSize: CGFloat
    let placeholder: String
    let isEditable: Bool
    let titlesFirstLine: Bool
    let hooks: EditorHooks
    let staging: EditorStaging?
    @Environment(\.nHasKeyboard) private var hasKeyboard
    @Environment(\.nocthlyReduceMotion) private var reducesMotion

    func makeCoordinator() -> EditorEngine { EditorEngine(model: model) }

    func makeNSView(context: Context) -> EditorScrollView {
        let engine = context.coordinator
        update(engine)
        if let staging { Task { await engine.stage(staging) } }
        return engine.scrollView
    }

    func updateNSView(_ view: EditorScrollView, context: Context) { update(context.coordinator) }

    static func dismantleNSView(_ view: EditorScrollView, coordinator: EditorEngine) { coordinator.stop() }

    private func update(_ engine: EditorEngine) {
        engine.update(
            text: text, controller: controller, fontSize: fontSize, isEditable: isEditable,
            label: placeholder.isEmpty ? L("Texto", "Text") : placeholder, hooks: hooks,
            titlesFirstLine: titlesFirstLine, hasKeyboard: hasKeyboard, reducesMotion: reducesMotion
        ) { text = $0 }
    }
}

/// What a snapshot shows open, since nobody types in it.
enum EditorStaging {
    /// The caret goes after the first appearance of the text, as if it had just been typed.
    case typed(String)
    /// The caret goes after the first appearance of the text, or to the end, and its line shows its Markdown.
    case writing(after: String)
    /// The first appearance of the text, with the strip of buttons over it.
    case selected(String)
    /// `nil` is all of it.
    case marked(String?, EditorMark)
    /// The tick of the line with the text, at one moment of its drawing, from 0 to 1.
    case ticking(String, moment: Double)
    case finding(String, replacing: Bool)
    case scrolledToEnd
}
