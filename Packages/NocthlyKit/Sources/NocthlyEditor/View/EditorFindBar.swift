import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Search and replace, above the text.
struct EditorFindBar: View {
    @Bindable var model: EditorModel
    let isEditable: Bool
    @State private var isFieldFocused = false

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            HStack(spacing: NTheme.Space.xs) {
                NTextField(
                    L("Buscar na nota", "Find in note"), text: $model.findQuery, symbol: "magnifyingglass", isFocused: $isFieldFocused,
                    onSubmit: submit
                )
                count
                NIconButton("chevron.up", label: L("Anterior", "Previous")) { model.engine?.moveMatch(by: -1) }
                    .disabled(model.matchCount == 0)
                NIconButton("chevron.down", label: L("Próximo", "Next")) { model.engine?.moveMatch(by: 1) }
                    .disabled(model.matchCount == 0)
                if isEditable {
                    NIconButton("arrow.2.squarepath", label: L("Substituir", "Replace"), isSelected: model.isReplacing) { model.isReplacing.toggle() }
                }
                NIconButton("xmark", label: L("Fechar busca", "Close search")) { model.engine?.closeFind() }
            }
            if isEditable, model.isReplacing { replaceRow.transition(.opacity) }
        }
        .padding(.bottom, NTheme.Space.s)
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
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: 64)
            .accessibilityLabel(countText)
    }

    private var countText: String {
        if model.findQuery.isEmpty { return "" }
        if model.matchCount == 0 { return L("Nada encontrado", "No matches") }
        return L("\(model.matchNumber) de \(model.matchCount)", "\(model.matchNumber) of \(model.matchCount)")
    }

    private var replaceRow: some View {
        HStack(spacing: NTheme.Space.s) {
            NTextField(L("Substituir por", "Replace with"), text: $model.replacement, symbol: "arrow.turn.down.right") { model.engine?.replaceMatch() }
            Group {
                NButton(L("Substituir", "Replace"), size: .small) { model.engine?.replaceMatch() }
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
