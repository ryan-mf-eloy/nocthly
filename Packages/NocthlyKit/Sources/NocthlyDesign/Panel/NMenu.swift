import NocthlyCore
import SwiftUI

/// One line of an `NMenu`.
public struct NMenuItem {
    enum Kind { case item, separator, header }

    let kind: Kind
    let title: String
    let symbol: String?
    let detail: String?
    let shortcut: String?
    let isSelected: Bool
    let isDestructive: Bool
    let isEnabled: Bool
    let action: @MainActor () -> Void

    /// - Parameters:
    ///   - detail: second line.
    ///   - shortcut: shown on the right, e.g. "⌘K". It is only a hint.
    ///   - isSelected: shows a check mark.
    public init(
        _ title: String, symbol: String? = nil, detail: String? = nil, shortcut: String? = nil,
        isSelected: Bool = false, isDestructive: Bool = false, isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(
            kind: .item, title: title, symbol: symbol, detail: detail, shortcut: shortcut,
            isSelected: isSelected, isDestructive: isDestructive, isEnabled: isEnabled, action: action
        )
    }

    /// A hairline.
    public static var separator: NMenuItem { NMenuItem(kind: .separator, title: "") }

    /// A small caption above a group of items.
    public static func header(_ title: String) -> NMenuItem {
        NMenuItem(kind: .header, title: title)
    }

    private init(
        kind: Kind, title: String, symbol: String? = nil, detail: String? = nil, shortcut: String? = nil,
        isSelected: Bool = false, isDestructive: Bool = false, isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void = {}
    ) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.shortcut = shortcut
        self.isSelected = isSelected
        self.isDestructive = isDestructive
        self.isEnabled = isEnabled
        self.action = action
    }

    var entry: MenuNavigator.Entry {
        MenuNavigator.Entry(title: title, isSelectable: kind == .item && isEnabled)
    }
}

public enum NMenuAlignment: Sendable {
    case leading, center, trailing

    var attachment: PanelAttachment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// A dropdown drawn inside the panel. Arrows, Home, End, typing, Return and Esc work; so does a click outside.
///
/// It never opens a window, unlike `Menu`, so it stays hidden from screen sharing.
public struct NMenu<Label: View>: View {
    private let items: [NMenuItem]
    private let accessibilityLabel: String
    private let width: CGFloat?
    private let alignment: NMenuAlignment
    private let label: (Bool) -> Label
    @State private var isOpen: Bool

    /// A menu with your own trigger.
    /// - Parameters:
    ///   - label: the trigger's name for VoiceOver.
    ///   - width: `nil` fits the longest item.
    ///   - alignment: which edge of the trigger the menu lines up with.
    ///   - trigger: receives true while the menu is open.
    public init(
        _ items: [NMenuItem], label: String, width: CGFloat? = nil, alignment: NMenuAlignment = .leading,
        @ViewBuilder trigger: @escaping (Bool) -> Label
    ) {
        self.init(items, label: label, width: width, alignment: alignment, startsOpen: false, trigger: trigger)
    }

    init(
        _ items: [NMenuItem], label: String, width: CGFloat? = nil, alignment: NMenuAlignment = .leading,
        startsOpen: Bool, @ViewBuilder trigger: @escaping (Bool) -> Label
    ) {
        self.items = items
        accessibilityLabel = label
        self.width = width
        self.alignment = alignment
        self.label = trigger
        _isOpen = State(initialValue: startsOpen)
    }

    public var body: some View {
        StatefulButton {
            isOpen.toggle()
        } label: {
            label(isOpen)
        } surface: { content, state in
            content
                .opacity(state.isPressed ? 0.7 : 1)
                .brightness(state.isHovered ? 0.08 : 0)
                .contentShape(Rectangle())
                .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(L("Abre um menu", "Opens a menu"))
        .panelOverlay(
            isPresented: isOpen, placement: .attached(alignment.attachment), onOutsideClick: { isOpen = false }
        ) {
            MenuList(items: items, width: width) { isOpen = false }
        }
    }
}

extension NMenu where Label == MenuTrigger {
    /// A menu behind a button with a title.
    public init(
        _ title: String, symbol: String? = nil, items: [NMenuItem], width: CGFloat? = nil,
        alignment: NMenuAlignment = .leading
    ) {
        self.init(items, label: title, width: width, alignment: alignment, startsOpen: false) { isOpen in
            MenuTrigger(title: title, symbol: symbol, isOpen: isOpen, isIcon: false)
        }
    }

    /// A menu behind an icon, e.g. "ellipsis".
    public init(
        icon: String, label: String, items: [NMenuItem], width: CGFloat? = nil, alignment: NMenuAlignment = .trailing
    ) {
        self.init(items, label: label, width: width, alignment: alignment, startsOpen: false) { isOpen in
            MenuTrigger(title: label, symbol: icon, isOpen: isOpen, isIcon: true)
        }
    }
}

/// The standard trigger of an `NMenu`.
public struct MenuTrigger: View {
    let title: String
    let symbol: String?
    let isOpen: Bool
    let isIcon: Bool

    public var body: some View {
        if isIcon {
            Image(systemName: symbol ?? "ellipsis")
                .font(.system(size: 12, weight: .medium))
                .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .background(isOpen ? NTheme.surfaceActive : .clear, in: Circle())
        } else {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(NTheme.textSecondary)
            }
            .font(NTheme.Fonts.label)
            .padding(.horizontal, NTheme.Space.m)
            .frame(minHeight: 32)
            .background(isOpen ? NTheme.surfacePressed : NTheme.surfaceActive, in: Capsule())
        }
    }
}

/// A form field that opens a menu to choose one of the options.
public struct NPicker<Value: Hashable>: View {
    private let options: [NOption<Value>]
    @Binding private var selection: Value
    private let label: String
    private let placeholder: String?
    private let fillsWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// - Parameters:
    ///   - label: what is being chosen, for VoiceOver.
    ///   - placeholder: shown when the selection is not among the options.
    public init(
        _ options: [NOption<Value>], selection: Binding<Value>, label: String, placeholder: String? = nil, fillsWidth: Bool = false
    ) {
        self.options = options
        _selection = selection
        self.label = label
        self.placeholder = placeholder
        self.fillsWidth = fillsWidth
    }

    public var body: some View {
        let current = options.first { $0.value == selection }
        let title = current?.title ?? placeholder ?? L("Escolher", "Choose")
        NMenu(items, label: label, alignment: fillsWidth ? .leading : .trailing) { isOpen in
            HStack(spacing: NTheme.Space.s) {
                if let symbol = current?.symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).lineLimit(1).foregroundStyle(current == nil ? NTheme.textSecondary : NTheme.textPrimary)
                if fillsWidth { Spacer(minLength: 0) }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(NTheme.textSecondary)
            }
            .font(NTheme.Fonts.body)
            .padding(.horizontal, NTheme.Space.m)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 32)
            .background(isOpen ? NTheme.surfaceActive : NTheme.surface, in: shape)
            .overlay { shape.strokeBorder(NTheme.line) }
        }
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityValue(title)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var items: [NMenuItem] {
        options.map { option in
            NMenuItem(
                option.title, symbol: option.symbol, detail: option.detail,
                isSelected: option.value == selection, isEnabled: option.isEnabled
            ) { selection = option.value }
        }
    }
}

/// The open part of a menu.
struct MenuList: View {
    let items: [NMenuItem]
    let width: CGFloat?
    let onClose: @MainActor () -> Void
    @State private var navigator: MenuNavigator
    /// Only the keyboard scrolls the list; doing it on hover would move items under the pointer.
    @State private var keyboardTarget: Int?
    @FocusState private var isFocused: Bool

    init(items: [NMenuItem], width: CGFloat?, highlighted: Int? = nil, onClose: @escaping @MainActor () -> Void) {
        self.items = items
        self.width = width
        self.onClose = onClose
        _navigator = State(initialValue: MenuNavigator(
            entries: items.map(\.entry), highlighted: highlighted ?? items.firstIndex(where: \.isSelected)
        ))
    }

    var body: some View {
        ScrollViewReader { scroller in
            FitWidth(minimum: width ?? 140, maximum: width ?? 320) {
                ViewThatFits(in: .vertical) {
                    lines
                    NScroll { lines }
                }
            }
            .onChange(of: keyboardTarget) { _, index in
                if let index { scroller.scrollTo(index) }
            }
        }
        .floatingSurface()
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress { press in handle(press) }
        .onExitCommand { onClose() }
        .task { isFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onClose() }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                line(item, at: index).id(index)
            }
        }
        .padding(4)
    }

    @ViewBuilder
    private func line(_ item: NMenuItem, at index: Int) -> some View {
        switch item.kind {
        case .separator:
            Rectangle().fill(NTheme.line).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 8)
        case .header:
            Text(item.title)
                .font(NTheme.Fonts.captionStrong)
                .foregroundStyle(NTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
        case .item:
            Button { choose(item) } label: {
                MenuLine(item: item, isHighlighted: navigator.highlighted == index, reservesCheck: items.contains(where: \.isSelected))
            }
            .buttonStyle(PlainPressStyle())
            .disabled(!item.isEnabled)
            .focusable(false)
            .onHover { hovering in
                if hovering { navigator.hover(index) } else if navigator.highlighted == index { navigator.hover(nil) }
            }
            .accessibilityLabel([item.title, item.detail].compactMap(\.self).joined(separator: ", "))
            .accessibilityAddTraits(item.isSelected ? .isSelected : [])
        }
    }

    private func choose(_ item: NMenuItem) {
        onClose()
        item.action()
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .upArrow: navigator.move(.up)
        case .downArrow, .tab: navigator.move(press.modifiers.contains(.shift) ? .up : .down)
        case .home, .pageUp: navigator.move(.first)
        case .end, .pageDown: navigator.move(.last)
        case .escape: onClose()
        case .return:
            if let index = navigator.highlighted { choose(items[index]) }
        default:
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            if !navigator.type(press.characters, at: ProcessInfo.processInfo.systemUptime) {
                guard press.key == .space, let index = navigator.highlighted else { return .ignored }
                choose(items[index])
            }
        }
        keyboardTarget = navigator.highlighted
        return .handled
    }
}

private struct MenuLine: View {
    let item: NMenuItem
    let isHighlighted: Bool
    let reservesCheck: Bool

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            if reservesCheck {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(item.isSelected ? 1 : 0)
            }
            if let symbol = item.symbol {
                Image(systemName: symbol).imageScale(.small).frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(NTheme.Fonts.body).lineLimit(1)
                if let detail = item.detail {
                    Text(detail).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: NTheme.Space.s)
            if let shortcut = item.shortcut {
                Text(shortcut).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
            }
        }
        .foregroundStyle(item.isDestructive ? NTheme.danger : NTheme.textPrimary)
        .opacity(item.isEnabled ? 1 : 0.4)
        .padding(.horizontal, 10)
        .padding(.vertical, item.detail == nil ? 0 : 6)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .background(
            isHighlighted ? NTheme.surfaceActive : .clear,
            in: RoundedRectangle(cornerRadius: NTheme.Radius.control - 2, style: .continuous)
        )
        .contentShape(Rectangle())
    }
}

/// A button that only dims while pressed.
struct PlainPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
