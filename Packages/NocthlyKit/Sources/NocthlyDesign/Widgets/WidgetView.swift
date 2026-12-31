import NocthlyCore
import SwiftUI

/// A tool result drawn natively: a card with the service, a title and the content in the layout that fits it.
public struct WidgetView: View {
    private let widget: WidgetModel
    private let onOpen: (URL) -> Void
    @Environment(\.widgetAppView) private var appView

    /// - Parameter onOpen: a click on an item, a link or the "open in" button. Only web and mail addresses arrive here.
    public init(widget: WidgetModel, onOpen: @escaping (URL) -> Void) {
        self.widget = widget
        self.onOpen = onOpen
    }

    public var body: some View {
        NCard(tint: ServiceIcon.tint(id: widget.serviceID, name: widget.serviceName).opacity(0.6), padding: NTheme.Space.m) {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                header
                content
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            open(url)
            return .handled
        })
        .tint(NTheme.accentText)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(widget.serviceName): \(widget.title)")
    }

    private var header: some View {
        HStack(spacing: NTheme.Space.m - 2) {
            ServiceIcon(id: widget.serviceID, name: widget.serviceName, size: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(widget.title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary).lineLimit(2)
                Text(widget.serviceName).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let url = widget.openURL, LinkPolicy.allows(url) {
                NIconButton(
                    "arrow.up.right", label: L("Abrir em \(widget.serviceName)", "Open in \(widget.serviceName)"), kind: .surface
                ) { open(url) }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch widget.content {
        case .list(let rows):
            if rows.isEmpty { empty } else {
                ExpandableList(rows, limit: 5, spacing: 0) { row in ListItemRow(row: row, onOpen: open) }
            }
        case .table(let columns, let rows):
            if rows.isEmpty { empty } else { TableContent(columns: columns, rows: rows) }
        case .fields(let fields):
            if fields.isEmpty { empty } else { FieldsContent(fields: fields) }
        case .document(let markdown):
            if markdown.allSatisfy(\.isWhitespace) { empty } else {
                Collapsible(limit: 240) { MarkdownView(markdown, onOpen: open) }
            }
        case .events(let events):
            if events.isEmpty { empty } else { EventsContent(events: events, onOpen: open) }
        case .thread(let rows):
            if rows.isEmpty { empty } else {
                ExpandableList(rows, limit: 6, spacing: NTheme.Space.m) { row in ThreadMessage(row: row, onOpen: open) }
            }
        case .media(let items):
            if items.isEmpty { empty } else { MediaContent(items: items, onOpen: open) }
        case .app:
            if let appView {
                appView(widget)
            } else {
                Text(L("Esta resposta é interativa e só pode ser vista no serviço.",
                       "This answer is interactive and can only be seen in the service."))
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.textSecondary)
            }
        }
    }

    private var empty: some View {
        Text(L("Nada para mostrar.", "Nothing to show.")).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
    }

    /// Addresses come from the service, so anything that is not web or mail is ignored.
    private func open(_ url: URL) {
        if LinkPolicy.allows(url) { onOpen(url) }
    }
}

// MARK: - Showing part of a long content

private struct ExpandButton: View {
    /// Total number of items, when it makes sense.
    var count: Int?
    @Binding var isExpanded: Bool

    var body: some View {
        NButton(title, symbol: isExpanded ? "chevron.up" : "chevron.down", kind: .ghost, size: .small) { isExpanded.toggle() }
    }

    private var title: String {
        if isExpanded { return L("Mostrar menos", "Show less") }
        return count.map { L("Mostrar todos (\($0))", "Show all (\($0))") } ?? L("Mostrar tudo", "Show all")
    }
}

/// The first items of a list, and a button for the rest.
private struct ExpandableList<Item, Row: View>: View {
    private let items: [Item]
    private let limit: Int
    private let spacing: CGFloat
    private let row: (Item) -> Row
    @State private var isExpanded = false

    init(_ items: [Item], limit: Int, spacing: CGFloat, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.limit = limit
        self.spacing = spacing
        self.row = row
    }

    var body: some View {
        let visible = isExpanded ? items : Array(items.prefix(limit))
        VStack(alignment: .leading, spacing: spacing) {
            // By position: ids come from the service and may repeat.
            ForEach(Array(visible.enumerated()), id: \.offset) { _, item in row(item) }
            if items.count > limit { ExpandButton(count: items.count, isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

/// Cuts tall content, fading its last lines, and offers the rest.
private struct Collapsible<Content: View>: View {
    private let limit: CGFloat
    private let content: Content
    @State private var height: CGFloat = 0
    @State private var isExpanded = false

    init(limit: CGFloat, @ViewBuilder content: () -> Content) {
        self.limit = limit
        self.content = content()
    }

    var body: some View {
        // A few points over the limit are not worth a button.
        let isLong = height > limit + 40
        let isCut = isLong && !isExpanded
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            ClampedHeight(limit: isExpanded ? nil : isLong || height == 0 ? limit : nil) {
                content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: isCut ? 0.75 : 1), .init(color: isCut ? .clear : .black, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            if isLong { ExpandButton(isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

// MARK: - Contents

private struct ListItemRow: View {
    let row: WidgetModel.Row
    let onOpen: (URL) -> Void

    var body: some View {
        NRow(row.title, subtitle: row.subtitle, action: action) {
            ItemMark(row: row)
        } trailing: {
            trailing
        }
        .padding(.horizontal, -6)
    }

    private var trailing: some View {
        HStack(spacing: 6) {
            if let text = row.trailing { Text(text).lineLimit(1) }
            if link != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(NTheme.textTertiary)
            }
        }
    }

    private var action: (@MainActor () -> Void)? {
        guard let link else { return nil }
        return { onOpen(link) }
    }

    private var link: URL? { row.url.flatMap { LinkPolicy.allows($0) ? $0 : nil } }
}

/// Picture, symbol or coloured dot at the start of a row, in this order of preference.
private struct ItemMark: View {
    let row: WidgetModel.Row

    var body: some View {
        if let url = row.imageURL {
            AsyncRemoteImage(url: url, maximumSide: 28, needsClick: row.imageNeedsClick)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
                .accessibilityHidden(true)
        } else if let symbol = row.symbol {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? NTheme.textSecondary)
                .frame(width: 20)
                .accessibilityHidden(true)
        } else if let tint {
            Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
        }
    }

    private var tint: Color? {
        row.colorHex.map { Color.readable(hex: $0, or: NTheme.textSecondary) }
    }
}

private struct TableContent: View {
    let columns: [String]
    let rows: [[String]]
    @State private var isExpanded = false
    private let limit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            DataTable(table: WidgetFormat.table(columns: columns, rows: isExpanded ? rows : Array(rows.prefix(limit))))
            if rows.count > limit { ExpandButton(count: rows.count, isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

private struct FieldsContent: View {
    let fields: [WidgetModel.Field]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: NTheme.Space.l, verticalSpacing: NTheme.Space.s) {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                GridRow {
                    FitWidth(maximum: 130) {
                        Text(field.label).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                    }
                    .padding(.top, 2)
                    Text(MarkdownStyle.attributed(WidgetFormat.plain(field.value), font: NTheme.Fonts.body))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .suppressesSystemMenu()
    }
}

private struct EventsContent: View {
    let events: [CalendarEvent]
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            ForEach(format.days(events)) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Text(day.title)
                        .font(NTheme.Fonts.captionStrong)
                        .foregroundStyle(NTheme.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(day.events.enumerated()), id: \.offset) { _, event in
                        EventBlock(event: event, format: format, onOpen: onOpen)
                    }
                }
            }
        }
    }
}

private struct EventBlock: View {
    let event: CalendarEvent
    let format: WidgetFormat
    let onOpen: (URL) -> Void

    var body: some View {
        let tint = Color.readable(hex: event.colorHex, or: NTheme.accent)
        HStack(spacing: NTheme.Space.m) {
            Capsule().fill(tint).frame(width: 3).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary).lineLimit(1)
                Text(format.time(of: event)).font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(tint)
                if !details.isEmpty {
                    Text(details).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let url = event.joinURL, LinkPolicy.allows(url) {
                NButton(L("Entrar", "Join"), symbol: "video.fill", kind: format.isJoinable(event) ? .primary : .secondary, size: .small) {
                    onOpen(url)
                }
                .accessibilityHint(event.title)
            }
        }
        .padding(NTheme.Space.s)
        .fixedSize(horizontal: false, vertical: true)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
    }

    private var details: String {
        [event.calendarName, WidgetFormat.people(event.attendees)].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct ThreadMessage: View {
    let row: WidgetModel.Row
    let onOpen: (URL) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.m - 2) {
            avatar.frame(width: 26, height: 26).clipShape(Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.title).font(NTheme.Fonts.headline).lineLimit(1)
                    if let time = row.trailing {
                        Text(time).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                    }
                }
                if let text = row.subtitle, !text.isEmpty {
                    Text(MarkdownStyle.attributed(WidgetFormat.plain(text), font: NTheme.Fonts.body))
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .suppressesSystemMenu()
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let url = row.url, LinkPolicy.allows(url) {
                NIconButton("arrow.up.right", label: L("Abrir mensagem", "Open message")) { onOpen(url) }
            }
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let url = row.imageURL {
            AsyncRemoteImage(url: url, maximumSide: 26, needsClick: row.imageNeedsClick) { _ in initials }
        } else {
            initials
        }
    }

    private var initials: some View {
        let color = row.colorHex.flatMap(NColorValue.init(hex:)) ?? ServiceStyle.color(for: row.title)
        return color.color.overlay {
            Text(WidgetFormat.initials(of: row.title)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
        }
    }
}

private struct MediaContent: View {
    let items: [WidgetModel.Media]
    let onOpen: (URL) -> Void
    @State private var isExpanded = false
    private let limit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if items.count == 1 {
                MediaTile(item: items[0], height: 220, onOpen: onOpen)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: NTheme.Space.s)], spacing: NTheme.Space.s) {
                    ForEach(Array((isExpanded ? items : Array(items.prefix(limit))).enumerated()), id: \.offset) { _, item in
                        MediaTile(item: item, height: 100, onOpen: onOpen)
                    }
                }
            }
            if items.count > limit { ExpandButton(count: items.count, isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

private struct MediaTile: View {
    let item: WidgetModel.Media
    let height: CGFloat
    let onOpen: (URL) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
        StatefulButton { onOpen(item.url) } label: {
            VStack(alignment: .leading, spacing: 5) {
                preview
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(shape)
                if let caption = item.caption, !caption.isEmpty {
                    Text(caption).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                }
            }
        } surface: { label, state in
            label
                .contentShape(Rectangle())
                .brightness(state.isHovered ? 0.06 : 0)
                .opacity(state.isPressed ? 0.75 : 1)
                .focusRing(state.isFocused, in: shape)
                .animation(NMotion.hover, value: state)
        }
        .accessibilityLabel([kindName, item.caption].compactMap(\.self).joined(separator: ": "))
        .accessibilityHint(L("Abre no navegador", "Opens in the browser"))
    }

    @ViewBuilder
    private var preview: some View {
        switch item.kind {
        case .image:
            // Over a clear view, so a filled image cannot push the tile wider.
            Color.clear.overlay { AsyncRemoteImage(url: item.url, maximumSide: height * 2, needsClick: item.needsClick) }
        case .video, .audio:
            NTheme.surfaceActive.overlay {
                Image(systemName: item.kind == .video ? "play.fill" : "waveform")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(NTheme.surfaceActive, in: Circle())
            }
        }
    }

    private var kindName: String {
        switch item.kind {
        case .image: L("Imagem", "Image")
        case .video: L("Vídeo", "Video")
        case .audio: L("Áudio", "Audio")
        }
    }
}

private nonisolated struct WidgetAppViewKey: EnvironmentKey {
    static let defaultValue: (@MainActor (WidgetModel) -> AnyView)? = nil
}

extension EnvironmentValues {
    /// Draws `.app` widgets, which need a web view. The app sets it once for every screen.
    public nonisolated var widgetAppView: (@MainActor (WidgetModel) -> AnyView)? {
        get { self[WidgetAppViewKey.self] }
        set { self[WidgetAppViewKey.self] = newValue }
    }
}

private nonisolated struct FixedNowKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

nonisolated extension EnvironmentValues {
    /// A pretend current time, so snapshots do not change from day to day.
    var nFixedNow: Date? {
        get { self[FixedNowKey.self] }
        set { self[FixedNowKey.self] = newValue }
    }
}
