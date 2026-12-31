import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Shows a global shortcut and records a new one when clicked.
///
/// The keys lie on the panel itself. A click makes room for the new ones, which go down while they are held. Esc cancels
/// and Delete removes the shortcut. Problems are explained below the keys. Nothing opens a window, unlike the recorder
/// of KeyboardShortcuts, whose alerts screen sharing would show.
public struct NShortcutRecorder: View {
    public enum Size: Sendable {
        /// For the right side of a row in a list.
        case regular
        /// For the right side of the row that matters most: keys to look at.
        case medium
        /// The point of the screen, in its centre: keys as big as real ones.
        case large
    }

    public enum Event: Hashable, Sendable {
        case started, stopped, saved, removed
        case rejected(ShortcutProblem)
    }

    /// A state to freeze in a snapshot.
    public enum Preview: Hashable, Sendable {
        /// Waiting for keys, with these modifiers held.
        case recording(held: [String])
        case rejected(ShortcutProblem)
    }

    @State private var model: ShortcutRecorderModel
    private let store: HotkeyStore
    private let size: Size
    private let isLit: Bool
    private let onEvent: ((Event) -> Void)?

    /// - Parameters:
    ///   - isLit: draws the keys as pressed. Not in the regular size.
    ///   - store: where the shortcut is kept; use `HotkeyStore.inMemory()` in snapshots.
    ///   - onEvent: what happens while recording, for whoever wants to react.
    public init(
        hotkey: Hotkey, size: Size = .regular, isLit: Bool = false, store: HotkeyStore = .shared,
        preview: Preview? = nil, onEvent: ((Event) -> Void)? = nil
    ) {
        self.size = size
        self.isLit = isLit
        self.store = store
        self.onEvent = onEvent
        _model = State(initialValue: preview.map { ShortcutRecorderModel(hotkey: hotkey, store: store, preview: $0) }
            ?? ShortcutRecorderModel(hotkey: hotkey, store: store))
    }

    public var body: some View {
        content
            .onAppear { model.onEvent = onEvent }
            .onDisappear { model.stop() }
            .onChange(of: model.problem) { _, problem in
                if let problem { AccessibilityNotification.Announcement(problem.message).post() }
            }
            .nAnimation(.control, value: model.isRecording)
            .nAnimation(.control, value: model.problem)
    }

    @ViewBuilder
    private var content: some View {
        switch size {
        case .regular: RowRecorder(model: model, side: nil, isLit: false)
        case .medium: RowRecorder(model: model, side: 40, isLit: isLit)
        case .large: LargeRecorder(model: model, isLit: isLit)
        }
    }
}

/// The keys in every size: a button that starts recording and, behind it, the view that takes the keys.
private struct RecorderField<Content: View>: View {
    let model: ShortcutRecorderModel
    @ViewBuilder let content: Content
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    var body: some View {
        Button { model.start() } label: {
            content
                .background(NTheme.textPrimary.opacity(model.isRecording ? 0.1 : isHovered ? 0.07 : 0), in: shape)
                .focusRing(isFocused && !model.isRecording, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .keyboardZone()
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .onChange(of: model.isRecording) { _, isRecording in if !isRecording { returnKeyboard() } }
        .background { KeyCatcher(model: model, isListening: model.isRecording) }
        .accessibilityLabel(L("Atalho para “\(model.hotkey.title)”", "Shortcut for “\(model.hotkey.title)”"))
        .accessibilityValue(value)
        .accessibilityHint(model.isRecording ? "" : L("Grava um novo atalho", "Records a new shortcut"))
        .accessibilityAction(named: L("Remover atalho", "Remove shortcut")) { model.remove() }
        .accessibilityAction(named: L("Restaurar padrão", "Restore default")) { model.reset() }
    }

    private var value: String {
        if model.isRecording { return L("Aperte as teclas", "Press the keys") }
        return model.caps.isEmpty ? L("Sem atalho", "No shortcut") : ShortcutKeys.spoken(model.caps)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}

/// The keys of the shortcut, or the ones held while a new one is recorded, or the words that stand for none.
private struct RecorderKeys: View {
    let model: ShortcutRecorderModel
    /// `nil` for the small caps of a list.
    let side: CGFloat?
    let isLit: Bool

    var body: some View {
        let caps = model.isRecording ? model.held : model.caps
        if caps.isEmpty {
            Text(model.isRecording ? L("Aperte as teclas", "Press the keys") : L("Sem atalho", "No shortcut"))
                .nText(side == nil ? .caption : .body, model.isRecording ? NTheme.textPrimary : NTheme.textSecondary)
                .transition(.opacity)
        } else if let side {
            NKeycaps(caps.joined(), pressed: isLit || model.isRecording ? Set(caps) : [], side: side).transition(.opacity)
        } else {
            NShortcutHint(caps.joined()).transition(.opacity)
        }
    }
}

private struct RowRecorder: View {
    let model: ShortcutRecorderModel
    let side: CGFloat?
    let isLit: Bool

    /// The room between the keys and the edge of what lights up under the pointer, which goes beyond the row.
    private var bleed: CGFloat { side == nil ? NTheme.Space.xs : NTheme.Space.s }

    var body: some View {
        VStack(alignment: .trailing, spacing: NTheme.Space.xs) {
            HStack(spacing: NTheme.Space.xs) {
                sideButton
                RecorderField(model: model) {
                    RecorderKeys(model: model, side: side, isLit: isLit)
                        .padding(bleed)
                        .frame(minWidth: NTheme.minimumTarget, minHeight: max(side ?? 0, NTheme.minimumTarget - bleed * 2) + bleed * 2)
                }
                .padding(.trailing, -bleed)
            }
            RecorderNote(model: model, alignment: .trailing).frame(maxWidth: 260, alignment: .trailing)
        }
    }

    /// Clear while recording, restore while the shortcut is not the default one.
    @ViewBuilder
    private var sideButton: some View {
        if model.isRecording {
            if !model.caps.isEmpty {
                NIconButton("delete.left", label: L("Remover atalho", "Remove shortcut")) { model.remove() }
                    .transition(.opacity)
            }
        } else if !model.store.isDefault(model.hotkey) {
            NIconButton("arrow.counterclockwise", label: L("Restaurar padrão", "Restore default")) { model.reset() }
                .transition(.opacity)
        }
    }
}

private struct LargeRecorder: View {
    let model: ShortcutRecorderModel
    let isLit: Bool
    private static let side: CGFloat = 58

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            RecorderField(model: model) {
                RecorderKeys(model: model, side: Self.side, isLit: isLit)
                    .frame(minWidth: 160, minHeight: Self.side)
                    .padding(NTheme.Space.m)
            }
            if model.isRecording || model.problem != nil {
                RecorderNote(model: model, alignment: .center)
            } else {
                Text(L("Clique para trocar", "Click to change")).nText(.caption, NTheme.textTertiary).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// What to do while recording, or what is wrong with the last combination.
private struct RecorderNote: View {
    @Environment(\.nHasKeyboard) private var hasKeyboard
    let model: ShortcutRecorderModel
    let alignment: TextAlignment

    var body: some View {
        if let problem = model.problem {
            Text(problem.message)
                .nText(.caption, NTheme.warning)
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
        } else if model.isRecording, hasKeyboard {
            Text(L("Esc cancela, Delete remove", "Esc cancels, Delete removes")).nText(.caption, NTheme.textSecondary).transition(.opacity)
        }
    }
}
