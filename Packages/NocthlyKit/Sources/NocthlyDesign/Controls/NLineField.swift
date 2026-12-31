import AppKit
import NocthlyCore
import SwiftUI

/// A line to type in with nothing around it: what was typed and, until then, what the field is for. Every other field is
/// built on it. The font comes from outside.
///
/// The placeholder is drawn here. The one of AppKit moves when the field gets the keyboard, because another view takes over
/// the text, and ends up low and cut by the edge of the field.
public struct NLineField: View {
    private let placeholder: String
    @Binding private var text: String
    private let label: String?
    private let isSecure: Bool
    private let focus: FocusState<Bool>.Binding
    /// Something shows that is not in `text` yet: an accent that waits for its letter, or a word an input method is making.
    @State private var isComposing = false

    /// - Parameters:
    ///   - label: the VoiceOver name, when the placeholder is an example and not a name.
    ///   - isSecure: what is typed is never shown.
    public init(
        _ placeholder: String, text: Binding<String>, label: String? = nil, isSecure: Bool = false, focus: FocusState<Bool>.Binding
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.isSecure = isSecure
        self.focus = focus
    }

    public var body: some View {
        field
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .focused(focus)
            // The field itself no longer knows it.
            .accessibilityHint(label != nil && text.isEmpty ? placeholder : "")
            // A field is one line high, so its middle is the middle of the text. The baseline a field reports is not used:
            // while it is empty, that is one more thing AppKit decides.
            .overlay(alignment: .leading) {
                if text.isEmpty, !(isComposing && focus.wrappedValue) {
                    Text(placeholder)
                        .foregroundStyle(NTheme.textTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: false, vertical: true)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        // Gone with the first letter, whatever else is moving.
                        .transition(.identity)
                }
            }
            .background { if text.isEmpty, focus.wrappedValue { CompositionWatch { isComposing = $0 }.accessibilityHidden(true) } }
            .onChange(of: [text.isEmpty, focus.wrappedValue]) { isComposing = false }
    }

    @ViewBuilder private var field: some View {
        let name = label ?? placeholder
        if isSecure { SecureField(name, text: $text, prompt: Self.prompt) } else { TextField(name, text: $text, prompt: Self.prompt) }
    }

    /// Not empty: without a prompt the name would be drawn in its place, and an empty field can lose the height of its font.
    private static var prompt: Text { Text(verbatim: " ") }
}

/// Tells whether the field with the keyboard shows anything. What is being composed may not reach the binding of a field.
private struct CompositionWatch: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> CompositionWatchView { CompositionWatchView() }
    func updateNSView(_ view: CompositionWatchView, context: Context) { view.onChange = onChange }
    static func dismantleNSView(_ view: CompositionWatchView, coordinator: Void) { view.stop() }
}

private final class CompositionWatchView: NSView {
    var onChange: (@MainActor (Bool) -> Void)?
    private var observers: [any NSObjectProtocol] = []

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        // The first one is not posted for every input method until the word is done. The caret moves with all of them.
        observers = [NSText.didChangeNotification, NSTextView.didChangeSelectionNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                let editor = notification.object as? NSTextView
                // Text is edited on the main thread, and an observer without a queue runs in place.
                MainActor.assumeIsolated {
                    guard let self, let editor, editor.isFieldEditor, editor.window === self.window else { return }
                    self.onChange?(!editor.string.isEmpty)
                }
            }
        }
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }
}
