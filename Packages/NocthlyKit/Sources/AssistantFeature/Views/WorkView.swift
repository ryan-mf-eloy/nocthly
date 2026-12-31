import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What the assistant did for the text below it, in one line: what it is doing now, and afterwards where it looked.
/// The steps are one click away. Results with a drawing of their own stay on the panel.
struct WorkView: View {
    let work: Work
    /// The last part of an answer that is still coming.
    let isLive: Bool
    let onOpen: (URL) -> Void
    var memories: (any MemoryRepository)?
    @State private var isOpen = false
    @State private var isHovered = false
    @Environment(\.showsAssistantSteps) private var opensAtFirst

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            VStack(alignment: .leading, spacing: 0) {
                Button { isOpen.toggle() } label: { line }
                    .buttonStyle(.plain)
                    .onHover { isHovered = $0 }
                    .disabled(work.steps.isEmpty)
                    .accessibilityHint(isOpen ? L("Recolhe os passos", "Hides the steps") : L("Mostra os passos", "Shows the steps"))
                if isOpen { steps.transition(.opacity) }
            }
            ForEach(work.tools) { tool in
                if let widget = tool.widget {
                    WidgetView(widget: widget, id: tool.id, date: tool.finishedAt, onOpen: onOpen).transition(.opacity.combined(with: .offset(y: 6)))
                }
                if let change = tool.memoryChange, let memories {
                    MemoryLine(change: change, memories: memories).transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
        }
        .nAnimation(.control, value: isOpen)
        .nAnimation(.route, value: work.tools.map(\.state))
        .nAnimation(.route, value: isLive)
        .onAppear { if opensAtFirst { isOpen = true } }
    }

    // MARK: The line

    private var line: some View {
        HStack(spacing: 6) {
            Group {
                if isLive { now } else { past }
            }
            .transition(.opacity)
            if !work.steps.isEmpty {
                Image(systemName: "chevron.right")
                    .font(NTheme.Fonts.symbol(8.5, weight: .semibold))
                    .foregroundStyle(NTheme.textTertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .opacity(isOpen || isHovered ? 1 : 0.6)
                    .accessibilityHidden(true)
            }
        }
        .nText(.caption, isHovered ? NTheme.textPrimary : NTheme.textSecondary)
        .lineLimit(1)
        .frame(minHeight: NTheme.minimumTarget)
        .contentShape(Rectangle())
        .nAnimation(.press, value: isHovered)
    }

    @ViewBuilder private var now: some View {
        if let tool = work.active {
            ServiceIcon(id: tool.service.iconID, name: tool.service.name, size: 14).accessibilityHidden(true)
            Text(ActionText.progress(of: tool))
                .foregroundStyle(tool.state == .waiting ? NTheme.warning : NTheme.textPrimary)
                .contentTransition(.opacity)
                .nShimmer(tool.state == .running)
        } else {
            ThinkingLine()
        }
    }

    @ViewBuilder private var past: some View {
        let sources = work.isDrawn ? [] : work.sources
        if work.isDrawn { Text(L("Passos", "Steps")) }
        ForEach(Array(sources.prefix(3).enumerated()), id: \.offset) { index, source in
            if index > 0 { dot }
            ServiceIcon(id: source.iconID, name: source.name, size: 14).accessibilityHidden(true)
            Text(source.name)
        }
        if sources.count > 1 {
            dot
            Text(L("\(sources.count) fontes", "\(sources.count) sources")).foregroundStyle(NTheme.textTertiary)
        }
        if work.tools.isEmpty { Text(L("Raciocínio", "Reasoning")) }
        if !work.problems.isEmpty { Text(work.problems).foregroundStyle(NTheme.warning) }
    }

    private var dot: some View { Text("·").foregroundStyle(NTheme.textTertiary).accessibilityHidden(true) }

    // MARK: Steps

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(work.steps) { step in
                switch step {
                case .reasoning(_, let text):
                    Text(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .nText(.caption, NTheme.textSecondary)
                        .lineSpacing(3)
                        .padding(.vertical, 6)
                        .accessibilityLabel(L("Raciocínio: ", "Reasoning: ") + text)
                case .tool(let tool):
                    ToolStep(tool: tool)
                }
            }
        }
        // Under the first letter of the line.
        .padding(.leading, 20)
    }
}

struct ThinkingLine: View {
    /// What it does instead, when it is something else.
    var label: String?

    var body: some View {
        HStack(spacing: 6) {
            NocthlyFace(mood: .thinking).foregroundStyle(NTheme.textPrimary).frame(height: 12)
            Text(label ?? L("Pensando", "Thinking")).nText(.caption, NTheme.textPrimary).lineLimit(1).truncationMode(.middle).nShimmer()
        }
        .frame(minHeight: NTheme.minimumTarget)
        .accessibilityElement(children: .combine)
    }
}

/// One tool in one line, with what went in and out on request.
private struct ToolStep: View {
    let tool: ToolActivity
    @State private var isExpanded = false
    @State private var isHovered = false

    /// Results can be whole documents.
    private static let longestResult = 2000

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isExpanded.toggle() } label: { line }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .accessibilityLabel([ActionText.name(of: tool), tool.detail, stateName].compactMap(\.self).joined(separator: ", "))
                .accessibilityHint(isExpanded ? L("Recolhe os detalhes", "Hides the details") : L("Mostra os detalhes", "Shows the details"))
            if isExpanded { details.transition(.opacity) }
        }
        .nAnimation(.control, value: isExpanded)
    }

    private var line: some View {
        HStack(spacing: NTheme.Space.s) {
            ServiceIcon(id: tool.service.iconID, name: tool.service.name, size: 12)
            Text(ActionText.name(of: tool)).nText(.body, isHovered ? NTheme.textPrimary : NTheme.textPrimary.opacity(0.8)).lineLimit(1).layoutPriority(1)
            if let detail = tool.detail { Text(detail).nText(.caption, NTheme.textTertiary).lineLimit(1) }
            Spacer(minLength: NTheme.Space.s)
            mark
        }
        .frame(height: NTheme.minimumTarget)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var mark: some View {
        switch tool.state {
        case .running: NSpinner(size: 11, color: NTheme.textSecondary)
        case .done: NCheckmark(size: 11, color: NTheme.textTertiary)
        case .waiting, .failed: Text(stateName).nText(.caption, tool.state == .failed ? NTheme.danger : NTheme.warning).fixedSize()
        case .notAllowed, .cancelled: Text(stateName).nText(.caption, NTheme.textSecondary).fixedSize()
        }
    }

    private var stateName: String {
        switch tool.state {
        case .running: L("em andamento", "running")
        case .waiting: L("esperando você", "waiting for you")
        case .done: L("concluída", "done")
        case .failed: L("falhou", "failed")
        case .notAllowed: L("não permitida", "not allowed")
        case .cancelled: L("interrompida", "stopped")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            FieldList(fields: ToolText.fields(of: tool.arguments, schema: tool.schema))
            if let result = tool.result?.text, !result.isEmpty, tool.state != .notAllowed, tool.state != .cancelled {
                Text(result.count > Self.longestResult ? result.prefix(Self.longestResult) + "…" : result[...])
                    .nText(.code, NTheme.textSecondary)
                    .lineLimit(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, 20)
        .padding(.bottom, NTheme.Space.s)
    }
}

/// Arguments as label and value, with nothing cut.
struct FieldList: View {
    let fields: [ToolText.Field]

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.m) {
                    if !field.label.isEmpty {
                        Text(field.label)
                            .nText(.caption, NTheme.textSecondary)
                            .lineLimit(2)
                            .frame(width: 84, alignment: .leading)
                    }
                    Text(field.value)
                        .nText(.body, NTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private nonisolated struct ShowsStepsKey: EnvironmentKey {
    static let defaultValue = false
}

nonisolated extension EnvironmentValues {
    /// Starts with the steps open. Only the scenes use it.
    var showsAssistantSteps: Bool {
        get { self[ShowsStepsKey.self] }
        set { self[ShowsStepsKey.self] = newValue }
    }
}
