import Foundation
import NocthlyCore

/// Numbers that are worth a drawing: one that is the answer, one for each day, one for each name.
enum NumberMapper {
    typealias Figure = WidgetModel.Figure

    /// Objects with one name or date and one number each. The numbers stay in the widget as a table too.
    static func series(_ items: [JSONValue], _ context: WidgetContext, title: String? = nil) -> WidgetModel? {
        let items = Array(items.prefix(WidgetContext.rowLimit * 2))
        guard items.count >= 3, let keys = keys(of: items) else { return nil }
        var points: [(date: Date?, point: Figure.Point)] = []
        for item in items {
            guard let object = item.objectValue, let value = object[keys.value].flatMap(number), let name = object[keys.label],
                let label = context.when(keys.isTime ? name : nil) ?? name.displayText
            else { return nil }
            points.append((keys.isTime ? context.date(name) : nil, .init(context.clipped(label, 24), value)))
        }
        let isDated = points.allSatisfy { $0.date != nil }
        // Names side by side can be compared up to a point. After it, a table reads better.
        guard isDated || keys.isTime || points.count <= 12 else { return nil }
        if isDated { points.sort { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) } }

        let unit = unit(of: keys.value)
        let label = GenericMapper.label(keys.value)
        let rows = points.map { [$0.point.label, unit.prefix + text($0.point.value) + unit.suffix] }
        var made = context.widget(.table(columns: [GenericMapper.label(keys.label), label], rows: rows), title: title)
        made.figure = Figure(
            style: keys.isTime ? .line : .bars, label: label, prefix: unit.prefix, suffix: unit.suffix, points: points.map(\.point)
        )
        return made
    }

    /// One object that says what is counted, how much, and perhaps how it was before.
    static func single(_ object: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let members = object.objectValue, members.count <= 10,
            let label = object.find("label", "metric", "metricName", "name", "title")?.stringValue, label.count <= 60,
            let value = object.find("value", "current", "total", "amount").flatMap(number)
        else { return nil }
        // Anything else that is said about it would be lost in the drawing.
        let known: Set = [
            "label", "metric", "metricname", "name", "title", "value", "current", "total", "amount", "change", "delta", "changepercent",
            "percentchange", "pctchange", "previous", "previousvalue", "unit", "currency", "series", "history", "trend", "points", "id",
            "period", "url", "updatedat", "date",
        ]
        guard members.keys.allSatisfy({ known.contains(JSONValue.normalized($0)) }) else { return nil }

        let written = object.text("currency")?.uppercased() ?? object.text("unit") ?? ""
        let currency = ["BRL": "R$ ", "R$": "R$ ", "USD": "$", "$": "$", "EUR": "€", "€": "€", "GBP": "£", "£": "£"][written.uppercased()]
        let suffix = currency != nil || written.isEmpty ? "" : written == "%" || written.lowercased() == "percent" ? "%" : " " + context.clipped(written, 12)
        let relative = object.find("changePercent", "percentChange", "pctChange").flatMap(number)
        let previous = object.find("previous", "previousValue").flatMap(number)
        let change = relative ?? object.find("change", "delta").flatMap(number) ?? previous.map { value - $0 }
        let points = (object.items("series", "history", "trend", "points") ?? []).prefix(60).enumerated().compactMap { index, point -> Figure.Point? in
            guard let value = number(point) ?? point.find("value", "count", "total", "y").flatMap(number) else { return nil }
            let name = point.find("date", "time", "label", "x")
            return .init(context.when(name) ?? name?.displayText ?? "\(index + 1)", value)
        }
        let figure = Figure(
            style: .number, label: context.clipped([label, object.text("period")].compactMap { $0 }.joined(separator: ", "), 80), value: value,
            change: change == 0 ? nil : change, isRelative: relative != nil, prefix: currency ?? "", suffix: suffix, points: points
        )
        var made = context.widget(
            .fields([.init(label: label, value: figure.prefix + text(value) + suffix)]), title: label, url: GenericMapper.page(object)
        )
        made.figure = figure
        return made
    }

    // MARK: Reading

    /// The one name and the one number that all the items have. Two numbers are a table.
    private static func keys(of items: [JSONValue]) -> (label: String, value: String, isTime: Bool)? {
        guard let first = items[0].objectValue else { return nil }
        let used = first.keys.sorted().filter { key in
            !GenericMapper.isIdentifier(key) && items.contains { $0.objectValue?[key]?.isBlank == false }
        }
        guard used.count == 2, items.allSatisfy({ item in used.allSatisfy { item.objectValue?[$0]?.isBlank == false } }) else { return nil }
        for (label, value) in [(used[0], used[1]), (used[1], used[0])] {
            let isTime = isTime(label, items.compactMap { $0.objectValue?[label] })
            let isName = items.allSatisfy { $0.objectValue?[label]?.stringValue.map { $0.count <= 40 && Double($0) == nil } ?? false }
            guard isTime || isName, !Self.isTime(value, []), items.allSatisfy({ $0.objectValue?[value].flatMap(number) != nil }) else { continue }
            return (label, value, isTime)
        }
        return nil
    }

    private static func isTime(_ key: String, _ values: [JSONValue]) -> Bool {
        let name = JSONValue.normalized(key)
        if ["day", "week", "month", "year", "quarter", "hour", "date", "period", "dia", "semana", "mês", "mes", "ano", "data"].contains(name) { return true }
        let dates = DateReader(timeZone: .gmt)
        return !values.isEmpty && values.allSatisfy { $0.stringValue != nil && dates.read($0) != nil }
    }

    /// Databases often write their numbers as text.
    private static func number(_ value: JSONValue) -> Double? {
        let number = value.stringValue.flatMap { $0.count <= 24 ? Double($0) : nil } ?? value.doubleValue
        return number.flatMap { $0.isFinite && abs($0) < 1e15 ? $0 : nil }
    }

    private static func unit(of key: String) -> (prefix: String, suffix: String) {
        let words = Set(key.replacing(/([a-z0-9])([A-Z])/) { "\($0.1) \($0.2)" }.lowercased().split { !$0.isLetter && $0 != "%" }.map(String.init))
        if !words.isDisjoint(with: ["percent", "percentage", "pct", "%"]) { return ("", "%") }
        if words.contains("brl") { return ("R$ ", "") }
        if words.contains("usd") { return ("$", "") }
        if words.contains("eur") { return ("€", "") }
        if words.contains("ms") { return ("", " ms") }
        return ("", "")
    }

    private static func text(_ value: Double) -> String { JSONValue.double(value).displayText ?? "" }
}
