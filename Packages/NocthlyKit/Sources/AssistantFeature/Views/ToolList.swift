import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What the assistant did, in order. A result with a view of its own takes the place of its line.
struct ToolList: View {
    let tools: [ToolActivity]
    let onOpen: (URL) -> Void
    @State private var showsAll = false

    /// More quiet lines than this are folded into one.
    private static let foldingLimit = 3

    var body: some View {
        let quiet = tools.filter { $0.state == .done && $0.widget == nil }
        let isFolded = quiet.count > Self.foldingLimit && !showsAll
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if isFolded { fold(quiet.count) }
            ForEach(isFolded ? tools.filter { tool in !quiet.contains { $0.id == tool.id } } : tools) { tool in
                ToolCard(tool: tool, onOpen: onOpen).transition(.opacity)
            }
        }
        .nAnimation(.route, value: tools.map(\.state))
        .nAnimation(.control, value: showsAll)
    }

    private func fold(_ count: Int) -> some View {
        NButton(L("\(count) ações concluídas", "\(count) actions done"), symbol: "checkmark", kind: .ghost, size: .small) { showsAll = true }
            .padding(.leading, -NTheme.Space.m)
            .accessibilityHint(L("Mostra todas", "Shows them all"))
    }
}

private struct ToolCard: View {
    let tool: ToolActivity
    let onOpen: (URL) -> Void

    var body: some View {
        if let widget = tool.widget {
            WidgetView(widget: widget, onOpen: onOpen)
        } else {
            ToolLine(tool: tool)
        }
    }
}

/// One tool in one line, with what went in and out on request.
private struct ToolLine: View {
    let tool: ToolActivity
    @State private var isExpanded = false

    /// Results can be whole documents.
    private static let longestResult = 2000

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isExpanded.toggle() } label: { line }
                .buttonStyle(.plain)
                .accessibilityLabel([tool.title, tool.service.name, tool.detail, stateName].compactMap(\.self).joined(separator: ", "))
                .accessibilityHint(isExpanded ? L("Recolhe os detalhes", "Hides the details") : L("Mostra os detalhes", "Shows the details"))
            if isExpanded { details.transition(.opacity) }
        }
        .background(NTheme.surface, in: shape)
        .overlay { if tool.state == .waiting { shape.strokeBorder(NTheme.warning.opacity(0.5)) } }
        .nAnimation(.control, value: isExpanded)
    }

    private var line: some View {
        HStack(spacing: NTheme.Space.s) {
            ServiceIcon(id: tool.service.iconID, name: tool.service.name, size: 20)
            Text(tool.title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary).lineLimit(1).layoutPriority(1)
            Text(tool.detail ?? tool.service.name).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
            Spacer(minLength: NTheme.Space.s)
            mark
        }
        .padding(.leading, NTheme.Space.s)
        .padding(.trailing, NTheme.Space.m)
        .frame(height: 36)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var mark: some View {
        switch tool.state {
        case .running:
            NSpinner(size: 13, color: NTheme.textSecondary)
        case .waiting:
            label(NTheme.warning)
        case .done:
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NTheme.textTertiary)
        case .failed:
            label(NTheme.danger)
        case .notAllowed, .cancelled:
            label(NTheme.textSecondary)
        }
    }

    private func label(_ color: Color) -> some View {
        Text(stateName).font(NTheme.Fonts.caption).foregroundStyle(color).fixedSize()
    }

    private var stateName: String {
        switch tool.state {
        case .running: L("Em andamento", "Running")
        case .waiting: L("Esperando você", "Waiting for you")
        case .done: L("Concluída", "Done")
        case .failed: L("Falhou", "Failed")
        case .notAllowed: L("Não permitida", "Not allowed")
        case .cancelled: L("Interrompida", "Stopped")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            FieldList(fields: ToolText.fields(of: tool.arguments, schema: tool.schema))
            if let result = tool.result?.text, !result.isEmpty, tool.state != .notAllowed, tool.state != .cancelled {
                Text(result.count > Self.longestResult ? result.prefix(Self.longestResult) + "…" : result[...])
                    .font(NTheme.Fonts.code)
                    .foregroundStyle(NTheme.textSecondary)
                    .lineLimit(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, NTheme.Space.m)
        .padding(.bottom, NTheme.Space.m)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

/// Arguments as label and value, with nothing cut.
struct FieldList: View {
    let fields: [ToolText.Field]

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.m) {
                    Text(field.label)
                        .font(NTheme.Fonts.caption)
                        .foregroundStyle(NTheme.textSecondary)
                        .lineLimit(1)
                        .frame(width: 84, alignment: .leading)
                    Text(field.value)
                        .font(NTheme.Fonts.body)
                        .foregroundStyle(NTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
