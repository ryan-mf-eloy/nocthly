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

/// The colour of a project where its name does not fit, such as in a list of everything.
public struct NProjectDot: View {
    private let project: Project

    public init(_ project: Project) { self.project = project }

    public var body: some View {
        Circle().fill(NProject.color(project)).frame(width: 6, height: 6)
            .accessibilityElement()
            .accessibilityLabel(L("Projeto \(project.name)", "Project \(project.name)"))
    }
}

public enum NProject {
    public static func color(_ project: Project) -> Color { Color.readable(hex: project.colorHex) }

    /// A symbol has a name in ASCII. Anything else is an emoji.
    static func isSymbol(_ text: String) -> Bool { !text.isEmpty && text.utf8.allSatisfy { $0 < 0x80 } }

    /// The lines of a menu that moves something from one project to another. Empty while there are no projects.
    /// - Parameters:
    ///   - selected: the project it is in.
    ///   - onSelect: receives `nil` for none.
    public static func menu(_ desk: ProjectDesk, selected: UUID?, onSelect: @escaping @MainActor (UUID?) -> Void) -> [NMenuItem] {
        guard desk.hasProjects else { return [] }
        var projects = desk.projects
        // What belongs to an archived one still says so.
        if let known = desk.project(selected), !projects.contains(where: { $0.id == known.id }) { projects.append(known) }
        let none = NMenuItem.project(nil, title: L("Nenhum", "None"), isSelected: desk.project(selected) == nil) { onSelect(nil) }
        return [.header(L("Projeto", "Project")), none] + projects.map { project in .project(project, isSelected: project.id == selected) { onSelect(project.id) } }
    }

    /// For the "…" of a screen while there are no projects, which is when the switcher is not there.
    public static func newItem(_ notch: NotchModel) -> NMenuItem {
        NMenuItem(L("Novo projeto", "New project"), symbol: "folder.badge.plus") { notch.write(in: .projects(project: nil)) }
    }
}

/// The project in use, in the header of a screen: its sign and name, which open the others. Nothing at all while there
/// are no projects.
public struct NProjectSwitcher: View {
    private let desk: ProjectDesk
    private let notch: NotchModel

    public init(_ desk: ProjectDesk, notch: NotchModel) {
        self.desk = desk
        self.notch = notch
    }

    public var body: some View {
        if desk.hasProjects {
            let current = desk.current, name = current?.name ?? L("Tudo", "Everything")
            NMenu(items(current), label: L("Projeto", "Project"), width: 236) { isOpen in
                SwitcherLabel(project: current, name: name, isOpen: isOpen)
            }
            .accessibilityValue(name)
            .nAnimation(.control, value: current)
            .transition(.opacity)
        }
    }

    private func items(_ current: Project?) -> [NMenuItem] {
        var items: [NMenuItem] = [.project(nil, title: L("Tudo", "Everything"), isSelected: current == nil) { desk.use(nil) }]
        items += desk.projects.map { project in .project(project, isSelected: project.id == current?.id) { desk.use(project.id) } }
        items.append(.separator)
        if let current {
            items.append(NMenuItem(L("Abrir \(current.name)", "Open \(current.name)"), symbol: "arrow.up.forward") {
                notch.send(.open(.projects(project: current.id)))
            })
        }
        return items + [NProject.newItem(notch)]
    }
}

struct SwitcherLabel: View {
    @Environment(\.isHoveringTrigger) private var isHovered
    let project: Project?
    let name: String
    let isOpen: Bool

    var body: some View {
        HStack(spacing: 5) {
            NProjectMark(project)
            Text(name).nText(.body, isOpen || isHovered ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                .contentTransition(.opacity)
            Chevron(isOpen: isOpen)
        }
        .padding(.leading, 6)
        .padding(.trailing, 9)
        .frame(maxWidth: 190)
        .fixedSize(horizontal: true, vertical: false)
        .frame(height: NTheme.minimumTarget)
        .background(NTheme.textPrimary.opacity(isOpen ? 0.14 : isHovered ? 0.08 : 0), in: Capsule())
    }
}
