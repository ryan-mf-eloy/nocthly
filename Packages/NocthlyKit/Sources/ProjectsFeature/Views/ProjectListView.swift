import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A line to name a new project, and those that exist below it.
struct ProjectListView: View {
    @Bindable var model: ProjectListModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        ZStack {
            switch model.phase {
            case .loading: LateSpinner()
            case .failed:
                NEmptyState(
                    L("Não foi possível abrir os projetos", "The projects could not be opened"), symbol: "exclamationmark.triangle",
                    actionTitle: L("Tentar de novo", "Try again")
                ) { Task { await model.load() } }
            case .loaded where model.isFirst: FirstProject(model: model, onFailure: onFailure).transition(.opacity)
            case .loaded: list.transition(.opacity)
            }
        }
        .nAnimation(.route, value: model.phase)
        .nAnimation(.route, value: model.isFirst)
        .task { await model.follow() }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            NameLine(model: model, size: .large, onFailure: onFailure).padding(.horizontal, NTheme.Space.inset)
            NScroll {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.desk.projects.enumerated()), id: \.element.id) { index, project in
                        ProjectRow(project: project, model: model, onFailure: onFailure).staggeredAppear(index: index)
                    }
                    if !model.desk.archived.isEmpty { archived }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.vertical, NTheme.Space.m)
                .nAnimation(.control, value: model.desk.projects)
                .nAnimation(.control, value: model.desk.archived)
                .nAnimation(.control, value: model.showsArchived)
            }
        }
        .padding(.top, NTheme.Space.xs)
    }

    @ViewBuilder private var archived: some View {
        let projects = model.desk.archived
        PlainButton { model.showsArchived.toggle() } label: { isHovered in
            HStack(spacing: 6) {
                Text(L("Arquivados", "Archived"))
                Text("\(projects.count)").foregroundStyle(NTheme.textTertiary)
                Image(systemName: "chevron.right").font(NTheme.Fonts.symbol(9, weight: .semibold)).foregroundStyle(NTheme.textTertiary)
                    .rotationEffect(.degrees(model.showsArchived ? 90 : 0))
            }
            .nText(.caption, isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .frame(minHeight: NTheme.minimumTarget)
        }
        .padding(.top, NTheme.Space.m)
        .accessibilityLabel("\(L("Arquivados", "Archived")), \(projects.count)")
        .accessibilityValue(model.showsArchived ? L("Aberto", "Open") : L("Fechado", "Closed"))
        if model.showsArchived {
            ForEach(projects) { project in
                ProjectRow(project: project, model: model, onFailure: onFailure).transition(.opacity)
            }
        }
    }
}

private struct ProjectRow: View {
    let project: Project
    let model: ProjectListModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        let isInUse = model.desk.current?.id == project.id
        if project.isArchived {
            NRow(project.name) {
                model.open(project.id)
            } leading: {
                ProjectSign(project: project)
            } trailing: {
                glance
            } actions: {
                NButton(L("Restaurar", "Restore"), kind: .ghost, size: .small) {
                    Task { do { try await model.restore(project) } catch { onFailure(error) } }
                }
            }
            .opacity(0.6)
        } else {
            NRow(project.name, subtitle: isInUse ? L("em uso", "in use") : nil, isInline: true) {
                model.open(project.id)
            } leading: {
                ProjectSign(project: project)
            } trailing: {
                glance
            }
        }
    }

    @ViewBuilder private var glance: some View {
        if let glance = model.glances[project.id] { GlanceMarks(glance: glance).transition(.opacity) }
    }
}

/// The name of the next project, beside the sign it is going to have.
private struct NameLine: View {
    @Bindable var model: ProjectListModel
    let size: NFieldSize
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            sign
            NTextField(L("Nome de um novo projeto", "Name of a new project"), text: $model.name, size: size, autofocus: true, onSubmit: create)
            if model.canCreate || model.isCreating {
                NButton(L("Criar", "Create"), kind: .primary, size: .small, isLoading: model.isCreating, action: create)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .nAnimation(.control, value: model.canCreate)
    }

    /// Empty until there is a name.
    private var sign: some View {
        ZStack {
            if model.name.isEmpty {
                Image(systemName: "plus").font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(NTheme.textPrimary.opacity(0.08), in: Circle())
                    .transition(.opacity)
            } else {
                ProjectSign(project: model.next).transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .nAnimation(.control, value: model.name.isEmpty)
        .accessibilityHidden(true)
    }

    private func create() {
        Task { do { try await model.create() } catch { onFailure(error) } }
    }
}

/// Before the first one: what a project is for, and names that take one click.
private struct FirstProject: View {
    let model: ProjectListModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xl) {
            Text(L(
                "Separe um assunto do resto: as reuniões, as notas e as conversas dele. Dentro de um projeto, o assistente não vê os outros.",
                "Keep one subject apart: its meetings, notes and conversations. Inside a project, the assistant does not see the others."
            ))
            .nText(.body, NTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 380, alignment: .leading)
            NameLine(model: model, size: .display, onFailure: onFailure)
            HStack(spacing: NTheme.Space.s) {
                ForEach(ideas, id: \.symbol) { idea in
                    NButton(idea.name, symbol: idea.symbol, size: .small) {
                        Task { do { try await model.create(named: idea.name, symbol: idea.symbol) } catch { onFailure(error) } }
                    }
                }
            }
            .opacity(model.name.isEmpty ? 1 : 0)
            .nAnimation(.control, value: model.name.isEmpty)
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.bottom, NTheme.Space.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var ideas: [(name: String, symbol: String)] {
        [(L("Trabalho", "Work"), "briefcase"), (L("Estudos", "Studies"), "graduationcap"), (L("Casa", "Home"), "house")]
    }
}
