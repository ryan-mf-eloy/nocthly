import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One project: its name and sign, what is in it by day and, beside that, what the assistant knows and may use.
struct ProjectPageView: View {
    @Bindable var model: ProjectModel
    let onFailure: @MainActor (any Error) -> Void
    let onToast: @MainActor (NToastItem) -> Void

    var body: some View {
        ZStack {
            switch model.phase {
            case .missing:
                NEmptyState(L("Este projeto foi apagado", "This project was deleted"), symbol: "folder", actionTitle: L("Ver projetos", "See projects")) {
                    model.notch.send(.open(.projects(project: nil)))
                }
            case .failed:
                NEmptyState(
                    L("Não foi possível abrir o projeto", "The project could not be opened"), symbol: "exclamationmark.triangle",
                    actionTitle: L("Tentar de novo", "Try again")
                ) { Task { await model.load() } }
            case .loading, .loaded:
                if let project = model.project { page(project) } else { LateSpinner() }
            }
        }
        .task { await model.follow() }
        .onDisappear { Task { await model.saveContext() } }
        .onChange(of: model.failure != nil) {
            if let failure = model.failure { onFailure(failure) }
            model.failure = nil
        }
        .nConfirm(
            isPresented: $model[shows: .deletion], title: L("Apagar \(model.project?.name ?? "")?", "Delete \(model.project?.name ?? "")?"),
            message: whatStays, confirmTitle: L("Apagar projeto", "Delete project"), isDestructive: true
        ) { attempt { try await model.delete() } }
    }

    private func page(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.m) {
                PaletteButton(project: project, isOpen: $model[shows: .palette]) { choice in
                    attempt {
                        switch choice {
                        case .color(let hex): try await model.setColor(hex)
                        case .symbol(let symbol): try await model.setSymbol(symbol)
                        }
                    }
                }
                EditableName(name: project.name) { name in attempt { try await model.rename(name) } }
                Spacer(minLength: NTheme.Space.m)
                NButton(L("Perguntar sobre este projeto", "Ask about this project"), symbol: "bubble.left", size: .small) { model.ask() }
                    .fixedSize()
            }
            HStack(alignment: .top, spacing: NTheme.Space.xxxl) {
                contents(project).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                ProjectSide(model: model, showsConnections: $model[shows: .connections]).frame(width: 204, alignment: .topLeading)
            }
        }
        .padding(.top, NTheme.Space.s)
        .padding(.horizontal, NTheme.Space.inset)
    }

    // MARK: What is in it

    @ViewBuilder
    private func contents(_ project: Project) -> some View {
        if model.phase == .loading {
            LateSpinner()
        } else if model.items.isEmpty {
            nothing(project).transition(.opacity)
        } else {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                if model.glance.kinds.count > 1 { filter }
                list
            }
            .transition(.opacity)
        }
    }

    private var filter: some View {
        NSegmented(
            [NOption(ProjectKind?.none, L("Tudo", "Everything"))] + model.glance.kinds.map { NOption($0, $0.pluralName) },
            selection: $model.kind, label: L("Mostrar", "Show")
        )
    }

    private var list: some View {
        NScroll {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.shown) { group in
                    NSectionHeader(group.title).padding(.top, group.id == model.shown.first?.id ? NTheme.Space.xs : NTheme.Space.m)
                    ForEach(group.items) { item in ItemRow(item: item, model: model) { move(item, to: $0) } }
                }
            }
            .padding(.bottom, NTheme.Space.l)
            // The highlight of a row reaches beyond its text, and the list cuts what leaves it.
            .padding(.horizontal, NTheme.Space.m)
            .nAnimation(.control, value: model.shown)
        }
        .padding(.horizontal, -NTheme.Space.m)
    }


    private func move(_ item: ProjectItem, to project: UUID?) {
        guard project != model.id else { return }
        attempt {
            let undo = try await model.move(item, to: project)
            let place = model.desk.project(project)?.name
            onToast(NToastItem(place.map { L("Agora em \($0)", "Now in \($0)") } ?? L("Fora do projeto", "Out of the project"), symbol: "checkmark") {
                attempt { try await undo() }
            })
        }
    }

    private func nothing(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.l) {
            HStack(spacing: NTheme.Space.m) {
                ForEach(ProjectKind.allCases, id: \.self) { kind in
                    Image(systemName: kind.symbol).font(NTheme.Fonts.symbol(18, weight: .light)).foregroundStyle(NProject.color(project))
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                Text(L("Nada aqui ainda", "Nothing here yet")).nText(.title, NTheme.textPrimary)
                Text(explanation(project)).nText(.body, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            if !project.isArchived {
                NButton(L("Nova nota", "New note"), symbol: "square.and.pencil", size: .small) { attempt { try await model.createNote() } }
            }
        }
        .frame(maxWidth: 300, maxHeight: .infinity, alignment: .leading)
        .padding(.bottom, NTheme.Space.xxxl)
    }

    private func explanation(_ project: Project) -> String {
        if project.isArchived { return L("Este projeto foi arquivado vazio.", "This project was archived empty.") }
        return model.isInUse
            ? L("As próximas reuniões, notas e conversas entram neste projeto.", "The next meetings, notes and conversations go into this project.")
            : L("Com o projeto em uso, as próximas reuniões, notas e conversas entram nele.", "While the project is in use, the next meetings, notes and conversations go into it.")
    }

    private var whatStays: String {
        let words = model.glance.words
        guard !words.isEmpty else { return L("Não há nada nele.", "There is nothing in it.") }
        return L("Nada do que está nele é apagado: \(words) ficam sem projeto.", "Nothing in it is deleted: \(words) stay, without a project.")
    }

    private func attempt(_ action: @escaping @MainActor () async throws -> Void) {
        Task { do { try await action() } catch { onFailure(error) } }
    }
}

private struct ItemRow: View {
    let item: ProjectItem
    let model: ProjectModel
    let onMove: @MainActor (UUID?) -> Void
    @State private var isMoving = false

    var body: some View {
        let kind = ProjectKind(item.id)
        NRow(item.title) {
            model.open(item)
        } leading: {
            Image(systemName: kind.symbol).font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary).frame(width: 16)
                .accessibilityLabel(kind.name)
        } trailing: {
            Text(model.time(of: item))
        } actions: {
            // An archived one may be the only one there is.
            if model.desk.hasProjects { NIconButton("folder", label: moving) { isMoving = true } }
        }
        .nProjectMenu(isPresented: $isMoving, model.desk, selected: model.id, onSelect: onMove)
        .accessibilityActions { if model.desk.hasProjects { Button(moving) { isMoving = true } } }
    }

    private var moving: String { L("Mover para outro projeto", "Move to another project") }
}
