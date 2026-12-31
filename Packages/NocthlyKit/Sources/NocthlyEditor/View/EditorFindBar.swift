import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Find in the note: one line at the top right, over the text and as wide as it needs.
struct EditorFindBar: View {
    @Bindable var model: EditorModel
    let isEditable: Bool
    @State private var isFieldFocused = false

    private static let fieldWidth: CGFloat = 168

    var body: some View {
        // The two fields start at the same place, and the bar as a whole is on the right.
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            HStack(spacing: 0) {
                NTextField(L("Buscar na nota", "Find in note"), text: $model.findQuery, isFocused: $isFieldFocused, onSubmit: submit)
                    .frame(maxWidth: Self.fieldWidth)
                count.padding(.horizontal, NTheme.Space.s)
                Group {
                    NIconButton("chevron.up", label: L("Anterior", "Previous")) { model.engine?.moveMatch(by: -1) }
                    NIconButton("chevron.down", label: L("Próximo", "Next")) { model.engine?.moveMatch(by: 1) }
                }
                .disabled(model.matchCount == 0)
                if isEditable {
                    NIconButton("arrow.2.squarepath", label: L("Substituir", "Replace"), isSelected: model.isReplacing) { model.isReplacing.toggle() }
                }
                NIconButton("xmark", label: L("Fechar busca", "Close search")) { model.engine?.closeFind() }
            }
            if isEditable, model.isReplacing { replaceRow.transition(.opacity) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.bottom, NTheme.Space.xs)
        .nAnimation(.control, value: model.isReplacing)
        .onKeyPress(.escape) {
            model.engine?.closeFind()
            return .handled
        }
        .onChange(of: model.findQuery) { model.engine?.search() }
        .onChange(of: model.findRequests, initial: true) {
            // Asking for the search again brings the keyboard back to it.
            isFieldFocused = false
            Task { isFieldFocused = true }
        }
    }

    private var count: some View {
        Text(countText)
            .font(NTheme.Fonts.number(11))
            .foregroundStyle(NTheme.textSecondary)
            .contentTransition(.numericText(value: Double(model.matchNumber)))
            .nAnimation(.control, value: model.matchNumber)
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: 40)
            .accessibilityLabel(countText)
    }

    private var countText: String {
        if model.findQuery.isEmpty { return "" }
        if model.matchCount == 0 { return L("Nada", "None") }
        return L("\(model.matchNumber) de \(model.matchCount)", "\(model.matchNumber) of \(model.matchCount)")
    }

    private var replaceRow: some View {
        HStack(spacing: NTheme.Space.s) {
            NTextField(L("Trocar por", "Replace with"), text: $model.replacement) { model.engine?.replaceMatch() }
                .frame(maxWidth: Self.fieldWidth)
            Group {
                NButton(L("Trocar", "Replace"), size: .small) { model.engine?.replaceMatch() }
                NButton(L("Todas", "All"), size: .small) { model.engine?.replaceAllMatches() }
            }
            .disabled(model.matchCount == 0)
        }
    }

    private func submit() {
        let isBackwards = NSApplication.shared.currentEvent?.modifierFlags.contains(.shift) == true
        model.engine?.moveMatch(by: isBackwards ? -1 : 1)
        // Return in a field may let the keyboard go.
        isFieldFocused = true
    }
}
