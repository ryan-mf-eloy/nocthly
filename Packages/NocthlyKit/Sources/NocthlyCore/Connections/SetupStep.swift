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

    /// One way to do it, when the person has to say how much the assistant may do there.
    public struct Choice: Hashable, Sendable {
        public var title: BilingualText
        /// What it allows, in one line.
        public var detail: BilingualText
        public var page: Page

        public init(_ title: BilingualText, detail: BilingualText, page: Page) {
            self.title = title
            self.detail = detail
            self.page = page
        }
    }

    /// What to do, in one sentence.
    public var text: BilingualText
    public var page: Page?
    /// Pages to choose from, in place of `page`. The first one is what most people want.
    public var choices: [Choice]
    /// Things to paste there, such as the name of the app.
    public var copies: [String]

    public init(_ text: BilingualText, page: Page? = nil, choices: [Choice] = [], copies: [String] = []) {
        self.text = text
        self.page = page ?? choices.first?.page
        self.choices = choices
        self.copies = copies
    }
}
