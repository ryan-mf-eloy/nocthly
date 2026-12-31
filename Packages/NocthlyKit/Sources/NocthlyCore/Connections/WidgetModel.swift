import Foundation

/// A native rendering of a tool result. The MCP module builds it; the design module draws it.
public struct WidgetModel: Codable, Hashable, Sendable {
    public struct Row: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var subtitle: String?
        public var trailing: String?
        /// SF Symbol name.
        public var symbol: String?
        public var imageURL: URL?
        /// "#RRGGBB"
        public var colorHex: String?
        public var url: URL?
        /// The moment behind `trailing`, when it is known. Written in words that are right on the day they are read.
        public var date: Date?
        /// What kind of thing it is, with what only that kind has. Everything else still says enough without it.
        public var detail: Detail?
        /// What tells it from every other thing of its connection, for services with actions. `id` only does that in here.
        public var thing: String?
        /// What the connection can do to it. Its state may not leave all of them open: see `openActions`.
        public var actions: [WidgetAction]?
        /// Whether `imageURL` may only be loaded after a click.
        public var imageNeedsClick: Bool { imageURL.map(WidgetModel.needsClick) ?? false }

        public init(
            id: String, title: String, subtitle: String? = nil, trailing: String? = nil, symbol: String? = nil,
            imageURL: URL? = nil, colorHex: String? = nil, url: URL? = nil, date: Date? = nil, detail: Detail? = nil,
            thing: String? = nil, actions: [WidgetAction]? = nil
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.trailing = trailing
            self.symbol = symbol
            self.imageURL = imageURL
            self.colorHex = colorHex
            self.url = url
            self.date = date
            self.detail = detail
            self.thing = thing
            self.actions = actions
        }
    }

    public struct Field: Codable, Hashable, Sendable {
        public var label: String
        public var value: String
        public init(label: String, value: String) {
            self.label = label
            self.value = value
        }
    }

    public struct Media: Codable, Hashable, Identifiable, Sendable {
        public enum Kind: String, Codable, Sendable { case image, video, audio }
        public var kind: Kind
        public var url: URL
        public var caption: String?
        /// A still of a video.
        public var posterURL: URL?
        /// In seconds.
        public var duration: Double?
        /// Width divided by height.
        public var aspect: Double?
        /// `nil` for what is ready.
        public var state: State?
        public var id: URL { url }
        /// Whether `url` may only be loaded after a click.
        public var needsClick: Bool { WidgetModel.needsClick(url) }
        public var posterNeedsClick: Bool { posterURL.map(WidgetModel.needsClick) ?? false }

        public enum State: Codable, Hashable, Sendable {
            /// Still being made: `progress` from 0 to 1, when the service tells it. There is nothing at `url` yet.
            case making(progress: Double?)
            case failed
        }

        public init(
            kind: Kind, url: URL, caption: String? = nil, posterURL: URL? = nil, duration: Double? = nil,
            aspect: Double? = nil, state: State? = nil
        ) {
            self.kind = kind
            self.url = url
            self.caption = caption
            self.posterURL = posterURL
            self.duration = duration
            self.aspect = aspect
            self.state = state
        }
    }

    public enum Content: Codable, Hashable, Sendable {
        case list([Row])
        case table(columns: [String], rows: [[String]])
        case fields([Field])
        case document(markdown: String)
        case events([CalendarEvent])
        /// Chat-like items: author, text, time.
        case thread([Row])
        case media([Media])
        /// An MCP App view.
        case app(connectionID: UUID, resourceURI: String, input: JSONValue, result: ToolResult)
    }

    public var title: String
    public var serviceName: String
    /// Catalog id, used for the service's icon and color.
    public var serviceID: String?
    /// The connection it came from, and whose account that is when the service has more than one connected.
    public var connectionID: UUID?
    public var account: String?
    public var content: Content
    public var openURL: URL?
    /// What goes beside the service's name: the channel, the database, the project. Without it, the title does.
    public var place: String?
    /// The one thing that `content` belongs to, e.g. the page, the mail or the issue whose text it is.
    public var about: Row?
    /// The numbers of `content`, for a drawing in its place.
    public var figure: Figure?
    /// Stretches with nothing in them, for `.events`.
    public var freeTimes: [DateInterval]?

    public init(
        title: String, serviceName: String, serviceID: String? = nil, connectionID: UUID? = nil, account: String? = nil, content: Content,
        openURL: URL? = nil, place: String? = nil, about: Row? = nil, figure: Figure? = nil, freeTimes: [DateInterval]? = nil
    ) {
        self.title = title
        self.serviceName = serviceName
        self.serviceID = serviceID
        self.connectionID = connectionID
        self.account = account
        self.content = content
        self.openURL = openURL
        self.place = place
        self.about = about
        self.figure = figure
        self.freeTimes = freeTimes
    }
}

extension WidgetModel {
    /// Where the catalogue's services keep pictures, with everything below each one. Leave out domains on which
    /// anybody can put a server, e.g. googleusercontent.com with the names of Google Cloud's machines.
    private static let imageHosts = [
        "githubusercontent.com", "granola.ai", "higgsfield.ai", "lh3.googleusercontent.com", "linear.app",
        "notion.so", "notion.com", "slack.com", "slack-edge.com",
    ]

    /// The address comes with the result, so whoever wrote it, e.g. in a page or a message, would learn where the
    /// person is and that it was just read. Computed, so it also holds for widgets saved with old conversations.
    static func needsClick(_ url: URL) -> Bool {
        guard ["https", "http"].contains(url.scheme?.lowercased()) else { return false }
        guard let host = url.host()?.lowercased() else { return true }
        return !imageHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
