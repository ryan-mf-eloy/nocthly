import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Erasing, one kind of data at a time or everything. Always asks first, and says how many go.
struct ErasureFold: View {
    @Bindable var model: SettingsModel

    private var erasure: ErasureModel { model.erasure }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsFoldRow(
                title: SettingID.erasure.title, value: erasure.count.map { ErasureText.amount(.everything, $0) },
                isOpen: $model.unfolded[isOpen: .erasure]
            ) {
                ForEach(DataScope.allCases, id: \.self) { row($0) }
            }
            if let problem = erasure.problem { ProblemText(problem).padding(.bottom, NTheme.Space.s) }
        }
        .modifier(ErasureQuestion(model: model))
    }

    private func row(_ scope: DataScope) -> some View {
        let isBlocked = model.calls.isAssisting && (scope == .meetings || scope == .everything)
        return SettingsRow(
            ErasureText.title(of: scope), detail: isBlocked ? L("Encerre a reunião em curso antes", "End the current meeting first") : nil
        ) {
            HStack(spacing: NTheme.Space.m) {
                if let count = erasure.count {
                    Text("\(count[scope])").font(NTheme.Fonts.number()).foregroundStyle(NTheme.textSecondary).contentTransition(.numericText())
                }
                NButton(
                    L("Apagar", "Erase"), kind: scope == .everything ? .danger : .secondary, size: .small, isLoading: erasure.erasing == scope
                ) { erasure.asking = scope }
                    .disabled(isBlocked || erasure.erasing != nil || (erasure.count?[scope] ?? 0) == 0)
                    .accessibilityLabel(L("Apagar \(ErasureText.title(of: scope))", "Erase \(ErasureText.title(of: scope))"))
            }
        }
    }
}

/// Asks before erasing. For wherever erasing starts.
struct ErasureQuestion: ViewModifier {
    let model: SettingsModel

    func body(content: Content) -> some View {
        @Bindable var erasure = model.erasure
        let count = erasure.count ?? StoredDataCount()
        let scope = erasure.asking ?? .conversations
        content.nConfirm(
            isPresented: $erasure.isAsking,
            title: ErasureText.question(scope, count),
            message: ErasureText.consequence(scope, count, isMirrored: model.settings.settings.folder(for: .notes, exists: { _ in true }) != nil),
            confirmTitle: ErasureText.confirmation(scope), isDestructive: true
        ) {
            model.erase(scope)
        }
    }
}
