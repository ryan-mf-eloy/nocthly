import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The connections the assistant may use in the project, and what it is told about it.
struct ProjectSide: View {
    @Bindable var model: ProjectModel
    @Binding var showsConnections: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            // One line, always at the same height: there is room below it for the list, whatever the length of the context.
            header(L("Conexões", "Connections")) { connections }
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                header(L("Contexto", "Context")) {
                    if model.isUnsaved {
                        PlainButton { Task { await model.saveContext() } } label: { isHovered in
                            Text(L("Não foi salvo. Tentar de novo", "Not saved. Try again")).nText(.caption, isHovered ? NTheme.textPrimary : NTheme.warning)
                                .lineLimit(1)
                        }
                        .transition(.opacity)
                    }
                }
                context
            }
        }
        .nAnimation(.control, value: model.isUnsaved)
    }

    /// All the room beside the title goes to what is there. The space inside a section header takes half of it, which is not
    /// enough in a column this narrow: "2 de 3" was cut.
    private func header(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            NSectionHeader(title).fixedSize()
            trailing().frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var context: some View {
        NTextArea(L("O que o assistente deve saber", "What the assistant should know"), text: $model.context, lines: 4...15, isBordered: false)
            .overlay(alignment: .topLeading) {
                if model.context.isEmpty {
                    // Below the first line, which is the name of the field.
                    Text(L(
                        "Quem é o cliente, o que as siglas querem dizer, prazos, o que importa.",
                        "Who the client is, what the acronyms mean, deadlines, what matters."
                    ))
                    .nText(.body, NTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)
                    .allowsHitTesting(false)
                }
            }
    }

    // MARK: Connections

    @ViewBuilder private var connections: some View {
        if model.connections.isEmpty {
            NButton(L("Conectar um serviço", "Connect a service"), kind: .ghost, size: .small) { model.showConnections() }
                .fixedSize()
                .padding(.trailing, -NTheme.Space.s)
        } else {
            PlainButton { showsConnections.toggle() } label: { isHovered in
                HStack(spacing: 6) {
                    if !model.allowed.isEmpty { marks }
                    Text(summary).nText(.body, isHovered || showsConnections ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                        .contentTransition(.opacity)
                    Image(systemName: "chevron.down").font(NTheme.Fonts.symbol(9, weight: .semibold)).foregroundStyle(NTheme.textTertiary)
                        .rotationEffect(.degrees(showsConnections ? 180 : 0))
                }
                .frame(minHeight: NTheme.minimumTarget)
            }
            .nAnimation(.control, value: model.allowed)
            .nAnimation(.control, value: showsConnections)
            .accessibilityLabel(L("Conexões permitidas", "Allowed connections"))
            .accessibilityValue(([summary] + (model.usesEveryConnection ? [] : model.allowed.map(model.accounts.fullName))).joined(separator: ", "))
            .nPopover(isPresented: $showsConnections, alignment: .trailing) { ConnectionChoice(model: model) }
        }
    }

    /// A few of them: how many there are is in the words.
    private var marks: some View {
        HStack(spacing: 5) {
            ForEach(model.allowed.prefix(3)) { connection in
                ServiceIcon(id: connection.catalogID, name: connection.name, size: 16).transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .accessibilityHidden(true)
    }

    private var summary: String {
        let allowed = model.allowed
        if model.usesEveryConnection { return L("Todas", "All") }
        if allowed.isEmpty { return L("Nenhuma", "None") }
        if allowed.count == 1 { return model.accounts.label(of: allowed[0].id) ?? allowed[0].name }
        return L("\(allowed.count) de \(model.connections.count)", "\(allowed.count) of \(model.connections.count)")
    }
}

/// Every connection with its switch, below the one that allows them all.
private struct ConnectionChoice: View {
    @Bindable var model: ProjectModel

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            NToggle(L("Todas", "All of them"), detail: L("Também as que você conectar depois", "Also those you connect later"), isOn: $model[allows: nil])
            NDivider().padding(.vertical, NTheme.Space.xs)
            if model.connections.count > Self.shown {
                NScroll { lines }.frame(height: (CGFloat(Self.shown) + 0.5) * NTheme.Space.row)
            } else {
                lines
            }
        }
        .padding(.horizontal, NTheme.Space.l)
        .padding(.vertical, NTheme.Space.s)
        .frame(width: 292)
    }

    /// Half of one more says there is something below.
    private static let shown = 5

    private var lines: some View {
        let accounts = model.accounts
        return VStack(spacing: 0) {
            ForEach(model.connections) { connection in
                HStack(spacing: NTheme.Space.m) {
                    ServiceIcon(id: connection.catalogID, name: connection.name, size: 18).accessibilityHidden(true)
                    NToggle(accounts.service(of: connection), detail: accounts.label(of: connection.id), isOn: $model[allows: connection.id])
                }
                .frame(height: NTheme.Space.row)
            }
        }
    }
}
