import NocthlyCore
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
        .background(NTheme.textPrimary.opacity(0.07), in: Capsule())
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
                if let symbol = option.symbol { Image(systemName: symbol).font(NTheme.Fonts.symbol(12)) }
                // A long name takes from the others, instead of being cut.
                Text(option.title).lineLimit(1).fixedSize(horizontal: fillsWidth, vertical: false)
            }
            .nText(.label)
        } surface: { content, state in
            content
                .foregroundStyle(isSelected || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .padding(.horizontal, fillsWidth ? 8 : 12)
                // The two points around it are part of the target too.
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 24)
                .background {
                    if isSelected {
                        Capsule().fill(NTheme.textPrimary.opacity(0.18)).matchedGeometryEffect(id: "selection", in: namespace)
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

/// The floating navigation bar. The current screen shows its name; the others are icons until the pointer rests on them.
public struct NPill<Value: Hashable>: View {
    private let options: [NOption<Value>]
    private let selection: Value?
    private let label: String
    private let onSelect: @MainActor (Value) -> Void
    @Namespace private var namespace
    @FocusState private var isFocused: Bool
    @Environment(\.nForcedState) private var forced

    /// - Parameters:
    ///   - options: each needs a `symbol`; `title` is its name, its tooltip and what VoiceOver says.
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
        // Solid: what is behind the bar would be read through it, right between its own icons.
        .background(NTheme.panel, in: Capsule())
        .overlay { Capsule().strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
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
            HStack(spacing: 6) {
                Image(systemName: option.symbol ?? "circle")
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(NTheme.Fonts.symbol(13))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18)
                if isSelected {
                    Text(option.title).nText(.label).lineLimit(1).fixedSize()
                        .transition(.opacity.combined(with: .offset(x: -6)))
                }
            }
        } surface: { icon, state in
            icon
                .foregroundStyle(isSelected || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .padding(.horizontal, isSelected ? 11 : 7)
                .frame(height: NTheme.minimumTarget)
                .overlay(alignment: .topTrailing) {
                    if option.hasBadge, !isSelected {
                        Circle().fill(NTheme.accent).frame(width: 6, height: 6).padding(.top, 5).padding(.trailing, 5)
                            .transition(.scale)
                    }
                }
                .background {
                    if isSelected {
                        Capsule().fill(NTheme.textPrimary.opacity(0.16)).matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(Capsule())
                .opacity(option.isEnabled ? 1 : 0.35)
        }
        .disabled(!option.isEnabled)
        .focusable(false)
        .nTooltip(isSelected ? "" : option.title)
        .accessibilityLabel(option.title)
        .accessibilityValue(option.hasBadge && !isSelected ? L("Novidade", "New") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
