import SwiftUI

/// A small set of choices, one of them on. Left and right arrows move the selection.
public struct NSegmented<Value: Hashable>: View {
    private let options: [NOption<Value>]
    @Binding private var selection: Value
    private let label: String
    private let fillsWidth: Bool
    @Namespace private var namespace
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced

    /// - Parameter label: what is being chosen, for VoiceOver.
    public init(_ options: [NOption<Value>], selection: Binding<Value>, label: String, fillsWidth: Bool = false) {
        self.options = options
        _selection = selection
        self.label = label
        self.fillsWidth = fillsWidth
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in segment(option) }
        }
        .padding(2)
        .background(NTheme.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(NTheme.line) }
        .focusRing(forced?.isFocused ?? isFocused, in: Capsule())
        .opacity(isEnabled ? 1 : 0.4)
        .nAnimation(.control, value: selection)
        .focusable(isEnabled, interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            move(press.key == .leftArrow ? -1 : 1)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func segment(_ option: NOption<Value>) -> some View {
        let isSelected = option.value == selection
        return StatefulButton {
            selection = option.value
        } label: {
            HStack(spacing: 6) {
                if let symbol = option.symbol { Image(systemName: symbol).imageScale(.small) }
                Text(option.title).lineLimit(1)
            }
            .font(NTheme.Fonts.label)
        } surface: { content, state in
            content
                .foregroundStyle(isSelected || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .padding(.horizontal, 14)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: NTheme.minimumTarget)
                .background {
                    if isSelected {
                        Capsule().fill(NTheme.surfaceActive).matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(Capsule())
                .opacity(option.isEnabled ? 1 : 0.4)
        }
        .disabled(!option.isEnabled)
        .focusable(false)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func move(_ step: Int) {
        let current = options.firstIndex { $0.value == selection }
        if let next = SelectionMath.next(from: current, by: step, enabled: options.map(\.isEnabled), wraps: false) {
            selection = options[next].value
        }
    }
}

/// The floating navigation bar: icons, with a capsule that slides to the current one.
public struct NPill<Value: Hashable>: View {
    private let options: [NOption<Value>]
    private let selection: Value?
    private let label: String
    private let onSelect: @MainActor (Value) -> Void
    @Namespace private var namespace
    @FocusState private var isFocused: Bool
    @Environment(\.nForcedState) private var forced

    /// - Parameters:
    ///   - options: each needs a `symbol`; `title` is its tooltip and VoiceOver name.
    ///   - selection: `nil` when the current screen is not in the bar.
    public init(
        _ options: [NOption<Value>], selection: Value?, label: String, onSelect: @escaping @MainActor (Value) -> Void
    ) {
        self.options = options
        self.selection = selection
        self.label = label
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in item(option) }
        }
        .padding(4)
        .background(NTheme.panel.opacity(0.86), in: Capsule())
        .overlay { Capsule().strokeBorder(NTheme.line) }
        .focusRing(forced?.isFocused ?? isFocused, in: Capsule())
        .nAnimation(.route, value: selection)
        .focusable(true, interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            let current = options.firstIndex { $0.value == selection }
            let step = press.key == .leftArrow ? -1 : 1
            if let next = SelectionMath.next(from: current, by: step, enabled: options.map(\.isEnabled), wraps: true) {
                onSelect(options[next].value)
            }
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func item(_ option: NOption<Value>) -> some View {
        let isSelected = option.value == selection
        return StatefulButton {
            onSelect(option.value)
        } label: {
            Image(systemName: option.symbol ?? "circle")
                .font(.system(size: 13, weight: .medium))
        } surface: { icon, state in
            icon
                .foregroundStyle(isSelected || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .frame(width: 38, height: NTheme.minimumTarget)
                .overlay(alignment: .topTrailing) {
                    if option.hasBadge {
                        Circle().fill(NTheme.accent).frame(width: 6, height: 6).padding(.top, 5).padding(.trailing, 7)
                    }
                }
                .background {
                    if isSelected {
                        Capsule().fill(NTheme.surfacePressed).matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(Capsule())
                .opacity(option.isEnabled ? 1 : 0.35)
        }
        .disabled(!option.isEnabled)
        .focusable(false)
        .nTooltip(option.title)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
