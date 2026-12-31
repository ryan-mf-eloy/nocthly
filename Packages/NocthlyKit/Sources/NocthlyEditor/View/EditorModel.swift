import Foundation
import NocthlyCore
import Observation

/// A list next to the caret.
struct EditorPopup {
    enum Item: Identifiable {
        case slash(SlashEntry)
        case note(EditorLinkSuggestion)
        /// A link to a note that does not exist yet.
        case newNote(String)

        var id: String {
            switch self {
            case .slash(let entry): entry.id
            case .note(let note): note.id.uuidString
            case .newNote: "new"
            }
        }

        var title: String {
            switch self {
            case .slash(let entry): entry.title
            case .note(let note): note.title.isEmpty ? L("Sem título", "Untitled") : note.title
            case .newNote(let title): L("Criar “\(title)”", "Create “\(title)”")
            }
        }

        var symbol: String {
            switch self {
            case .slash(let entry): entry.symbol
            case .note: "note.text"
            case .newNote: "plus"
            }
        }

        var hint: String? {
            switch self {
            case .slash(let entry): entry.hint
            case .note(let note): note.detail.isEmpty ? nil : note.detail
            case .newNote: nil
            }
        }
    }

    enum Kind { case slash, links }

    var kind: Kind
    var items: [Item]
    var highlighted = 0
    /// The `/` or `[[`, from the top left corner of the visible text.
    var anchor: CGRect

    mutating func move(by step: Int) {
        guard !items.isEmpty else { return }
        highlighted = (highlighted + step + items.count) % items.count
    }
}

/// Text that something is happening to.
struct EditorMarking: Equatable {
    var mark: EditorMark
    /// From the top left corner of the visible text. `nil` is all of it.
    var rects: [CGRect]?
}

/// A task that is being ticked. The tick is drawn over the text and then becomes part of it.
struct EditorTick: Equatable {
    var number: Int
    /// From the top left corner of the visible text.
    var frame: CGRect
    /// How far the text was scrolled then.
    var offset: CGFloat
    /// Holds the drawing at one moment, for a snapshot.
    var moment: Double?
}

/// What the views around the text show. The engine writes it.
@Observable
final class EditorModel {
    var popup: EditorPopup?
    /// Selected text that is waiting for something to do with it, from the top left corner of the visible text.
    var selectionFrame: CGRect?
    var marking: EditorMarking?
    var tick: EditorTick?
    var isFinding = false
    var isReplacing = false
    var findQuery = ""
    var replacement = ""
    /// 1 for the first match, 0 without any.
    var matchNumber = 0
    var matchCount = 0
    /// Counts the times the search field was asked for, so that asking again moves the focus back to it.
    var findRequests = 0
    var extent = ScrollExtent()
    @ObservationIgnored weak var engine: EditorEngine?
}
