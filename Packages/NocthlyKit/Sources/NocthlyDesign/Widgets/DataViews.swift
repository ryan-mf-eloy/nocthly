import NocthlyCore
import SwiftUI

// Forms for what has none of its own: rows, a table, names with values.

struct ListItemRow: View {
    let row: WidgetModel.Row
    let format: WidgetFormat

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            ItemMark(row: row)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).nText(.body, NTheme.textPrimary).lineLimit(1)
                if let subtitle = row.subtitle, !subtitle.isEmpty {
                    Text(subtitle).nText(.caption, NTheme.textTertiary).lineLimit(1)
                }
            }
            Spacer(minLength: NTheme.Space.s)
            if let trailing = row.date.map(format.moment) ?? row.trailing {
                Text(trailing).nText(.caption, NTheme.textTertiary).monospacedDigit().lineLimit(1)
            }
        }
    }

    static func spoken(_ row: WidgetModel.Row, _ format: WidgetFormat) -> String {
        [row.title, row.subtitle, row.date.map(format.moment) ?? row.trailing].compactMap(\.self).joined(separator: ", ")
    }
}

/// Picture, symbol or coloured dot at the start of a row, in this order of preference.
private struct ItemMark: View {
    let row: WidgetModel.Row

    var body: some View {
        Group {
            if let url = row.imageURL {
                AsyncRemoteImage(url: url, maximumSide: 26, needsClick: row.imageNeedsClick)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
            } else if let symbol = row.symbol {
                Image(systemName: symbol).font(NTheme.Fonts.symbol(13)).foregroundStyle(tint ?? NTheme.textSecondary).frame(width: 20)
            } else if let tint {
                Circle().fill(tint).frame(width: 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }

    private var tint: Color? { row.colorHex.map { Color.readable(hex: $0, or: NTheme.textSecondary) } }
}

/// Hairlines, digits in columns, numbers at the right. As wide as the answer, or wider and scrolling sideways.
struct TableContent: View {
    let columns: [String]
    let rows: [[String]]
    @State private var isExpanded = false
    private let limit = 6

    var body: some View {
        let isLong = rows.count > limit + 1
        let table = WidgetFormat.table(columns: columns, rows: isLong && !isExpanded ? Array(rows.prefix(limit)) : rows)
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            ViewThatFits(in: .horizontal) {
                grid(table, fills: true)
                NScroll(.horizontal) { grid(table, fills: false) }
            }
            if isLong { MoreButton(rest: rows.count - limit, isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }

    private func grid(_ table: MarkdownTable, fills: Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(table.header.enumerated()), id: \.offset) { column, text in
                    Text(text.plain)
                        .nText(.caption, NTheme.textTertiary)
                        .lineLimit(1)
                        .modifier(Cell(table: table, column: column, fills: fills, height: 26))
                        .gridColumnAlignment(table.alignments[column] == .trailing ? .trailing : .leading)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                NDivider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, text in
                        let isNumber = table.alignments[column] == .trailing
                        Text(MarkdownStyle.attributed(text, column == 0 ? .label : .body))
                            .monospacedDigit()
                            .foregroundStyle(column == 0 || isNumber ? NTheme.textPrimary : NTheme.textSecondary)
                            .lineLimit(2)
                            .modifier(Cell(table: table, column: column, fills: fills, height: 34))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private struct Cell: ViewModifier {
        let table: MarkdownTable
        let column: Int
        let fills: Bool
        let height: CGFloat

        func body(content: Content) -> some View {
            let alignment: Alignment = table.alignments[column] == .trailing ? .trailing : .leading
            FitWidth(maximum: 260) { content.fixedSize(horizontal: false, vertical: true) }
                .padding(.vertical, 6)
                // Text at the edges of the table is in line with the text around it.
                .padding(.leading, column == 0 ? 0 : NTheme.Space.m)
                .padding(.trailing, column == table.header.count - 1 ? 0 : NTheme.Space.m)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: height, alignment: alignment)
        }
    }
}

struct FieldsContent: View {
    let fields: [WidgetModel.Field]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: NTheme.Space.xl, verticalSpacing: 0) {
            ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                GridRow(alignment: .firstTextBaseline) {
                    FitWidth(maximum: 140) {
                        Text(field.label).nText(.caption, NTheme.textTertiary).lineLimit(2)
                    }
                    FieldValue(text: field.value)
                }
                .staggeredAppear(index: index)
            }
        }
        .suppressesSystemMenu()
    }
}

/// Long values are folded to their first lines.
private struct FieldValue: View {
    let text: String
    @State private var isExpanded = false

    var body: some View {
        let isLong = text.count > 220
        VStack(alignment: .leading, spacing: 0) {
            Text(MarkdownStyle.attributed(WidgetFormat.plain(text), .body))
                .monospacedDigit()
                .lineSpacing(2)
                .lineLimit(isLong && !isExpanded ? 2 : nil)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isLong { MoreButton(isExpanded: $isExpanded) }
        }
        .padding(.vertical, 5)
        .nAnimation(.route, value: isExpanded)
    }
}
