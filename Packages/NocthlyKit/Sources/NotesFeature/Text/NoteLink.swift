import Foundation
import NocthlyCore
import NocthlyEditor

/// The inside of `[[Title#Section|label]]`.
nonisolated struct NoteLink: Hashable, Sendable {
    var title: String
    var label: String
    private var full: String

    init(_ text: some StringProtocol) {
        let parts = text.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        full = parts.first?.trimmingCharacters(in: .whitespaces) ?? ""
        // The sign of "C# para iniciantes" is part of the title: a section starts right after it.
        let section = full.firstRange(of: /#(?=\S)/)?.lowerBound ?? full.endIndex
        title = full[..<section].trimmingCharacters(in: .whitespaces)
        if title.isEmpty { title = full }
        let written = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        label = written.isEmpty ? full : written
    }

    /// The note the link points to. Case, accents and Markdown marks do not matter. Between notes with the same title, one
    /// of the project the link is in wins, then the most recently edited.
    func target(in items: [NoteItem], near projectID: UUID? = nil) -> Note? {
        // "Versão 2#beta" may be the whole title of a note.
        for wanted in [full, title] where !wanted.isEmpty {
            let key = Self.key(wanted)
            let same = items.filter { $0.headline.title.map(Self.key) == key }
            func rank(_ item: NoteItem) -> (Int, Date) { (item.note.projectID == projectID ? 1 : 0, item.note.updatedAt) }
            if let match = same.max(by: { rank($0) < rank($1) }) { return match.note }
        }
        return nil
    }

    /// The Markdown of the note a link to nowhere creates.
    var newBody: String { "# \(title)\n\n" }

    /// Titles for the text typed after `[[`: the ones that start with it first, then the ones that contain it.
    @MainActor static func suggestions(for query: String, in items: [NoteItem], now: Date, limit: Int = 8) -> [EditorLinkSuggestion] {
        let query = key(query)
        let titled = items.compactMap { item in item.headline.title.map { (note: item.note, title: $0, key: key($0)) } }
        let recent = titled.sorted { $0.note.updatedAt > $1.note.updatedAt }
        let matches = query.isEmpty
            ? recent
            : recent.filter { $0.key.hasPrefix(query) } + recent.filter { !$0.key.hasPrefix(query) && $0.key.contains(query) }
        return matches.prefix(limit).map {
            EditorLinkSuggestion(id: $0.note.id, title: $0.title, detail: NoteDates.short($0.note.updatedAt, now: now))
        }
    }

    private static func key(_ text: String) -> String {
        PlainLine.withoutMarks(text).trimmingCharacters(in: .whitespaces)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
