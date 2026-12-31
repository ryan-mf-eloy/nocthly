import Foundation

/// How a site presents one of its pages, for a link that was copied.
public struct LinkPreview: Codable, Hashable, Sendable {
    public var title: String?
    public var summary: String?
    public var siteName: String?
    /// A picture that was already downloaded.
    public var imageURL: URL?
    public init(title: String? = nil, summary: String? = nil, siteName: String? = nil, imageURL: URL? = nil) {
        self.title = title
        self.summary = summary
        self.siteName = siteName
        self.imageURL = imageURL
    }

    public var isEmpty: Bool { title == nil && summary == nil && imageURL == nil }
}

/// Where previews are kept: each with its clip, and gone with it.
public protocol LinkPreviewsRepository: Sendable {
    /// Of the clips whose site was already asked. An empty one says that there was nothing to show, so that nobody asks again.
    func previews(of clips: [UUID]) async throws -> [UUID: LinkPreview]
    /// - Parameter picture: what `imageURL` will point at.
    /// - Returns: what was kept, or `nil` when the clip is gone by now.
    func save(_ preview: LinkPreview, picture: Data?, of clip: UUID) async throws -> LinkPreview?
}

/// Asks the site of a copied link how it looks, only when the link is on screen.
public protocol LinkPreviewing: Sendable {
    /// What is known without the network. Nothing while the person has it turned off. An empty one says that nothing will come.
    func saved(for clips: [Clip]) async -> [UUID: LinkPreview]
    /// `nil` when the person turned it off, when the site says nothing, or when the address must not be opened: one with a
    /// code in it, or inside this network. Cancelling the task stops the request.
    func preview(of clip: Clip) async -> LinkPreview?
}
