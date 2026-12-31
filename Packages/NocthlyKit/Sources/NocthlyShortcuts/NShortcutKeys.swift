import AppKit
import KeyboardShortcuts
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A shortcut as the keys of a keyboard. They go down together with the person's own, and a click records another one
/// right there, without a field around them.
///
/// What to do and what went wrong are said by whoever shows it, from `onEvent`.
public struct NShortcutKeys: View {
    @State private var model: ShortcutRecorderModel
    @State private var held: Set<String>
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.nReturnKeyboard) private var returnKeyboard
    private let store: HotkeyStore
    private let isComplete: Bool
    private let side: CGFloat
    private let isFrozen: Bool
    private let onEvent: ((NShortcutRecorder.Event) -> Void)?

    /// - Parameters:
    ///   - isComplete: the whole shortcut was just pressed, so every key is down.
    ///   - preview: a state of the recording to freeze in a snapshot.
    ///   - previewHeld: keys that are down in a snapshot.
    public init(
        hotkey: Hotkey, isComplete: Bool = false, side: CGFloat = 58, store: HotkeyStore = .shared,
        preview: NShortcutRecorder.Preview? = nil, previewHeld: Set<String> = [],
        onEvent: ((NShortcutRecorder.Event) -> Void)? = nil
    ) {
        self.store = store
        self.isComplete = isComplete
        self.side = side
        self.onEvent = onEvent
        isFrozen = preview != nil || !previewHeld.isEmpty
        _held = State(initialValue: previewHeld)
        _model = State(initialValue: preview.map { ShortcutRecorderModel(hotkey: hotkey, store: store, preview: $0) }
            ?? ShortcutRecorderModel(hotkey: hotkey, store: store))
    }

    public var body: some View {
        Button { model.start() } label: {
            NKeycaps(caps.joined(), pressed: pressed, side: side)
                .opacity(isWaiting ? 0.4 : isHovered && !model.isRecording ? 0.85 : 1)
                .contentShape(Rectangle())
                .focusRing(isFocused && !model.isRecording, in: RoundedRectangle(cornerRadius: NTheme.Radius.popover, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardZone()
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nAnimation(.control, value: caps)
        .nAnimation(.control, value: isWaiting)
        .background { KeyCatcher(model: model, isListening: model.isRecording) }
        .task { if !isFrozen { await followKeys() } }
        .onAppear { model.onEvent = onEvent }
        .onDisappear { model.stop() }
        .onChange(of: model.isRecording) { _, isRecording in if !isRecording { returnKeyboard() } }
        .accessibilityLabel(L("Atalho para “\(model.hotkey.title)”", "Shortcut for “\(model.hotkey.title)”"))
        .accessibilityValue(model.isRecording ? L("Aperte as teclas novas", "Press the new keys") : ShortcutKeys.spoken(model.caps))
        .accessibilityHint(model.isRecording ? "" : L("Troca o atalho", "Changes the shortcut"))
    }

    /// The keyboard stays with the app in front, so no event tells which keys are down. macOS says it of the modifiers,
    /// and only of them, to whoever asks.
    private func followKeys() async {
        var quiet = 0
        while !Task.isCancelled {
            let now = Set(ShortcutKeys.caps(NSEvent.modifierFlags).map(Self.unbroken))
            quiet = now == held ? quiet + 1 : 0
            if now != held { held = now }
            // After two minutes nobody is trying it out.
            do { try await Task.sleep(for: .milliseconds(quiet < 2400 ? 50 : 500)) } catch { return }
        }
    }

    /// Recording, and no key is down yet: the old ones wait in the background.
    private var isWaiting: Bool { model.isRecording && model.held.isEmpty }

    private var caps: [String] { (isWaiting || !model.isRecording ? model.caps : model.held).map(Self.unbroken) }

    private var pressed: Set<String> {
        if model.isRecording { return Set(model.held) }
        return isComplete ? Set(caps) : held
    }

    /// `NKeycaps` takes a space for the end of a key.
    private static func unbroken(_ key: String) -> String { key.replacingOccurrences(of: " ", with: "\u{A0}") }
}
