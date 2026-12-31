import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Title, first line and date of a note. Pin and delete take the place of the date under the pointer.
struct NoteRow: View {
    let item: NoteItem
    /// The open note, whose first lines change while they are typed.
    let document: NoteDocument?
    let terms: [String]
    let now: Date
    let isSelected: Bool
    let isListFocused: Bool
    let showsLine: Bool
    let onOpen: @MainActor () -> Void
    let onPin: @MainActor () -> Void
    let onDelete: @MainActor () -> Void
    @State private var isHovered = false

    private var headline: NoteHeadline { document?.headline ?? item.headline }
    private var isNew: Bool { document?.isStored == false }
    private var title: String {
        headline.title ?? (isNew ? L("Nova nota", "New note") : L("Nota sem título", "Untitled note"))
    }
    private var excerpt: String { item.excerpt ?? headline.excerpt }

    var body: some View {
        Button(action: onOpen) { label }
            .buttonStyle(RowStyle())
            .focusable(false)
            .background(background, in: shape)
            .overlay(alignment: .bottom) {
                if showsLine { NTheme.line.frame(height: 1).padding(.horizontal, 10) }
            }
            .overlay(alignment: .topTrailing) {
                if isHovered { actions }
            }
            .onHover { isHovered = $0 }
            .animation(NMotion.hover, value: isHovered)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenText)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: pinTitle) { onPin() }
            .accessibilityAction(named: L("Apagar", "Delete")) { onDelete() }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if item.note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(NTheme.warning)
                        .rotationEffect(.degrees(45))
                }
                Text(highlighted(title, color: headline.title == nil ? NTheme.textSecondary : NTheme.textPrimary))
                    .font(NTheme.Fonts.label)
                    .lineLimit(1)
                Spacer(minLength: NTheme.Space.xs)
                Text(NoteDates.short(item.note.updatedAt, now: now))
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.textTertiary)
                    .fixedSize()
                    .opacity(isHovered ? 0 : 1)
            }
            if !excerpt.isEmpty {
                Text(highlighted(excerpt, color: NTheme.textSecondary))
                    .font(NTheme.Fonts.caption)
                    .lineLimit(item.excerpt == nil ? 1 : 2)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 0) {
            NIconButton(item.note.isPinned ? "pin.slash" : "pin", label: pinTitle, action: onPin)
            NIconButton("trash", label: L("Apagar", "Delete"), action: onDelete)
        }
        .background(NTheme.surfaceRaised, in: Capsule())
        .padding(3)
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    private var pinTitle: String { item.note.isPinned ? L("Desafixar", "Unpin") : L("Fixar no topo", "Pin to the top") }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var background: Color {
        // Stronger while the arrows act on the list, as in any Mac list.
        if isSelected { return isListFocused ? NTheme.surfacePressed : NTheme.surfaceActive }
        return isHovered ? NTheme.surface : .clear
    }

    private var spokenText: String {
        [
            title, item.note.isPinned ? L("fixada", "pinned") : nil, excerpt.isEmpty ? nil : excerpt,
            NoteDates.edited(item.note.updatedAt, now: now),
        ].compactMap(\.self).joined(separator: ", ")
    }

    private func highlighted(_ text: String, color: Color) -> AttributedString {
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

private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
