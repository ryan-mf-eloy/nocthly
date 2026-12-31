import Foundation

/// Something the person copied. What it looks like when pasted is in its `ClipPayload`.
public struct Clip: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case text, link, image, files, color
    }

    /// The app it was copied from.
    public struct Source: Codable, Hashable, Sendable {
        public var bundleID: String
        public var name: String
        public init(bundleID: String, name: String) {
            self.bundleID = bundleID
            self.name = name
        }
    }

    public var id: UUID
    public var kind: Kind
    /// What is shown and searched: the text, the address, the paths of the files, one per line, or "#RRGGBB". Empty for
    /// an image.
    public var text: String
    /// Of a link, when the app that copied it said one, or else its site.
    public var title: String?
    public var source: Source?
    public var copiedAt: Date
    public var isPinned: Bool
    /// It has fonts, colours or links that are lost when copied as plain text.
    public var hasFormatting: Bool
    /// Of an image.
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var byteCount: Int

    public init(
        id: UUID = UUID(), kind: Kind, text: String = "", title: String? = nil, source: Source? = nil, copiedAt: Date = Date(),
        isPinned: Bool = false, hasFormatting: Bool = false, pixelWidth: Int? = nil, pixelHeight: Int? = nil, byteCount: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.title = title
        self.source = source
        self.copiedAt = copiedAt
        self.isPinned = isPinned
        self.hasFormatting = hasFormatting
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.byteCount = byteCount
    }

    /// The files it points at. They may be gone by now.
    public var fileURLs: [URL] {
        kind == .files ? text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) } : []
    }
}

/// Everything needed to paste a clip as it was copied, item by item.
public struct ClipPayload: Codable, Hashable, Sendable {
    public struct Representation: Codable, Hashable, Sendable {
        /// Uniform type identifier, e.g. "public.utf8-plain-text".
        public var type: String
        public var data: Data
        public init(type: String, data: Data) {
            self.type = type
            self.data = data
        }
    }

    public struct Item: Codable, Hashable, Sendable {
        /// Richest first.
        public var representations: [Representation]
        public init(representations: [Representation]) { self.representations = representations }
    }

    public var items: [Item]
    public init(items: [Item]) { self.items = items }

    public var byteCount: Int { items.reduce(0) { $0 + $1.representations.reduce(0) { $0 + $1.data.count } } }
}

public protocol ClipsRepository: Sendable {
    /// Pinned first, then the most recently copied.
    /// - Parameters:
    ///   - query: every word has to be in the text, the title or the name of the app. Empty finds all.
    ///   - kind: `nil` for every kind.
    func clips(matching query: String, kind: Clip.Kind?, limit: Int) async throws -> [Clip]
    func clip(id: UUID) async throws -> Clip?
    /// The kinds there is at least one of, for the filter.
    func kinds() async throws -> Set<Clip.Kind>
    /// Copying the same thing again brings the old one to the top, still pinned if it was.
    /// - Returns: what was saved, which has the old id then.
    @discardableResult
    func save(_ clip: Clip, payload: ClipPayload) async throws -> Clip
    func payload(of id: UUID) async throws -> ClipPayload?
    /// The file with an image, to draw it without loading the whole payload. `nil` for other kinds.
    func imageURL(for id: UUID) -> URL?
    func setPinned(_ isPinned: Bool, id: UUID) async throws
    func delete(id: UUID) async throws
    /// Forgets what is too old or beyond the limit. Pinned ones stay.
    func prune(copiedBefore date: Date?, keeping limit: Int) async throws
    func changes() -> AsyncStream<Void>
}

/// Why something that was copied is not in the history. Never says what it was.
public struct ClipRefusal: Hashable, Sendable {
    public enum Reason: String, Codable, CaseIterable, Sendable {
        /// The app that copied it said it is a secret, or only passing by.
        case concealed
        case passwordApp
        /// Copied while a password field had the keyboard.
        case passwordField
        case excludedApp
        case privateKey, token, cardNumber
        /// One long mixed word.
        case looksLikePassword
        /// Copied by an app that emptied the clipboard shortly after, as password managers do. Taken out again.
        case cleared
        case tooLarge
        /// It could not be written, on a full disk for example.
        case notWritten
    }

    public var reason: Reason
    public var date: Date
    /// The app, when it is what gave it away.
    public var appName: String?
    public init(reason: Reason, date: Date = Date(), appName: String? = nil) {
        self.reason = reason
        self.date = date
        self.appName = appName
    }
}

public struct ClipboardStatus: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case off
        case watching
        /// `nil` is until the person says so.
        case paused(until: Date?)
        /// macOS does not let the app read what is copied. The switch is in System Settings.
        case blocked
    }

    public var state: State
    /// The last thing left out since the app opened.
    public var refusal: ClipRefusal?
    public init(state: State = .off, refusal: ClipRefusal? = nil) {
        self.state = state
        self.refusal = refusal
    }
}

/// Notices what is copied and puts things back. Follows `AppSettings.Clipboard` by itself.
public protocol ClipboardService: Sendable {
    /// Current value first, then every change.
    func status() -> AsyncStream<ClipboardStatus>
    func pause(until date: Date?)
    func resume()
    /// Copies a clip again, as it was or only its text, and brings it to the top.
    func copy(_ id: UUID, asPlainText: Bool) async throws
    /// Where macOS keeps the switch that blocks the reading.
    @MainActor func openSettings()
    /// Whether nothing from this app is ever kept, whatever the settings say: it is a password manager.
    func alwaysLeavesOut(_ bundleID: String) -> Bool
}

extension ClipboardService {
    public func alwaysLeavesOut(_ bundleID: String) -> Bool { false }
}
