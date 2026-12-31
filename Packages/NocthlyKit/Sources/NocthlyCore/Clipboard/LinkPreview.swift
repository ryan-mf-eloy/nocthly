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
}

/// Asks the site of a copied link how it looks, only when the link is on screen.
public protocol LinkPreviewing: Sendable {
    /// What is known without the network.
    func saved(for clip: Clip) async -> LinkPreview?
    /// `nil` when the person turned it off, when the site says nothing, or when the address must not be opened: one with a
    /// code in it, or inside this network. Cancelling the task stops the request.
    func preview(of clip: Clip) async -> LinkPreview?
}
