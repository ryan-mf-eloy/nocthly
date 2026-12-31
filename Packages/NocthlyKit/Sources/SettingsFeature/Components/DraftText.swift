import NocthlyDesign
import SwiftUI

/// Text typed into a setting. It is saved shortly after the last key, not on every one: each save writes a file.
struct DraftModifier: ViewModifier {
    @Binding var draft: String
    @Binding var stored: String

    func body(content: Content) -> some View {
        content
            .task(id: draft) {
                guard draft != stored else { return }
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                stored = draft
            }
            .onChange(of: stored) { _, new in
                if new != draft { draft = new }
            }
            .onDisappear {
                if draft != stored { stored = draft }
            }
    }
}

struct DraftField: View {
    private let placeholder: String
    private let label: String?
    @Binding private var stored: String
    @State private var draft: String

    init(_ placeholder: String, text: Binding<String>, label: String? = nil) {
        self.placeholder = placeholder
        self.label = label
        _stored = text
        _draft = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        NTextField(placeholder, text: $draft, label: label) { stored = draft }
            .modifier(DraftModifier(draft: $draft, stored: $stored))
    }
}

struct DraftArea: View {
    private let placeholder: String
    private let lines: ClosedRange<Int>
    private let autofocus: Bool
    @Binding private var stored: String
    @State private var draft: String

    init(_ placeholder: String, text: Binding<String>, lines: ClosedRange<Int>, autofocus: Bool = false) {
        self.placeholder = placeholder
        self.lines = lines
        self.autofocus = autofocus
        _stored = text
        _draft = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        NTextArea(placeholder, text: $draft, lines: lines, autofocus: autofocus)
            .modifier(DraftModifier(draft: $draft, stored: $stored))
    }
}
