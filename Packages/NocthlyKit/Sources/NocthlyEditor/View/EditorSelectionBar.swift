import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What can be done to selected text, over it. There is no bar of formats anywhere else.
struct EditorSelectionLayer: View {
    let model: EditorModel
    let controller: EditorController
    let ask: (@MainActor () -> Void)?
    /// Where it was, while it goes away.
    @State private var lastFrame: CGRect?

    var body: some View {
        NextToText(model.selectionFrame ?? lastFrame) {
            if model.selectionFrame != nil {
                EditorSelectionBar(controller: controller, ask: ask).transition(.floating)
            }
        }
        .nAnimation(.control, value: model.selectionFrame != nil)
        .onChange(of: model.selectionFrame, initial: true) { _, frame in
            if let frame { lastFrame = frame }
        }
    }
}

struct EditorSelectionBar: View {
    /// The strip turns into the choices of one of its buttons, instead of opening a menu.
    enum Part { case main, text, blocks }

    let controller: EditorController
    let ask: (@MainActor () -> Void)?
    @State private var part: Part

    init(controller: EditorController, ask: (@MainActor () -> Void)?, part: Part = .main) {
        self.controller = controller
        self.ask = ask
        _part = State(initialValue: part)
    }

    var body: some View {
        HStack(spacing: 2) {
            switch part {
            case .main: main.transition(.opacity)
            case .text: text.transition(.opacity)
            case .blocks: blocks.transition(.opacity)
            }
        }
        .fixedSize()
        .editorStrip()
        .nAnimation(.control, value: part)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Formatar", "Format"))
    }

    // MARK: - Parts

    @ViewBuilder
    private var main: some View {
        format("bold", L("Negrito", "Bold"), .bold, formats.isBold)
        format("italic", L("Itálico", "Italic"), .italic, formats.isItalic)
        format("link", L("Link", "Link"), .link, false)
        NIconButton("textformat.size", label: L("Tamanho", "Size"), isSelected: formats.heading != nil) { part = .text }
        NIconButton("list.bullet", label: L("Lista", "List"), isSelected: isList) { part = .blocks }
        if let ask {
            rule
            Button(action: ask) {
                NocthlyFace(isActive: false).frame(height: 13).foregroundStyle(NTheme.textPrimary)
                    .frame(width: 36, height: NTheme.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StripButtonStyle())
            .nTooltip(L("Pedir à IA", "Ask AI"))
            .accessibilityLabel(L("Pedir à IA", "Ask AI"))
        }
    }

    @ViewBuilder
    private var text: some View {
        back
        letter(17, L("Título", "Heading"), level: 1)
        letter(14.5, L("Subtítulo", "Subheading"), level: 2)
        letter(12, L("Título pequeno", "Small heading"), level: 3)
        NIconButton("text.alignleft", label: L("Texto normal", "Plain text"), isSelected: formats.heading == nil) { apply(.heading(0)) }
        rule
        format("strikethrough", L("Riscado", "Strikethrough"), .strikethrough, formats.isStrikethrough)
        format("chevron.left.forwardslash.chevron.right", L("Código", "Code"), .code, formats.isCode)
    }

    @ViewBuilder
    private var blocks: some View {
        back
        block("list.bullet", L("Lista", "Bulleted list"), .bulletList, formats.isBulletList)
        block("list.number", L("Lista numerada", "Numbered list"), .numberedList, formats.isNumberedList)
        block("checklist", L("Tarefas", "Checklist"), .taskList, formats.isTaskList)
        block("text.quote", L("Citação", "Quote"), .quote, formats.isQuote)
        block("curlybraces", L("Bloco de código", "Code block"), .codeBlock, formats.isCodeBlock)
    }

    private var back: some View {
        NIconButton("chevron.left", label: L("Voltar", "Back")) { part = .main }
    }

    private var rule: some View {
        NDivider(isVertical: true).frame(height: 16).padding(.horizontal, 3)
    }

    // MARK: - Buttons

    private var formats: EditorFormats { controller.formats }
    private var isList: Bool { formats.isBulletList || formats.isNumberedList || formats.isTaskList || formats.isQuote || formats.isCodeBlock }

    /// Stays open: bold is often followed by italic.
    private func format(_ symbol: String, _ label: String, _ command: EditorCommand, _ isOn: Bool) -> some View {
        NIconButton(symbol, label: label, isSelected: isOn) { controller.perform(command) }
    }

    private func block(_ symbol: String, _ label: String, _ command: EditorCommand, _ isOn: Bool) -> some View {
        NIconButton(symbol, label: label, isSelected: isOn) { apply(command) }
    }

    /// The size itself says what it does.
    private func letter(_ size: CGFloat, _ label: String, level: Int) -> some View {
        let isOn = formats.heading == level
        return Button { apply(.heading(isOn ? 0 : level)) } label: {
            Text(verbatim: "A")
                .font(NTypeface.font(size, .medium))
                .foregroundStyle(isOn ? NTheme.textPrimary : NTheme.textSecondary)
                .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(StripButtonStyle(isSelected: isOn))
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func apply(_ command: EditorCommand) {
        controller.perform(command)
        part = .main
    }
}

/// The hover of an icon button, for the strip's buttons that are not icons.
private struct StripButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View { Surface(configuration: configuration, isSelected: isSelected) }

    private struct Surface: View {
        let configuration: Configuration
        let isSelected: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    NTheme.textPrimary.opacity(configuration.isPressed ? 0.2 : isSelected ? 0.12 : isHovered ? 0.08 : 0), in: Capsule()
                )
                .onHover { isHovered = $0 }
                .nAnimation(.press, value: isHovered)
        }
    }
}
