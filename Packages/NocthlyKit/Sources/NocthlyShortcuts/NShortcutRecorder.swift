import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Shows a global shortcut and records a new one when clicked.
///
/// Esc cancels and Delete removes the shortcut. Problems are explained below the field. Nothing opens a window,
/// unlike the recorder of KeyboardShortcuts, whose alerts screen sharing would show.
public struct NShortcutRecorder: View {
    public enum Size: Sendable {
        /// A field for the right side of a row.
        case regular
        /// Keys as big as real ones, filling the width.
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
    ///   - isLit: draws the keys as pressed; only in the large size.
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
        case .regular: RegularRecorder(model: model)
        case .large: LargeRecorder(model: model, isLit: isLit)
        }
    }
}

/// The field in both sizes: a button that starts recording and, behind it, the view that takes the keys.
private struct RecorderField<Content: View>: View {
    let model: ShortcutRecorderModel
    let cornerRadius: CGFloat
    @ViewBuilder let content: Content
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    var body: some View {
        Button { model.start() } label: {
            content
                .background(background, in: shape)
                .overlay { shape.strokeBorder(border, lineWidth: model.isRecording ? 1.5 : 1) }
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

    private var background: Color {
        if model.isRecording { return NTheme.accent.opacity(0.14) }
        return isHovered ? NTheme.surfaceActive : NTheme.surface
    }

    private var border: Color {
        guard model.isRecording else { return NTheme.line }
        return model.problem == nil ? NTheme.accent : NTheme.warning
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }
}

private struct RegularRecorder: View {
    let model: ShortcutRecorderModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: NTheme.Space.xs) {
                sideButton
                RecorderField(model: model, cornerRadius: NTheme.Radius.control) {
                    label
                        .padding(.horizontal, NTheme.Space.s)
                        .frame(minWidth: 124, minHeight: 32)
                }
            }
            .background { KeyCatcher(model: model, isListening: model.isRecording) }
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

    @ViewBuilder
    private var label: some View {
        if model.isRecording {
            if model.held.isEmpty {
                Text(L("Aperte as teclas", "Press the keys")).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
            } else {
                NKeyCaps(model.held)
            }
        } else if model.caps.isEmpty {
            Text(L("Sem atalho", "No shortcut")).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
        } else {
            NKeyCaps(model.caps)
        }
    }
}

private struct LargeRecorder: View {
    let model: ShortcutRecorderModel
    let isLit: Bool

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            RecorderField(model: model, cornerRadius: NTheme.Radius.card) {
                VStack(spacing: NTheme.Space.m) {
                    keys.frame(height: NKeyCaps.Size.large.side)
                    Text(caption).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                }
                .padding(.vertical, NTheme.Space.xl)
                .frame(maxWidth: .infinity)
            }
            .background { KeyCatcher(model: model, isListening: model.isRecording) }
            RecorderNote(model: model, alignment: .center, showsHint: false)
        }
    }

    @ViewBuilder
    private var keys: some View {
        let caps = model.isRecording ? model.held : model.caps
        if caps.isEmpty {
            Text(model.isRecording ? L("Aperte as teclas", "Press the keys") : L("Sem atalho", "No shortcut"))
                .font(NTheme.Fonts.title)
                .foregroundStyle(NTheme.textSecondary)
        } else {
            NKeyCaps(caps, size: .large, isPressed: isLit)
        }
    }

    private var caption: String {
        model.isRecording ? RecorderNote.hint : L("Clique para trocar", "Click to change")
    }
}

/// What to do while recording, or what is wrong with the last combination.
private struct RecorderNote: View {
    let model: ShortcutRecorderModel
    let alignment: TextAlignment
    var showsHint = true

    static var hint: String { L("Esc cancela, Delete remove", "Esc cancels, Delete removes") }

    var body: some View {
        if let problem = model.problem {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill").imageScale(.small)
                Text(problem.message).multilineTextAlignment(alignment).fixedSize(horizontal: false, vertical: true)
            }
            .font(NTheme.Fonts.caption)
            .foregroundStyle(NTheme.warning)
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        } else if model.isRecording, showsHint {
            Text(Self.hint).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).transition(.opacity)
        }
    }
}
