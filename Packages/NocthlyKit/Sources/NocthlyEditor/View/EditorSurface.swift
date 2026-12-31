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
    let hooks: EditorHooks
    let staging: EditorStaging?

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
            label: placeholder.isEmpty ? L("Texto", "Text") : placeholder, hooks: hooks
        ) { text = $0 }
    }
}

/// What a snapshot shows open, since nobody types in it.
enum EditorStaging {
    /// The caret goes after the first appearance of the text, as if it had just been typed.
    case typed(String)
    case finding(String, replacing: Bool)
    case scrolledToEnd
}
