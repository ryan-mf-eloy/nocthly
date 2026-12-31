import NocthlyCore
import SwiftUI

/// The sign of a project: its symbol or emoji, in its colour. Without one, the sign of everything.
public struct NProjectMark: View {
    private let project: Project?
    private let size: CGFloat

    /// - Parameter size: of the symbol. The mark takes a square a little larger, always the same for every symbol.
    public init(_ project: Project?, size: CGFloat = 13) {
        self.project = project
        self.size = size
    }

    public var body: some View {
        Group {
            if let project, !NProject.isSymbol(project.symbol) {
                Text(project.symbol).font(.system(size: size))
            } else {
                Image(systemName: project?.symbol ?? "square.stack")
                    .font(NTheme.Fonts.symbol(size))
                    .foregroundStyle(project.map(NProject.color) ?? NTheme.textSecondary)
            }
        }
        .frame(width: size + 5, height: size + 5)
        .accessibilityHidden(true)
    }
}

/// The colour of a project where its name does not fit: at the end of each row, in a list of everything. Nothing at all
/// while the list is of one project.
public struct NProjectDot: View {
    private let project: Project?
    private let desk: ProjectDesk
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates

    /// - Parameter project: what has none keeps the place empty, so that the rows line up.
    public init(_ project: Project?, in desk: ProjectDesk) {
        self.project = project
        self.desk = desk
    }

    public var body: some View {
        if desk.hasProjects, desk.current == nil {
            dot
                .accessibilityElement()
                .accessibilityLabel(project.map { L("Projeto \($0.name)", "Project \($0.name)") } ?? "")
                .accessibilityHidden(project == nil)
        }
    }

    /// With "Differentiate without color" on, the sign of the project takes the place of its colour.
    @ViewBuilder private var dot: some View {
        if differentiates {
            NProjectMark(project, size: 9).opacity(project == nil ? 0 : 1)
        } else {
            Circle().fill(project.map(NProject.color) ?? .clear).frame(width: 6, height: 6)
        }
    }
}

public enum NProject {
    public static func color(_ project: Project) -> Color { Color.readable(hex: project.colorHex) }

    /// A symbol has a name in ASCII. Anything else is an emoji.
    static func isSymbol(_ text: String) -> Bool { !text.isEmpty && text.utf8.allSatisfy { $0 < 0x80 } }

    /// The lines of a menu that moves something from one project to another. Empty while there are no projects.
    /// - Parameters:
    ///   - selected: the project it is in.
    ///   - none: what to call having no project.
    ///   - onSelect: receives `nil` for none.
    public static func menu(
        _ desk: ProjectDesk, selected: UUID?, none: String? = nil, onSelect: @escaping @MainActor (UUID?) -> Void
    ) -> [NMenuItem] {
        guard desk.hasProjects else { return [] }
        var projects = desk.projects
        // What belongs to an archived one still says so.
        if let known = desk.project(selected), !projects.contains(where: { $0.id == known.id }) { projects.append(known) }
        let without = NMenuItem.project(nil, title: none ?? L("Nenhum", "None"), isSelected: desk.project(selected) == nil) { onSelect(nil) }
        return [.header(L("Projeto", "Project")), without]
            + projects.map { project in .project(project, isSelected: project.id == selected) { onSelect(project.id) } }
    }

    /// For the "…" of a screen while there are no projects, which is when the switcher is not there.
    public static func newItem(_ notch: NotchModel) -> NMenuItem {
        NMenuItem(L("Novo projeto", "New project"), symbol: "folder.badge.plus") { notch.write(in: .projects(project: nil)) }
    }
}

/// The name of a screen with the project in use beside it. It goes where `NScreen` takes an accessory, in place of the
/// title.
public struct NProjectHeading: View {
    private let title: String
    private let desk: ProjectDesk
    private let notch: NotchModel
    private let isFirst: Bool
    private let onRoom: (@MainActor (CGFloat) -> Void)?

    /// - Parameters:
    ///   - isFirst: nothing comes before it in the header.
    ///   - onRoom: see `NProjectSwitcher`.
    public init(
        _ title: String, desk: ProjectDesk, notch: NotchModel, isFirst: Bool = true, onRoom: (@MainActor (CGFloat) -> Void)? = nil
    ) {
        self.title = title
        self.desk = desk
        self.notch = notch
        self.isFirst = isFirst
        self.onRoom = onRoom
    }

    public var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            Text(title).nText(.title, NTheme.textPrimary).lineLimit(1).fixedSize()
                .padding(.leading, isFirst ? headerOverhang : 0)
                .accessibilityAddTraits(.isHeader)
            NProjectSwitcher(desk, notch: notch, onRoom: onRoom)
        }
        .nAnimation(.control, value: desk.hasProjects)
    }
}

/// The project in use, in the header of a screen: its sign and name, which open the others. Nothing at all while there
/// are no projects.
public struct NProjectSwitcher: View {
    private let desk: ProjectDesk
    private let notch: NotchModel
    private let onRoom: (@MainActor (CGFloat) -> Void)?
    @Environment(\.nShowsProjects) private var startsOpen

    /// - Parameter onRoom: for a screen lower than the list of projects: how tall the list wants to be, and zero once it
    ///   closed.
    public init(_ desk: ProjectDesk, notch: NotchModel, onRoom: (@MainActor (CGFloat) -> Void)? = nil) {
        self.desk = desk
        self.notch = notch
        self.onRoom = onRoom
    }

    public var body: some View {
        if desk.hasProjects {
            let current = desk.current, name = current?.name ?? L("Tudo", "Everything"), items = items(current)
            NMenu(items, label: L("Projeto", "Project"), width: 236, startsOpen: startsOpen) { isOpen in
                SwitcherLabel(project: current, name: name, isOpen: isOpen)
                    .onChange(of: isOpen, initial: startsOpen) { onRoom?(isOpen ? Self.height(of: items) : 0) }
            }
            .accessibilityValue(name)
            .nAnimation(.control, value: current)
            .transition(.opacity)
        }
    }

    func items(_ current: Project?) -> [NMenuItem] {
        var items: [NMenuItem] = [.project(nil, title: L("Tudo", "Everything"), isSelected: current == nil) { desk.use(nil) }]
        items += desk.projects.map { project in .project(project, isSelected: project.id == current?.id) { desk.use(project.id) } }
        let open = current.map { L("Abrir \($0.name)", "Open \($0.name)") } ?? L("Ver projetos", "See projects")
        return items + [
            .separator,
            NMenuItem(open, symbol: "arrow.up.forward") { notch.send(.open(.projects(project: current?.id))) },
            NProject.newItem(notch),
        ]
    }

    /// Of the open list, without scrolling. Its lines have only a title.
    private static func height(of items: [NMenuItem]) -> CGFloat {
        items.reduce(10) { $0 + ($1.kind == .separator ? 11 : 32) }
    }
}

/// The "…" of a screen that has nothing else to put in one. It goes away with the first project, whose switcher can
/// create the others.
public struct NProjectStart: View {
    private let desk: ProjectDesk
    private let notch: NotchModel

    public init(_ desk: ProjectDesk, notch: NotchModel) {
        self.desk = desk
        self.notch = notch
    }

    public var body: some View {
        if !desk.hasProjects { NMenu(icon: "ellipsis", label: L("Mais", "More"), items: [NProject.newItem(notch)]).transition(.opacity) }
    }
}

/// The project of one thing, beside it: its sign and name, which move it to another one. Nothing at all while there are
/// no projects.
public struct NProjectChip: View {
    private let desk: ProjectDesk
    private let selected: UUID?
    private let none: String
    private let isCompact: Bool
    private let maximum: CGFloat
    private let alignment: NMenuAlignment
    private let onSelect: @MainActor (UUID?) -> Void

    /// - Parameters:
    ///   - none: what to call having no project, where that means something, such as "Tudo" for what an answer can reach.
    ///   - isCompact: only the sign, among the buttons of a header.
    ///   - maximum: the width past which a long name is cut.
    ///   - onSelect: receives `nil` for none.
    public init(
        _ desk: ProjectDesk, selected: UUID?, none: String? = nil, isCompact: Bool = false, maximum: CGFloat = 150,
        alignment: NMenuAlignment = .leading, onSelect: @escaping @MainActor (UUID?) -> Void
    ) {
        self.desk = desk
        self.selected = selected
        self.none = none ?? L("Sem projeto", "No project")
        self.isCompact = isCompact
        self.maximum = maximum
        self.alignment = alignment
        self.onSelect = onSelect
    }

    public var body: some View {
        if desk.hasProjects {
            let project = desk.project(selected), name = project?.name ?? none
            NMenu(NProject.menu(desk, selected: selected, none: none, onSelect: onSelect), label: L("Projeto", "Project"), alignment: alignment) { isOpen in
                if isCompact {
                    SignLabel(isOpen: isOpen) { NProjectMark(project) }
                } else {
                    SwitcherLabel(project: project, name: name, isOpen: isOpen, maximum: maximum)
                }
            }
            .nTooltip(isCompact ? name : "")
            .accessibilityValue(name)
            .nAnimation(.control, value: project)
            .transition(.opacity)
        }
    }
}

extension View {
    /// The menu that moves a row to another project. The button that opens it is only there under the pointer, so the menu
    /// belongs to the row and stays when the button goes.
    public func nProjectMenu(
        isPresented: Binding<Bool>, _ desk: ProjectDesk, selected: UUID?, onSelect: @escaping @MainActor (UUID?) -> Void
    ) -> some View {
        panelOverlay(
            isPresented: isPresented.wrappedValue, placement: .attached(.trailing), onOutsideClick: { isPresented.wrappedValue = false }
        ) {
            MenuList(items: NProject.menu(desk, selected: selected, onSelect: onSelect), width: nil) { isPresented.wrappedValue = false }
        }
    }
}

struct SwitcherLabel: View {
    let project: Project?
    let name: String
    let isOpen: Bool
    var maximum: CGFloat = 190

    var body: some View { NChipLabel(name, isOpen: isOpen, maximum: maximum) { NProjectMark(project) } }
}

/// A sign and a name that open a menu. As wide as the name, and it gives way where there is no room for all of it.
public struct NChipLabel<Mark: View>: View {
    @Environment(\.isHoveringTrigger) private var isHovered
    private let name: String
    private let isOpen: Bool
    private let maximum: CGFloat
    private let mark: () -> Mark

    /// For the trigger of an `NMenu`.
    /// - Parameter maximum: the width past which a long name is cut.
    public init(_ name: String, isOpen: Bool, maximum: CGFloat = 190, @ViewBuilder mark: @escaping () -> Mark) {
        self.name = name
        self.isOpen = isOpen
        self.maximum = maximum
        self.mark = mark
    }

    public var body: some View {
        FitWidth(minimum: 44, maximum: maximum) {
            HStack(spacing: 5) {
                mark()
                Text(name).nText(.body, isOpen || isHovered ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                    .contentTransition(.opacity)
                Chevron(isOpen: isOpen)
            }
            .padding(.leading, 6)
            .padding(.trailing, 9)
            .frame(height: NTheme.minimumTarget)
        }
        .background(NTheme.textPrimary.opacity(isOpen ? 0.14 : isHovered ? 0.08 : 0), in: Capsule())
    }
}

/// Only a sign, of the size of the icon buttons beside it.
struct SignLabel<Mark: View>: View {
    @Environment(\.isHoveringTrigger) private var isHovered
    let isOpen: Bool
    @ViewBuilder let mark: () -> Mark

    var body: some View {
        mark()
            .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
            .background(NTheme.textPrimary.opacity(isOpen ? 0.14 : isHovered ? 0.08 : 0), in: Circle())
    }
}

private nonisolated struct ShowsProjectsKey: EnvironmentKey {
    static let defaultValue = false
}

nonisolated extension EnvironmentValues {
    /// The switcher starts open, for pictures.
    public var nShowsProjects: Bool {
        get { self[ShowsProjectsKey.self] }
        set { self[ShowsProjectsKey.self] = newValue }
    }
}
