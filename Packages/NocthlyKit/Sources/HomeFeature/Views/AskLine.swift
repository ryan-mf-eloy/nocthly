import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The face and the line that does everything.
struct AskLine: View {
    @Bindable var model: HomeModel
    let shortcut: String
    let onFailure: @MainActor (any Error) -> Void
    @Environment(\.nHasKeyboard) private var hasKeyboard

    private static let height: CGFloat = 40

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.m) {
            NocthlyFace(mood: mood)
                .foregroundStyle(NTheme.textPrimary)
                .frame(height: 24)
                .frame(height: Self.height)
                .contentShape(Rectangle())
                .onTapGesture { model.write() }
            NTextArea(
                L("Pergunte, busque ou anote", "Ask, search or take a note"), text: $model.question, lines: 1...4, style: .display,
                isBordered: false, autofocus: true, voice: model.dictation, onPasteImage: { model.ask(withImage: $0) },
                onFiles: { model.ask(withFiles: $0) }, onKey: { use($0) }, onSubmit: { confirm() }
            )
            .padding(.vertical, 6)
            HStack(spacing: NTheme.Space.xs) {
                // While somebody speaks, only their button is there.
                if !model.dictation.isOn { trailing }
                NDictationButton(model.dictation)
            }
            .frame(height: Self.height)
        }
        .nAnimation(.control, value: model.isTyping)
        .nAnimation(.control, value: hasKeyboard)
        .nAnimation(.control, value: model.dictation.isOn)
        .nAnimation(.control, value: model.hasAI)
    }

    @ViewBuilder private var trailing: some View {
        if model.isTyping {
            NIconButton("xmark", label: L("Limpar", "Clear")) { model.clear() }.transition(.opacity)
        } else if model.hasAI == false {
            NButton(L("Conectar uma IA", "Connect an AI"), symbol: "sparkle", kind: .ghost, size: .small) { model.open(.settings(.ai)) }
                .transition(.opacity)
        } else if !hasKeyboard, !shortcut.isEmpty {
            NKeycaps(shortcut, side: 24)
                .opacity(0.6)
                .contentShape(Rectangle())
                .onTapGesture { model.write() }
                .transition(.opacity)
        }
    }

    private func use(_ key: NFieldKey) -> Bool {
        guard model.isTyping else { return false }
        switch key {
        case .up: model.moveChoice(by: -1)
        case .down: model.moveChoice(by: 1)
        case .optionReturn: perform(.note)
        case .escape: model.clear()
        case .tab: return false
        }
        return true
    }

    private func confirm() { if model.isTyping { perform(model.choice) } }

    private func perform(_ choice: HomeModel.Choice) {
        Task { do { try await model.perform(choice) } catch { onFailure(error) } }
    }

    private var mood: NocthlyFace.Mood {
        if model.dictation.phase == .listening { return .listening }
        if model.isAssistantWorking { return .thinking }
        guard let live = model.live else { return .neutral }
        return switch live.status {
        case .listening: .listening
        case .preparing, .finishing: .thinking
        case .failed: .error
        }
    }
}
