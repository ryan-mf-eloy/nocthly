import Foundation
import NocthlyCore

/// A suggested answer as it is said out loud: without Markdown and without the minutes it cites, which go apart.
nonisolated struct SpokenAnswer: Hashable, Sendable {
    let text: String
    let minutes: [TimeInterval]

    init(_ answer: String) {
        let (spoken, minutes) = MinuteCitations.takingOut(of: answer)
        text = Self.plain(spoken)
        self.minutes = minutes
    }

    /// Drops the Markdown that sits inside a line.
    private static func plain(_ markdown: String) -> String {
        markdown
            .replacing(/!?\[([^\]]*)\]\([^)]*\)/) { $0.output.1 }
            .replacing(/\*\*|__|`|~~/, with: "")
            .replacing(/(^|[\s(])[*_](\S)/) { "\($0.output.1)\($0.output.2)" }
            .replacing(/(\S)[*_]($|[\s).,;:!?])/) { "\($0.output.1)\($0.output.2)" }
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
