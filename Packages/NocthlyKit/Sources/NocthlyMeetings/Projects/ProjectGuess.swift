import Foundation
import NocthlyCore

/// The project of a new meeting, told by the ones before it.
enum ProjectGuess {
    struct Clue {
        var title: String
        var eventID: String?
        var attendees: [String]
    }

    /// - Parameter past: most recent first.
    /// - Returns: `nil` when nothing says, or when the last meeting of the same kind had no project.
    static func project(for clue: Clue, past: [Meeting]) -> UUID? {
        if let series = clue.eventID.map(series),
           let last = past.first(where: { $0.calendarEventID.map(Self.series) == series }) { return last.projectID }

        if let title = distinctive(clue.title) {
            let projects = past.lazy.filter { distinctive($0.title) == title }.prefix(5).map(\.projectID)
            // A name that is used in more than one project, such as "Weekly", says nothing. The people may.
            if let first = projects.first, projects.allSatisfy({ $0 == first }) { return first }
        }

        let people = people(clue.attendees)
        guard people.count > 1 else { return nil }
        let projects = past.lazy.filter { Self.people($0.attendees) == people }.prefix(5).map(\.projectID)
        guard projects.count > 1, let first = projects.first, projects.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    /// Every occurrence of an event has the same identifier, followed by its time.
    private static func series(_ eventID: String) -> Substring {
        eventID.lastIndex(of: "@").map { eventID[..<$0] } ?? eventID[...]
    }

    /// The words of a title without dates and numbers. `nil` for one that any meeting could have.
    static func distinctive(_ title: String) -> [String]? {
        let words = SpeechText.words(in: title).map(\.folded).filter { !$0.contains(where: \.isNumber) }
        return words.allSatisfy(common.contains) ? nil : words
    }

    private static func people(_ names: [String]) -> Set<String> {
        Set(names.map { SpeechText.words(in: $0).map(\.folded).joined(separator: " ") }.filter { !$0.isEmpty })
    }

    private static let common: Set<String> = [
        "reuniao", "meeting", "call", "chamada", "ligacao", "video", "videochamada", "conference", "conferencia", "sem", "titulo", "untitled",
        "zoom", "google", "meet", "microsoft", "teams", "slack", "huddle", "webex", "cisco", "facetime", "whatsapp", "discord",
        "de", "da", "do", "com", "e", "em", "na", "no", "with", "and", "of", "the", "in", "on", "a", "o",
        "jan", "fev", "feb", "mar", "abr", "apr", "mai", "may", "jun", "jul", "ago", "aug", "set", "sep", "out", "oct", "nov", "dez", "dec",
    ]
}
