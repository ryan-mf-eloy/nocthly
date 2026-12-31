import NocthlyCore
import SwiftUI

/// The colours that each service gives to the state of an issue.
nonisolated enum IssueStyle {
    typealias State = WidgetModel.Issue.State

    static func color(_ issue: WidgetModel.Issue, serviceID: String?) -> NColorValue {
        if let hex = issue.colorHex, let color = NColorValue(hex: hex) { return color.readable(minimum: 3) }
        let hex: String? = switch (serviceID, issue.state) {
        case (_, .backlog), (_, .draft): nil
        case (_, .cancelled) where !issue.isPullRequest: nil
        case ("github", .todo), ("github", .open), ("gitlab", .open), (_, .open): "#3FB950"
        case ("github", .done), (_, .merged): "#A371F7"
        case (_, .cancelled): "#F85149"
        case ("linear", .todo), (_, .todo): nil
        case ("linear", .started): "#F2C94C"
        case ("linear", .review): "#4CB782"
        case ("linear", .done): "#8C97F5"
        case (_, .started), (_, .review): "#5AA2FF"
        case (_, .done): "#34D399"
        }
        return hex.flatMap(NColorValue.init(hex:)) ?? NColorValue(white: 0.62)
    }

    static func name(_ issue: WidgetModel.Issue) -> String {
        if let name = issue.stateName, !name.isEmpty { return name }
        return switch issue.state {
        case .backlog: L("Para depois", "Backlog")
        case .todo: issue.isPullRequest ? L("Aberto", "Open") : L("A fazer", "To do")
        case .started: L("Em andamento", "In progress")
        case .review: L("Em revisão", "In review")
        case .done: L("Concluída", "Done")
        case .cancelled: issue.isPullRequest ? L("Fechado", "Closed") : L("Cancelada", "Cancelled")
        case .draft: L("Rascunho", "Draft")
        case .open: L("Aberto", "Open")
        case .merged: L("Mesclado", "Merged")
        }
    }

    static func priority(_ level: Int) -> String {
        switch level {
        case 1: L("Urgente", "Urgent")
        case 2: L("Alta", "High")
        case 3: L("Média", "Medium")
        case 4: L("Baixa", "Low")
        default: L("Sem prioridade", "No priority")
        }
    }

    static func checks(_ checks: WidgetModel.Issue.Checks) -> (symbol: String, color: Color, name: String) {
        switch checks {
        case .passed: ("checkmark", NTheme.success, L("Testes passaram", "Checks passed"))
        case .failed: ("xmark", NTheme.danger, L("Testes falharam", "Checks failed"))
        case .running: ("circle.dotted", NTheme.warning, L("Testes em andamento", "Checks running"))
        }
    }

    static func review(_ review: WidgetModel.Issue.Review) -> (symbol: String, color: Color, name: String) {
        switch review {
        case .approved: ("person.fill.checkmark", NTheme.success, L("Aprovado", "Approved"))
        case .changesRequested: ("person.fill.xmark", NTheme.danger, L("Pediram mudanças", "Changes requested"))
        case .waiting: ("person.fill.questionmark", NTheme.textTertiary, L("Esperando revisão", "Waiting for review"))
        }
    }

    /// Everything a row shows, in words.
    static func spoken(_ row: WidgetModel.Row, _ issue: WidgetModel.Issue, _ format: WidgetFormat) -> String {
        var parts = [issue.key, row.title, name(issue)].compactMap(\.self)
        if let priority = issue.priority, priority > 0 { parts.append(L("prioridade \(self.priority(priority))", "\(self.priority(priority)) priority")) }
        parts += issue.labels.map(\.name)
        if let checks = issue.checks { parts.append(self.checks(checks).name) }
        if let review = issue.review { parts.append(self.review(review).name) }
        if !issue.assignees.isEmpty { parts.append(WidgetFormat.people(issue.assignees)) }
        if let due = issue.due { parts.append(L("prazo \(format.ago(due))", "due \(format.ago(due))")) }
        return parts.joined(separator: ", ")
    }
}

struct IssueList: View {
    let rows: [WidgetModel.Row]
    let serviceID: String?
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let issues = rows.map(\.issue)
        let format = WidgetFormat(now: fixedNow ?? Date())
        let columns = IssueColumns(
            hasPriority: issues.contains { $0?.priority != nil },
            keyWidth: CGFloat(min(issues.compactMap { $0?.key?.count }.max() ?? 0, 12)) * 6.9
        )
        GrowingList(rows) { row, _, isFollowed in
            if let issue = row.issue {
                ActionRow(
                    row: row, label: IssueStyle.spoken(row, issue, format), showsDivider: isFollowed, inset: columns.titleStart, onOpen: onOpen
                ) {
                    IssueRow(title: row.title, issue: issue, serviceID: serviceID, columns: columns, format: format)
                }
            }
        }
    }
}

/// So that ids and titles start at the same place in every row.
private struct IssueColumns {
    var hasPriority: Bool
    var keyWidth: CGFloat
    static let spacing: CGFloat = 10

    var titleStart: CGFloat { (hasPriority ? 14 + Self.spacing : 0) + (keyWidth > 0 ? keyWidth + Self.spacing : 0) + 14 + Self.spacing }
}

private struct IssueRow: View {
    let title: String
    let issue: WidgetModel.Issue
    let serviceID: String?
    let columns: IssueColumns
    let format: WidgetFormat

    var body: some View {
        HStack(spacing: IssueColumns.spacing) {
            if columns.hasPriority { PriorityBars(level: issue.priority ?? 0) }
            if columns.keyWidth > 0 {
                Text(issue.key ?? "")
                    .nText(.caption, NTheme.textTertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: columns.keyWidth, alignment: .leading)
            }
            StateMark(issue: issue, serviceID: serviceID)
            Text(title)
                .nText(.body, isOver ? NTheme.textSecondary : NTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !issue.labels.isEmpty { LabelDots(labels: issue.labels) }
            if let due = issue.due, !isOver {
                Text(format.ago(due)).nText(.caption, format.isOverdue(due) ? NTheme.danger : NTheme.textTertiary).fixedSize()
            }
            if let checks = issue.checks {
                let look = IssueStyle.checks(checks)
                Image(systemName: look.symbol).font(NTheme.Fonts.symbol(10.5, weight: .semibold)).foregroundStyle(look.color).frame(width: 14)
            }
            if let review = issue.review {
                let look = IssueStyle.review(review)
                Image(systemName: look.symbol).font(NTheme.Fonts.symbol(12)).foregroundStyle(look.color).frame(width: 18)
            }
            if let person = issue.assignees.first { NAvatar(name: person, side: 20) }
        }
    }

    private var isOver: Bool { !issue.isOpen }
}

/// One issue as a small page: what it is, how it is going, and its text.
struct IssuePage: View {
    let row: WidgetModel.Row
    let issue: WidgetModel.Issue
    let serviceID: String?
    let markdown: String
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Text(row.title).nText(.heading, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                if let key = issue.key { Text(key).nText(.caption, NTheme.textTertiary).monospacedDigit().fixedSize() }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            IssueFacts(issue: issue, serviceID: serviceID, format: format)
            ActionPanel(row: row, onOpen: onOpen)
            if !markdown.allSatisfy(\.isWhitespace) {
                Collapsible(limit: 150) { MarkdownView(markdown, onOpen: onOpen) }.padding(.top, 2)
            }
        }
        .staggeredAppear(index: 0)
    }
}

/// State, people, dates and labels on as few lines as they need.
struct IssueFacts: View {
    let issue: WidgetModel.Issue
    let serviceID: String?
    let format: WidgetFormat

    var body: some View {
        Wrap {
            Fact(IssueStyle.name(issue)) { StateMark(issue: issue, serviceID: serviceID) }
            if let priority = issue.priority, priority > 0 { Fact(IssueStyle.priority(priority)) { PriorityBars(level: priority) } }
            ForEach(Array(issue.assignees.prefix(4).enumerated()), id: \.offset) { _, person in
                Fact(person) { NAvatar(name: person, side: 18).accessibilityHidden(true) }
            }
            if let due = issue.due { Fact(format.ago(due)) { FactSymbol("calendar") } }
            if let checks = issue.checks {
                let look = IssueStyle.checks(checks)
                Fact(look.name) { FactSymbol(look.symbol, color: look.color) }
            }
            if let review = issue.review {
                let look = IssueStyle.review(review)
                Fact(look.name) { FactSymbol(look.symbol, color: look.color) }
            }
            ForEach(Array(issue.labels.prefix(6).enumerated()), id: \.offset) { _, label in
                Fact(label.name) { Circle().fill(LabelDots.color(of: label)).frame(width: 7, height: 7) }
            }
        }
    }
}

/// A mark and a word or two.
struct Fact<Mark: View>: View {
    private let text: String
    private let mark: Mark

    init(_ text: String, @ViewBuilder mark: () -> Mark) {
        self.text = text
        self.mark = mark()
    }

    var body: some View {
        HStack(spacing: 6) {
            mark
            Text(text).nText(.body, NTheme.textPrimary.opacity(0.8)).lineLimit(1)
        }
        .frame(minHeight: 20)
        .accessibilityElement(children: .combine)
    }
}

struct FactSymbol: View {
    private let symbol: String
    private let color: Color

    init(_ symbol: String, color: Color = NTheme.textSecondary) {
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Image(systemName: symbol).font(NTheme.Fonts.symbol(12)).foregroundStyle(color).accessibilityHidden(true)
    }
}

/// Three bars, as many of them lit as it matters. Urgent stands out from the row.
struct PriorityBars: View {
    /// 1 is urgent, 4 is low, 0 is none.
    let level: Int

    var body: some View {
        Group {
            if level == 1 {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(NTheme.warning)
                    .frame(width: 13, height: 13)
                    .overlay { Image(systemName: "exclamationmark").font(NTheme.Fonts.symbol(8, weight: .bold)).foregroundStyle(NTheme.textOnLight) }
            } else {
                HStack(alignment: .bottom, spacing: 1.5) {
                    ForEach(0..<3, id: \.self) { bar in
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(NTheme.textPrimary.opacity(level > 0 && bar < 5 - level ? 0.85 : 0.2))
                            .frame(width: 3, height: level == 0 ? 3 : 5 + CGFloat(bar) * 3)
                    }
                }
            }
        }
        .frame(width: 14, height: 14, alignment: level == 1 || level == 0 ? .center : .bottom)
        .accessibilityElement()
        .accessibilityLabel(IssueStyle.priority(level))
    }
}

/// A branch that asks to come back, or that did. The symbols of the system for it are hardly there at this size.
private nonisolated struct BranchShape: Shape {
    let isMerged: Bool

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height) / 14
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * side, y: rect.minY + y * side) }
        func ring(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: point(x - 1.8, y - 1.8), size: CGSize(width: 3.6 * side, height: 3.6 * side)) }
        var path = Path()
        path.addEllipse(in: ring(3, 2.7))
        path.addEllipse(in: ring(3, 11.3))
        path.move(to: point(3, 4.5))
        path.addLine(to: point(3, 9.5))
        if isMerged {
            path.addEllipse(in: ring(11, 8))
            path.move(to: point(3, 4.5))
            path.addCurve(to: point(9.2, 8), control1: point(3.4, 7), control2: point(6, 8))
        } else {
            path.addEllipse(in: ring(11, 11.3))
            path.move(to: point(11, 9.5))
            path.addLine(to: point(11, 5.2))
            path.addQuadCurve(to: point(8.5, 2.7), control: point(11, 2.7))
            path.addLine(to: point(7, 2.7))
            path.move(to: point(8.8, 0.9))
            path.addLine(to: point(7, 2.7))
            path.addLine(to: point(8.8, 4.5))
        }
        return path
    }
}

/// How far an issue has come, as a circle that fills up. Pull requests have the mark of their branch.
struct StateMark: View {
    let issue: WidgetModel.Issue
    let serviceID: String?

    var body: some View {
        let color = IssueStyle.color(issue, serviceID: serviceID).color
        Group {
            if issue.isPullRequest {
                BranchShape(isMerged: issue.state == .merged).stroke(color, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            } else {
                circle(color)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityElement()
        .accessibilityLabel(IssueStyle.name(issue))
    }

    private var filling: Double {
        switch issue.state {
        case .started: 0.5
        case .review: 0.75
        default: 0
        }
    }

    @ViewBuilder
    private func circle(_ color: Color) -> some View {
        switch issue.state {
        case .done, .merged:
            Circle().fill(color).overlay {
                Image(systemName: "checkmark").font(NTheme.Fonts.symbol(7.5, weight: .bold)).foregroundStyle(NTheme.textOnLight)
            }
        case .cancelled:
            Circle().fill(color).overlay {
                Image(systemName: "xmark").font(NTheme.Fonts.symbol(6.5, weight: .bold)).foregroundStyle(NTheme.textOnLight)
            }
        case .backlog, .draft:
            Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .butt, dash: [2.1, 1.7])).padding(0.5)
        case .todo, .started, .review, .open:
            Circle().strokeBorder(color, lineWidth: 1.5).padding(0.5).overlay {
                if filling > 0 {
                    // A thick line around a small circle is a slice.
                    Circle().trim(from: 0, to: filling).stroke(color, lineWidth: 3.6).rotationEffect(.degrees(-90)).frame(width: 3.6, height: 3.6)
                } else if serviceID == "github" || issue.state == .open {
                    Circle().fill(color).frame(width: 3.5, height: 3.5)
                }
            }
        }
    }
}

struct LabelDots: View {
    let labels: [WidgetModel.Label]

    var body: some View {
        HStack(spacing: -2) {
            ForEach(Array(labels.prefix(4).enumerated()), id: \.offset) { index, label in
                Circle().fill(Self.color(of: label))
                    .frame(width: 8, height: 8)
                    .overlay { Circle().stroke(NTheme.panel, lineWidth: 1).padding(-0.5) }
                    .zIndex(Double(labels.count - index))
            }
        }
        .nTooltip(labels.map(\.name).joined(separator: ", "))
        .accessibilityHidden(true)
    }

    static func color(of label: WidgetModel.Label) -> Color {
        (label.colorHex.flatMap(NColorValue.init(hex:))?.readable(minimum: 3) ?? ServiceStyle.color(for: label.name)).color
    }
}

extension WidgetModel.Row {
    nonisolated var issue: WidgetModel.Issue? { if case .issue(let issue)? = detail { issue } else { nil } }
    nonisolated var message: WidgetModel.Message? { if case .message(let message)? = detail { message } else { nil } }
    nonisolated var mail: WidgetModel.Mail? { if case .mail(let mail)? = detail { mail } else { nil } }
    nonisolated var page: WidgetModel.Page? { if case .page(let page)? = detail { page } else { nil } }
    nonisolated var meeting: WidgetModel.Meeting? { if case .meeting(let meeting)? = detail { meeting } else { nil } }
}
