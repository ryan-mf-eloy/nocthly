import Accessibility
import AppKit
import NocthlyCore
import SwiftUI

/// How large a field is. All of them are a line on the panel, never a box.
public nonisolated enum NFieldSize: CaseIterable, Sendable {
    case regular
    /// One line that takes anything, such as a link to paste.
    case large
    /// The line that is the point of the screen. It has no rule below.
    case display

    var style: NTextStyle {
        switch self {
        case .regular: .body
        case .large: .reading
        case .display: .display
        }
    }

    var height: CGFloat {
        switch self {
        case .regular: 32
        case .large: 38
        case .display: 40
        }
    }
}

/// A one-line text field, with an optional caption above and an error below.
public struct NTextField: View {
    private let placeholder: String
    @Binding private var text: String
    private let label: String?
    private let symbol: String?
    private let size: NFieldSize
    private let error: String?
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let onSubmit: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - label: caption above the field; also its VoiceOver name.
    ///   - symbol: SF Symbol before the text.
    ///   - error: shown below in red, with a red rule.
    ///   - autofocus: is where the person writes if the keyboard is here, or comes.
    ///   - isFocused: reads and moves the keyboard focus.
    ///   - onSubmit: Return.
    public init(
        _ placeholder: String, text: Binding<String>, label: String? = nil, symbol: String? = nil,
        size: NFieldSize = .regular, error: String? = nil, autofocus: Bool = false, isFocused: Binding<Bool>? = nil,
        onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.symbol = symbol
        self.size = size
        self.error = error
        self.autofocus = autofocus
        externalFocus = isFocused
        self.onSubmit = onSubmit
    }

    public var body: some View {
        FieldFrame(label: label, size: size, error: error, autofocus: autofocus, externalFocus: externalFocus) { focus in
            if let symbol {
                Image(systemName: symbol).font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
            TextField(label ?? placeholder, text: $text, prompt: fieldPrompt(placeholder))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused(focus)
                .onSubmit { onSubmit?() }
        }
    }
}

/// A field for keys and passwords. The value is never shown.
public struct NSecureField: View {
    private let placeholder: String
    @Binding private var text: String
    private let label: String?
    private let size: NFieldSize
    private let error: String?
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let onSubmit: (@MainActor () -> Void)?

    public init(
        _ placeholder: String, text: Binding<String>, label: String? = nil, size: NFieldSize = .regular, error: String? = nil,
        autofocus: Bool = false, isFocused: Binding<Bool>? = nil, onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.size = size
        self.error = error
        self.autofocus = autofocus
        externalFocus = isFocused
        self.onSubmit = onSubmit
    }

    public var body: some View {
        FieldFrame(label: label, size: size, error: error, autofocus: autofocus, externalFocus: externalFocus) { focus in
            Image(systemName: "key").font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
            SecureField(label ?? placeholder, text: $text, prompt: fieldPrompt(placeholder))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused(focus)
                .onSubmit { onSubmit?() }
        }
    }
}

/// The search line. Esc clears it; the arrows can drive a list below through `onMove`.
public struct NSearchField: View {
    private let placeholder: String
    @Binding private var text: String
    private let collapses: Bool
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let onKey: (@MainActor (KeyPress) -> KeyPress.Result)?
    private let onMove: (@MainActor (Int) -> Void)?
    private let onSubmit: (@MainActor () -> Void)?
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced
    @Environment(\.nHasKeyboard) private var hasKeyboard

    /// - Parameters:
    ///   - collapses: just a magnifying glass until it is clicked, for the header of a screen.
    ///   - onKey: asked about every key before the text gets it, where the field drives something that needs more than
    ///     `onMove`. Never while a word is composed.
    ///   - onMove: called with -1 and +1 for the up and down arrows.
    ///   - onSubmit: Return.
    public init(
        _ placeholder: String? = nil, text: Binding<String>, collapses: Bool = false, autofocus: Bool = false,
        isFocused: Binding<Bool>? = nil, onKey: (@MainActor (KeyPress) -> KeyPress.Result)? = nil,
        onMove: (@MainActor (Int) -> Void)? = nil, onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder ?? L("Buscar", "Search")
        _text = text
        self.collapses = collapses
        self.autofocus = autofocus
        externalFocus = isFocused
        self.onKey = onKey
        self.onMove = onMove
        self.onSubmit = onSubmit
    }

    public var body: some View {
        HStack(spacing: isOpen ? NTheme.Space.xs : 0) {
            NIconButton("magnifyingglass", label: isOpen ? "" : placeholder) { isFocused = true }
                .allowsHitTesting(!isOpen)
                // Only a drawing once the field is there, and one without a name.
                .accessibilityHidden(isOpen)
            TextField(placeholder, text: $text, prompt: fieldPrompt(placeholder))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit { onSubmit?() }
                .onKeyPress(phases: [.down, .repeat]) { press in
                    guard let onKey, NSTextInputContext.current?.client.hasMarkedText() != true else { return .ignored }
                    return onKey(press)
                }
                .onKeyPress(.escape) {
                    guard !text.isEmpty else {
                        guard collapses else { return .ignored }
                        isFocused = false
                        return .handled
                    }
                    text = ""
                    return .handled
                }
                .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                    guard let onMove else { return .ignored }
                    onMove(press.key == .upArrow ? -1 : 1)
                    return .handled
                }
                // Kept in the tree while closed, or it could not take the keyboard when it opens.
                .frame(maxWidth: isOpen ? .infinity : 0)
                .opacity(isOpen ? 1 : 0)
                .clipped()
            if !text.isEmpty {
                NIconButton("xmark", label: L("Limpar busca", "Clear search")) { text = "" }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .nText(.body)
        .frame(minHeight: NTheme.minimumTarget)
        .frame(maxWidth: isOpen ? (collapses ? 200 : .infinity) : NTheme.minimumTarget)
        .background(NTheme.textPrimary.opacity(isOpen ? 0.08 : 0), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
        // In a header the glass lines up by its drawing, and the open field by its surface.
        .padding(.trailing, collapses && isOpen ? headerOverhang : 0)
        .keyboardZone()
        .suppressesSystemMenu()
        .opacity(isEnabled ? 1 : 0.38)
        .nAnimation(.control, value: isOpen)
        .nAnimation(.control, value: text.isEmpty)
        .modifier(FocusBridge(isFocused: $isFocused, external: externalFocus, autofocus: autofocus))
    }

    private var isOpen: Bool { !collapses || forced?.isFocused ?? (isFocused && hasKeyboard) || !text.isEmpty }
}

private func fieldPrompt(_ text: String) -> Text {
    Text(text).foregroundStyle(NTheme.textTertiary)
}

/// Caption, text, the rule that lights up with the keyboard, and the error.
private struct FieldFrame<Content: View>: View {
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced
    @Environment(\.nHasKeyboard) private var hasKeyboard
    let label: String?
    let size: NFieldSize
    let error: String?
    let autofocus: Bool
    let externalFocus: Binding<Bool>?
    @ViewBuilder let content: (FocusState<Bool>.Binding) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let label {
                Text(label).nText(.caption, NTheme.textSecondary).accessibilityHidden(true)
            }
            HStack(spacing: NTheme.Space.m - 2) { content($isFocused) }
                .nText(size.style)
                .frame(minHeight: size.height)
                .contentShape(Rectangle())
                .onTapGesture { isFocused = true }
                .keyboardZone()
                .suppressesSystemMenu()
            if size != .display { rule }
            if let error {
                message(error).padding(.top, 6).transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
        .opacity(isEnabled ? 1 : 0.38)
        .nAnimation(.control, value: hasFocus)
        .nAnimation(.control, value: error)
        // It appears below, away from where the person is writing.
        .onChange(of: error) { _, error in if let error { AccessibilityNotification.Announcement(error).post() } }
        .modifier(FocusBridge(isFocused: $isFocused, external: externalFocus, autofocus: autofocus))
    }

    private var hasFocus: Bool { forced?.isFocused ?? (isFocused && hasKeyboard) }

    private var rule: some View {
        NDivider()
            .overlay(alignment: .leading) {
                // Grows from where the text starts.
                Rectangle()
                    .fill(error == nil ? NTheme.textPrimary.opacity(0.7) : NTheme.danger)
                    .frame(height: 1)
                    .scaleEffect(x: hasFocus || error != nil ? 1 : 0, anchor: .leading)
            }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .nText(.caption, NTheme.danger)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Connects a field's own focus with an optional binding from outside.
private struct FocusBridge: ViewModifier {
    @Environment(\.nWritingTurn) private var turn
    let isFocused: FocusState<Bool>.Binding
    let external: Binding<Bool>?
    let autofocus: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: isFocused.wrappedValue) { _, new in
                if let external, external.wrappedValue != new { external.wrappedValue = new }
            }
            .onChange(of: external?.wrappedValue) { _, new in
                if let new, isFocused.wrappedValue != new { isFocused.wrappedValue = new }
            }
            .onChange(of: turn) { if autofocus { isFocused.wrappedValue = true } }
            .task {
                // Ready to write in. The keyboard itself only comes when the person asks for it.
                if autofocus || external?.wrappedValue == true { isFocused.wrappedValue = true }
            }
    }
}
