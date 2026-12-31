import Accessibility
import NocthlyCore
import SwiftUI

/// One line of an `NMenu`.
public struct NMenuItem {
    enum Kind { case item, separator, header }

    let kind: Kind
    let title: String
    let symbol: String?
    let service: String?
    /// Shows the sign of a project. The inner `nil` is the sign of everything.
    let project: Project??
    /// Shows the sign of an event, in this colour. The inner `nil` is the sign of none.
    let eventColor: String??
    let detail: String?
    let shortcut: String?
    let isSelected: Bool
    let isDestructive: Bool
    let isEnabled: Bool
    let startsWriting: Bool
    let action: @MainActor () -> Void

    /// - Parameters:
    ///   - service: catalog id of a service whose mark is shown instead of a symbol.
    ///   - detail: second line.
    ///   - shortcut: shown on the right, e.g. "⌘K". It is only a hint.
    ///   - isSelected: shows a check mark.
    ///   - startsWriting: it opens a place to write in, so a click on it lends the keyboard.
    public init(
        _ title: String, symbol: String? = nil, service: String? = nil, detail: String? = nil, shortcut: String? = nil,
        isSelected: Bool = false, isDestructive: Bool = false, isEnabled: Bool = true, startsWriting: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(
            kind: .item, title: title, symbol: symbol, service: service, detail: detail, shortcut: shortcut,
            isSelected: isSelected, isDestructive: isDestructive, isEnabled: isEnabled, startsWriting: startsWriting, action: action
        )
    }

    /// A hairline.
    public static var separator: NMenuItem { NMenuItem(kind: .separator, title: "") }

    /// A project, with its sign. `nil` stands for none or for all of them, which `title` says.
    public static func project(
        _ project: Project?, title: String? = nil, isSelected: Bool = false, action: @escaping @MainActor () -> Void
    ) -> NMenuItem {
        NMenuItem(kind: .item, title: title ?? project?.name ?? "", project: .some(project), isSelected: isSelected, action: action)
    }

    /// An event of the calendar, with its sign. `nil` stands for none, which `title` says.
    public static func event(
        _ event: LinkedEvent?, title: String, detail: String? = nil, isSelected: Bool = false, action: @escaping @MainActor () -> Void
    ) -> NMenuItem {
        NMenuItem(kind: .item, title: title, eventColor: .some(event?.colorHex), detail: detail, isSelected: isSelected, action: action)
    }

    /// A small caption above a group of items.
    public static func header(_ title: String) -> NMenuItem {
        NMenuItem(kind: .header, title: title)
    }

    private init(
        kind: Kind, title: String, symbol: String? = nil, service: String? = nil, project: Project?? = nil, eventColor: String?? = nil,
        detail: String? = nil, shortcut: String? = nil, isSelected: Bool = false, isDestructive: Bool = false, isEnabled: Bool = true,
        startsWriting: Bool = false, action: @escaping @MainActor () -> Void = {}
    ) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.service = service
        self.project = project
        self.eventColor = eventColor
        self.detail = detail
        self.shortcut = shortcut
        self.isSelected = isSelected
        self.isDestructive = isDestructive
        self.isEnabled = isEnabled
        self.startsWriting = startsWriting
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
                .environment(\.isHoveringTrigger, state.isHovered)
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
    @Environment(\.isHoveringTrigger) private var isHovered
    let title: String
    let symbol: String?
    let isOpen: Bool
    let isIcon: Bool

    public var body: some View {
        if isIcon {
            Image(systemName: symbol ?? "ellipsis")
                .font(NTheme.Fonts.symbol(13.5))
                .foregroundStyle(isOpen || isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .background(NTheme.textPrimary.opacity(isOpen ? 0.14 : isHovered ? 0.08 : 0), in: Circle())
        } else {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(NTheme.Fonts.symbol(12.5)) }
                Text(title).lineLimit(1)
                Chevron(isOpen: isOpen)
            }
            .nText(.label)
            .padding(.horizontal, NTheme.Space.m)
            .frame(minHeight: 30)
            .background(NTheme.textPrimary.opacity(isOpen ? 0.18 : isHovered ? 0.15 : 0.09), in: Capsule())
        }
    }
}

/// Turns over while the menu is open.
struct Chevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.down")
            .font(NTheme.Fonts.symbol(9, weight: .semibold))
            .foregroundStyle(NTheme.textTertiary)
            .rotationEffect(.degrees(isOpen ? 180 : 0))
            .nAnimation(.control, value: isOpen)
    }
}

private nonisolated struct HoveringTriggerKey: EnvironmentKey {
    static let defaultValue = false
}

nonisolated extension EnvironmentValues {
    /// True inside the trigger of a menu while the pointer is over it.
    var isHoveringTrigger: Bool {
        get { self[HoveringTriggerKey.self] }
        set { self[HoveringTriggerKey.self] = newValue }
    }
}

/// The current choice as plain text, which opens a menu with the others.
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
            PickerLabel(option: current, title: title, isOpen: isOpen, fillsWidth: fillsWidth)
        }
        // The text, not the space around it, lines up with what is beside it.
        .padding(.horizontal, fillsWidth ? 0 : -NTheme.Space.s)
        .nAnimation(.control, value: selection)
        .opacity(isEnabled ? 1 : 0.38)
        .accessibilityValue(title)
    }

    private var items: [NMenuItem] {
        options.map { option in
            NMenuItem(
                option.title, symbol: option.symbol, service: option.service, detail: option.detail,
                isSelected: option.value == selection, isEnabled: option.isEnabled
            ) { selection = option.value }
        }
    }
}

private struct PickerLabel<Value: Hashable>: View {
    @Environment(\.isHoveringTrigger) private var isHovered
    let option: NOption<Value>?
    let title: String
    let isOpen: Bool
    let fillsWidth: Bool

    var body: some View {
        HStack(spacing: 6) {
            if let service = option?.service {
                ServiceIcon(id: service, name: service, size: 14).accessibilityHidden(true)
            } else if let symbol = option?.symbol {
                Image(systemName: symbol).font(NTheme.Fonts.symbol(12.5)).foregroundStyle(NTheme.textSecondary)
            }
            Text(title).lineLimit(1).foregroundStyle(option == nil ? NTheme.textSecondary : NTheme.textPrimary)
                .contentTransition(.opacity)
            if fillsWidth { Spacer(minLength: 0) }
            Image(systemName: "chevron.up.chevron.down").font(NTheme.Fonts.symbol(9, weight: .medium)).foregroundStyle(NTheme.textTertiary)
        }
        .nText(.label)
        .padding(.horizontal, NTheme.Space.s)
        .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: NTheme.minimumTarget)
        .background(NTheme.textPrimary.opacity(isOpen ? 0.12 : isHovered ? 0.07 : 0), in: Capsule())
        .nAnimation(.press, value: isHovered)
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
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        if item.kind == .item { MenuLine(item: item, isHighlighted: false) }
                    }
                }
                .padding(5)
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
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
        .padding(5)
    }

    @ViewBuilder
    private func line(_ item: NMenuItem, at index: Int) -> some View {
        switch item.kind {
        case .separator:
            NDivider().padding(.vertical, 5).padding(.horizontal, 10)
        case .header:
            Text(item.title)
                .nText(.caption, NTheme.textTertiary)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
        case .item:
            Button { choose(item) } label: {
                MenuLine(item: item, isHighlighted: navigator.highlighted == index)
            }
            .buttonStyle(PlainPressStyle())
            .background { if item.startsWriting { Color.clear.keyboardZone() } }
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
        let before = navigator.highlighted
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
        // The focus stays on the whole list, so VoiceOver has to be told what is highlighted.
        if let index = navigator.highlighted, index != before { AccessibilityNotification.Announcement(items[index].title).post() }
        return .handled
    }
}

private struct MenuLine: View {
    let item: NMenuItem
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: NTheme.Space.m - 2) {
            if let service = item.service {
                ServiceIcon(id: service, name: service, size: 16).accessibilityHidden(true)
            } else if let project = item.project {
                NProjectMark(project, size: 12).frame(width: 16)
            } else if let color = item.eventColor {
                NEventMark(color).frame(width: 16)
            } else if let symbol = item.symbol {
                Image(systemName: symbol).font(NTheme.Fonts.symbol(13)).frame(width: 16)
                    .foregroundStyle(item.isDestructive ? NTheme.danger : isHighlighted ? NTheme.textPrimary : NTheme.textSecondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).nText(.body).lineLimit(1)
                if let detail = item.detail {
                    Text(detail).nText(.caption, NTheme.textSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: NTheme.Space.s)
            if let shortcut = item.shortcut {
                Text(shortcut).nText(.caption, NTheme.textTertiary)
            }
            if item.isSelected {
                Image(systemName: "checkmark").font(NTheme.Fonts.symbol(11, weight: .semibold))
            }
        }
        .foregroundStyle(item.isDestructive ? NTheme.danger : NTheme.textPrimary)
        .opacity(item.isEnabled ? 1 : 0.4)
        .padding(.horizontal, 10)
        .padding(.vertical, item.detail == nil ? 0 : 6)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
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
