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

        public init(
            id: String, title: String, subtitle: String? = nil, trailing: String? = nil, symbol: String? = nil,
            imageURL: URL? = nil, colorHex: String? = nil, url: URL? = nil
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.trailing = trailing
            self.symbol = symbol
            self.imageURL = imageURL
            self.colorHex = colorHex
            self.url = url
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
        public var id: URL { url }
        public init(kind: Kind, url: URL, caption: String? = nil) {
            self.kind = kind
            self.url = url
            self.caption = caption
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
    public var content: Content
    public var openURL: URL?

    public init(title: String, serviceName: String, serviceID: String? = nil, content: Content, openURL: URL? = nil) {
        self.title = title
        self.serviceName = serviceName
        self.serviceID = serviceID
        self.content = content
        self.openURL = openURL
    }
}
