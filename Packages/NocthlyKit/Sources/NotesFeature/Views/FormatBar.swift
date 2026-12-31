import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import SwiftUI

/// The formats at the caret, and the way to change them. It fits the narrow layout without scrolling.
struct FormatBar: View {
    let controller: EditorController
    let assist: NoteAssist

    var body: some View {
        HStack(spacing: 0) {
            HeadingMenu(controller: controller)
            separator
            inlineFormats
            separator
            lists
            MoreFormats(controller: controller)
            Spacer(minLength: NTheme.Space.xs)
            AIButton(isOn: assist.isOpen) { assist.isOpen ? assist.close() : assist.open() }
        }
        .padding(.horizontal, NTheme.Space.xs)
        .frame(height: 36)
        .background(NTheme.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(NTheme.line) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Formatação", "Formatting"))
    }

    @ViewBuilder
    private var inlineFormats: some View {
        let formats = controller.formats
        button("bold", L("Negrito (⌘B)", "Bold (⌘B)"), .bold, isOn: formats.isBold)
        button("italic", L("Itálico (⌘I)", "Italic (⌘I)"), .italic, isOn: formats.isItalic)
        button("strikethrough", L("Riscado (⇧⌘X)", "Strikethrough (⇧⌘X)"), .strikethrough, isOn: formats.isStrikethrough)
        button("chevron.left.forwardslash.chevron.right", L("Código (⌘E)", "Code (⌘E)"), .code, isOn: formats.isCode)
        button("link", L("Link (⌘K)", "Link (⌘K)"), .link, isOn: false)
    }

    @ViewBuilder
    private var lists: some View {
        let formats = controller.formats
        button("checklist", L("Tarefas (⇧⌘L)", "Checklist (⇧⌘L)"), .taskList, isOn: formats.isTaskList)
        button("list.bullet", L("Lista", "List"), .bulletList, isOn: formats.isBulletList)
        button("list.number", L("Lista numerada", "Numbered list"), .numberedList, isOn: formats.isNumberedList)
    }

    private func button(_ symbol: String, _ label: String, _ command: EditorCommand, isOn: Bool) -> some View {
        NIconButton(symbol, label: label, isSelected: isOn) { controller.perform(command) }
    }

    private var separator: some View {
        NTheme.line.frame(width: 1, height: 16).padding(.horizontal, 5).accessibilityHidden(true)
    }
}

/// Text or title, with the current choice on the button.
private struct HeadingMenu: View {
    let controller: EditorController

    var body: some View {
        let level = controller.formats.heading ?? 0
        NMenu(items(current: level), label: L("Estilo do texto", "Text style"), width: 176) { isOpen in
            HStack(spacing: 3) {
                Text(level == 0 ? "Aa" : L("T\(level)", "H\(level)")).font(NTheme.Fonts.label)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(NTheme.textSecondary)
            }
            .foregroundStyle(NTheme.textPrimary.opacity(level == 0 ? 0.78 : 1))
            .frame(width: 42, height: NTheme.minimumTarget)
            .background(isOpen || level > 0 ? NTheme.surfaceActive : .clear, in: Capsule())
        }
        .accessibilityValue(Self.name(level))
    }

    private func items(current: Int) -> [NMenuItem] {
        (0...3).map { level in
            NMenuItem(Self.name(level), isSelected: level == current) {
                controller.perform(.heading(level))
                controller.focus()
            }
        }
    }

    private static func name(_ level: Int) -> String {
        level == 0 ? L("Texto", "Text") : L("Título \(level)", "Heading \(level)")
    }
}

/// What is used less often.
private struct MoreFormats: View {
    let controller: EditorController

    var body: some View {
        NMenu(icon: "plus", label: L("Inserir", "Insert"), items: items, width: 208, alignment: .center)
    }

    private var items: [NMenuItem] {
        let formats = controller.formats
        return [
            item(L("Citação", "Quote"), "text.quote", .quote, isOn: formats.isQuote),
            item(L("Bloco de código", "Code block"), "curlybraces", .codeBlock, isOn: formats.isCodeBlock),
            item(L("Tabela", "Table"), "tablecells", .table),
            item(L("Divisória", "Divider"), "minus", .divider),
            .separator,
            item(L("Aumentar o recuo", "Indent"), "increase.indent", .indent),
            item(L("Diminuir o recuo", "Outdent"), "decrease.indent", .outdent),
            .separator,
            item(L("Buscar na nota", "Find in note"), "magnifyingglass", .find, shortcut: "⌘F"),
        ]
    }

    private func item(_ title: String, _ symbol: String, _ command: EditorCommand, isOn: Bool = false, shortcut: String? = nil) -> NMenuItem {
        NMenuItem(title, symbol: symbol, shortcut: shortcut, isSelected: isOn) {
            // Finding moves the focus by itself.
            if command != .find { controller.focus() }
            controller.perform(command)
        }
    }
}

/// The only touch of colour in the bar.
private struct AIButton: View {
    let isOn: Bool
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                Text(L("IA", "AI")).font(NTheme.Fonts.label)
            }
            .foregroundStyle(NTheme.accentText)
            .padding(.horizontal, 10)
            .frame(height: NTheme.minimumTarget)
            .background(NTheme.accent.opacity(isOn ? 0.34 : isHovered ? 0.28 : 0.2), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("j")
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nTooltip(L("Pedir à IA (⌘J)", "Ask AI (⌘J)"))
        .accessibilityLabel(L("Pedir à IA", "Ask AI"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
