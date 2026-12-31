import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The name of a note and when it was edited. A search adds the line it was found in. Under the pointer, pin and delete
/// take the place of the time.
struct NoteRow: View {
    let item: NoteItem
    /// Shown by its colour, in a list of every project.
    let project: Project?
    let desk: ProjectDesk
    /// The open note, whose first line changes while it is typed.
    let document: NoteDocument?
    let terms: [String]
    let now: Date
    let isSelected: Bool
    let isListFocused: Bool
    let onOpen: @MainActor () -> Void
    let onPin: @MainActor () -> Void
    let onDelete: @MainActor () -> Void
    @State private var isHovered = false

    private var headline: NoteHeadline { document?.headline ?? item.headline }
    private var title: String {
        headline.title ?? (document?.isStored == false ? L("Nova nota", "New note") : L("Nota sem título", "Untitled note"))
    }

    var body: some View {
        Button(action: onOpen) { label }
            .buttonStyle(NoteRowStyle(isSelected: isSelected, isListFocused: isListFocused))
            .focusable(false)
            .overlay(alignment: .trailing) {
                if isHovered { actions }
            }
            .onHover { isHovered = $0 }
            .nAnimation(.press, value: isHovered)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenText)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: pinTitle) { onPin() }
            .accessibilityAction(named: L("Apagar", "Delete")) { onDelete() }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Text(lit(title, in: headline.title == nil ? NTheme.textSecondary : NTheme.textPrimary)).nText(.body).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isHovered { Color.clear.frame(width: 2 * NTheme.minimumTarget - 6, height: 1) } else { details }
            }
            if let excerpt = item.excerpt, !excerpt.isEmpty {
                Text(lit(excerpt, in: NTheme.textSecondary)).nText(.caption).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: NTheme.Space.row, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var details: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if item.note.isPinned { Image(systemName: "pin.fill").font(NTheme.Fonts.symbol(8.5)) }
            Text(NoteDates.short(item.note.updatedAt, now: now)).nText(.caption)
            NProjectDot(project, in: desk).padding(.leading, 3)
        }
        .foregroundStyle(NTheme.textTertiary)
        .fixedSize()
    }

    private var actions: some View {
        HStack(spacing: 0) {
            NIconButton(item.note.isPinned ? "pin.slash" : "pin", label: pinTitle, action: onPin)
            NIconButton("trash", label: L("Apagar", "Delete"), action: onDelete)
        }
        .padding(.trailing, -6)
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    private var pinTitle: String { item.note.isPinned ? L("Desafixar", "Unpin") : L("Fixar no topo", "Pin to the top") }

    private var spokenText: String {
        [
            title, item.note.isPinned ? L("fixada", "pinned") : nil, item.excerpt.flatMap { $0.isEmpty ? nil : $0 }, project?.name,
            NoteDates.edited(item.note.updatedAt, now: now),
        ].compactMap(\.self).joined(separator: ", ")
    }

    /// The text with what was looked for lit up.
    private func lit(_ text: String, in color: Color) -> AttributedString {
        var result = AttributedString()
        var position = text.startIndex
        func append(_ range: Range<String.Index>, _ color: Color) {
            guard !range.isEmpty else { return }
            var attributes = AttributeContainer()
            attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = color
            result += AttributedString(String(text[range]), attributes: attributes)
        }
        for match in NoteSearchText.matches(of: terms, in: text) {
            append(position..<match.lowerBound, color)
            append(match, NTheme.accentText)
            position = match.upperBound
        }
        append(position..<text.endIndex, color)
        return result
    }
}

/// The highlight reaches a little beyond the text, which lines up with the rest of the screen.
struct NoteRowStyle: ButtonStyle {
    let isSelected: Bool
    let isListFocused: Bool

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, isSelected: isSelected, isListFocused: isListFocused)
    }

    private struct Surface: View {
        let configuration: Configuration
        let isSelected: Bool
        let isListFocused: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.7 : 1)
                .background {
                    RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
                        .fill(NTheme.textPrimary.opacity(light))
                        .padding(.horizontal, -NTheme.Space.m)
                }
                .onHover { isHovered = $0 }
                .nAnimation(.press, value: isHovered)
        }

        private var light: Double {
            // Stronger while the arrows act on the list, as in any Mac list.
            if isSelected { return isListFocused ? 0.14 : 0.1 }
            return isHovered ? 0.07 : 0
        }
    }
}
