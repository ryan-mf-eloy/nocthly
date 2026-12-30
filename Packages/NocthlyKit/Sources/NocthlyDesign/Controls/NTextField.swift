import NocthlyCore
import SwiftUI

/// A one-line text field, with an optional caption above and an error below.
public struct NTextField: View {
    private let placeholder: String
    @Binding private var text: String
    private let label: String?
    private let symbol: String?
    private let error: String?
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let onSubmit: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - label: caption above the field; also its VoiceOver name.
    ///   - symbol: SF Symbol inside the field.
    ///   - error: shown below in red, with a red border.
    ///   - autofocus: takes the keyboard when it appears.
    ///   - isFocused: reads and moves the keyboard focus.
    ///   - onSubmit: Return.
    public init(
        _ placeholder: String, text: Binding<String>, label: String? = nil, symbol: String? = nil, error: String? = nil,
        autofocus: Bool = false, isFocused: Binding<Bool>? = nil, onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.symbol = symbol
        self.error = error
        self.autofocus = autofocus
        externalFocus = isFocused
        self.onSubmit = onSubmit
    }

    public var body: some View {
        FieldFrame(label: label, error: error, autofocus: autofocus, externalFocus: externalFocus) { focus in
            if let symbol {
                Image(systemName: symbol).imageScale(.small).foregroundStyle(NTheme.textSecondary)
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
    private let error: String?
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let onSubmit: (@MainActor () -> Void)?

    public init(
        _ placeholder: String, text: Binding<String>, label: String? = nil, error: String? = nil,
        autofocus: Bool = false, isFocused: Binding<Bool>? = nil, onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.error = error
        self.autofocus = autofocus
        externalFocus = isFocused
        self.onSubmit = onSubmit
    }

    public var body: some View {
        FieldFrame(label: label, error: error, autofocus: autofocus, externalFocus: externalFocus) { focus in
            Image(systemName: "key.fill").imageScale(.small).foregroundStyle(NTheme.textSecondary)
            SecureField(label ?? placeholder, text: $text, prompt: fieldPrompt(placeholder))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused(focus)
                .onSubmit { onSubmit?() }
        }
    }
}

/// The search capsule. Esc clears it; the arrows can drive a list below through `onMove`.
public struct NSearchField: View {
    private let placeholder: String
    @Binding private var text: String
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let onMove: (@MainActor (Int) -> Void)?
    private let onSubmit: (@MainActor () -> Void)?
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced

    /// - Parameters:
    ///   - onMove: called with -1 and +1 for the up and down arrows.
    ///   - onSubmit: Return.
    public init(
        _ placeholder: String? = nil, text: Binding<String>, autofocus: Bool = false, isFocused: Binding<Bool>? = nil,
        onMove: (@MainActor (Int) -> Void)? = nil, onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder ?? L("Buscar…", "Search…")
        _text = text
        self.autofocus = autofocus
        externalFocus = isFocused
        self.onMove = onMove
        self.onSubmit = onSubmit
    }

    public var body: some View {
        HStack(spacing: NTheme.Space.s) {
            Image(systemName: "magnifyingglass").imageScale(.medium).foregroundStyle(NTheme.textSecondary)
            TextField(placeholder, text: $text, prompt: fieldPrompt(placeholder))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit { onSubmit?() }
                .onKeyPress(.escape) {
                    guard !text.isEmpty else { return .ignored }
                    text = ""
                    return .handled
                }
                .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                    guard let onMove else { return .ignored }
                    onMove(press.key == .upArrow ? -1 : 1)
                    return .handled
                }
            if !text.isEmpty {
                NIconButton("xmark.circle.fill", label: L("Limpar busca", "Clear search")) { text = "" }
            }
        }
        .font(NTheme.Fonts.body)
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(minHeight: 34)
        .background(NTheme.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(hasFocus ? NTheme.accent.opacity(0.8) : NTheme.line) }
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
        .suppressesSystemMenu()
        .opacity(isEnabled ? 1 : 0.4)
        .animation(NMotion.hover, value: hasFocus)
        .modifier(FocusBridge(isFocused: $isFocused, external: externalFocus, autofocus: autofocus))
    }

    private var hasFocus: Bool { forced?.isFocused ?? isFocused }
}

private func fieldPrompt(_ text: String) -> Text {
    Text(text).foregroundStyle(NTheme.textTertiary)
}

/// Caption, surface, border and error shared by the text fields.
private struct FieldFrame<Content: View>: View {
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced
    let label: String?
    let error: String?
    let autofocus: Bool
    let externalFocus: Binding<Bool>?
    @ViewBuilder let content: (FocusState<Bool>.Binding) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label {
                Text(label).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
            }
            HStack(spacing: NTheme.Space.s) { content($isFocused) }
                .font(NTheme.Fonts.body)
                .padding(.horizontal, NTheme.Space.m)
                .frame(minHeight: 34)
                .background(NTheme.surface, in: shape)
                .overlay { shape.strokeBorder(border) }
                .contentShape(shape)
                .onTapGesture { isFocused = true }
                .suppressesSystemMenu()
            if let error {
                message(error)
            }
        }
        .opacity(isEnabled ? 1 : 0.4)
        .animation(NMotion.hover, value: hasFocus)
        .modifier(FocusBridge(isFocused: $isFocused, external: externalFocus, autofocus: autofocus))
    }

    private var hasFocus: Bool { forced?.isFocused ?? isFocused }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var border: Color {
        if error != nil { return NTheme.danger.opacity(0.8) }
        return hasFocus ? NTheme.accent.opacity(0.8) : NTheme.line
    }

    private func message(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "exclamationmark.circle.fill").imageScale(.small)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(NTheme.Fonts.caption)
        .foregroundStyle(NTheme.danger)
        .accessibilityElement(children: .combine)
    }
}

/// Connects a field's own focus with an optional binding from outside.
private struct FocusBridge: ViewModifier {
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
            .task {
                // The panel becomes key in the same turn it opens; asking earlier is ignored.
                if autofocus || external?.wrappedValue == true { isFocused.wrappedValue = true }
            }
    }
}
