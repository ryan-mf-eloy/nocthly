import Foundation

/// One thing to do at a service before it can be connected. Each step is a page of the guide, and the last one is
/// where the values are pasted.
public struct SetupStep: Hashable, Sendable {
    /// Where it is done, as filled in as the service allows.
    public struct Page: Hashable, Sendable {
        /// What the button says, e.g. "Abrir o Slack".
        public var title: BilingualText
        public var url: URL

        public init(_ title: BilingualText, url: URL) {
            self.title = title
            self.url = url
        }
    }

    /// What to do, in one sentence.
    public var text: BilingualText
    public var page: Page?
    /// Things to paste there, such as the name of the app.
    public var copies: [String]

    public init(_ text: BilingualText, page: Page? = nil, copies: [String] = []) {
        self.text = text
        self.page = page
        self.copies = copies
    }
}
