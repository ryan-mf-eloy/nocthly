import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The face and the question field. Without an AI to answer, a line that leads to the settings takes its place.
struct AskBar: View {
    @Bindable var model: HomeModel
    @State private var isFocused = false
    @State private var height: CGFloat = AskBar.restingHeight

    private static let restingHeight: CGFloat = 40
    private static let inset: CGFloat = 6

    var body: some View {
        Group {
            if model.hasAI == false { setup } else { field }
        }
        .nAnimation(.control, value: model.hasAI == false)
        .frame(height: Self.restingHeight, alignment: .top)
    }

    private var field: some View {
        HStack(alignment: .center, spacing: NTheme.Space.m) {
            face.frame(height: Self.restingHeight - 2 * Self.inset)
            NTextArea(
                placeholder, text: $model.question, lines: 1...4, isBordered: false, autofocus: true, isFocused: $isFocused,
                onPasteImage: { model.ask(withImage: $0) }, onSubmit: { model.ask() }
            )
            if !isEmpty {
                NIconButton("arrow.up", label: L("Perguntar", "Ask"), kind: .primary) { model.ask() }
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, Self.inset)
        // Grows over what is below instead of being squeezed into the row. The face sets the smallest height: a
        // frame with only a minimum would shrink to it here, however tall the text.
        .fixedSize(horizontal: false, vertical: true)
        .background(isGrown ? NTheme.surfaceRaised : NTheme.surface, in: shape)
        .overlay { shape.strokeBorder(isFocused ? NTheme.textTertiary : NTheme.line) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .animation(NMotion.hover, value: isFocused)
        .nAnimation(.control, value: isEmpty)
    }

    private var setup: some View {
        NRow(L("Escolha uma IA para perguntar por aqui", "Choose an AI to ask from here")) {
            model.open(.settings(.ai))
        } leading: {
            face
        } trailing: {
            HStack(spacing: NTheme.Space.xs) {
                Text(L("Ajustes", "Settings"))
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
            }
        }
        .padding(.horizontal, NTheme.Space.xs)
        .frame(height: Self.restingHeight)
        .background(NTheme.surface, in: shape)
    }

    private var face: some View {
        NocthlyFace(mood: mood)
            .foregroundStyle(NTheme.textPrimary)
            .frame(height: 20)
    }

    private var mood: NocthlyFace.Mood {
        if model.isAssistantWorking { return .thinking }
        guard let live = model.live else { return .neutral }
        return switch live.status {
        case .listening: .listening
        case .preparing, .finishing: .thinking
        case .failed: .error
        }
    }

    private var placeholder: String {
        model.live == nil
            ? L("Pergunte qualquer coisa", "Ask anything")
            : L("Pergunte sobre a reunião ou qualquer outra coisa", "Ask about the meeting or anything else")
    }

    private var isEmpty: Bool { model.question.allSatisfy(\.isWhitespace) }
    private var isGrown: Bool { height > Self.restingHeight + 1 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.restingHeight / 2, style: .continuous) }
}
