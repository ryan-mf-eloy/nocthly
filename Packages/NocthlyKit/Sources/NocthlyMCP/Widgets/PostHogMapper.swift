import Foundation
import NocthlyCore

/// PostHog answers every question through one tool that takes a line of text: `call <tool> <json>`, or what helps to find
/// the tool. The answer is a table with bars between the columns, or data.
enum PostHogMapper {
    /// Whether there is something to look at, and not the help or the schema of a tool.
    static func isAnswer(_ payload: Payload, _ context: WidgetContext) -> Bool {
        guard context.toolName.hasPrefix("exec") else { return true }
        guard context.call.arguments.text("command")?.hasPrefix("call ") == true else { return false }
        return payload.json != nil || !rows(payload.text).isEmpty
    }

    static func widget(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        if let json = payload.json { return trend(json, context) }
        let rows = rows(payload.text)
        guard let columns = rows.first else { return nil }
        let items = rows.dropFirst().map { row in JSONValue.object(Dictionary(zip(columns, row.map(JSONValue.string))) { first, _ in first }) }
        if columns.count == 2, let made = NumberMapper.series(items, context, title: title(context)) { return made }
        let kept = rows.dropFirst().prefix(WidgetContext.rowLimit).map { $0.map { context.clipped($0, 200) } }
        return context.widget(.table(columns: columns.map { context.clipped($0, 60) }, rows: Array(kept)), title: title(context))
    }

    /// One line in time, with a number for each day. Several are left to the table.
    private static func trend(_ json: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let series = json.items("results", "result") ?? json.list, series.count == 1,
            let days = series[0].items("days"), let data = series[0].items("data"), days.count == data.count
        else { return nil }
        let label = series[0].text("label") ?? L("Total", "Total")
        return NumberMapper.series(zip(days, data).map { ["date": $0, label: $1] }, context, title: title(context))
    }

    /// The last table of the text: with two periods, the current one.
    private static func rows(_ text: String) -> [[String]] {
        let blocks = text.split(separator: "\n\n").map { block in
            block.split(separator: "\n").map { line in
                line.split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.replacing(" (partial)", with: "").trimmingCharacters(in: .whitespaces) }
            }.filter { $0.count > 1 }
        }
        return blocks.last { rows in rows.count > 1 && rows.allSatisfy { $0.count == rows[0].count } } ?? []
    }

    /// The name of the tool inside says more than the one that runs it.
    private static func title(_ context: WidgetContext) -> String? {
        context.call.arguments.text("command")?.split(separator: " ").dropFirst().first { !$0.hasPrefix("--") }
            .map { ServerTool.readable(String($0)) }
    }
}
