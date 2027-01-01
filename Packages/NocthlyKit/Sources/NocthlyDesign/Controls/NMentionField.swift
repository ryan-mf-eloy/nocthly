import NocthlyCore
import Observation
import SwiftUI

/// The mentions of a field: what is being looked for after an "@", and how what was found gets into the text. Give the same one to an
/// `NTextArea` and to whoever lists what there is.
@Observable
public final class NMentionField {
    /// What is written after the "@" the caret is at. `nil` while nobody looks for anything.
    public var query: String?
    /// Puts a mention where the "@" is. Set by the field while it is on screen.
    @ObservationIgnored var insertion: ((_ mention: String) -> Void)?
    @ObservationIgnored var beginning: (() -> Void)?
    @ObservationIgnored var dismissal: (() -> Void)?

    public init() {}

    /// - Returns: false when no field is there to take it.
    @discardableResult public func insert(_ mention: String) -> Bool {
        query = nil
        guard let insertion else { return false }
        insertion(mention)
        return true
    }

    /// Writes an "@" at the caret.
    public func begin() { beginning?() }

    /// Leaves what is written as plain text.
    public func dismiss() {
        query = nil
        dismissal?()
    }
}

/// A mention as a field draws it: one piece, with the mark of what it is.
public nonisolated struct NMention: Hashable, Sendable {
    /// With the "@", as it is in the text.
    public var text: String
    public var iconID: String?
    public var name: String

    public init(_ text: String, iconID: String?, name: String) {
        self.text = text
        self.iconID = iconID
        self.name = name
    }
}

nonisolated enum MentionMath {
    /// Where the caret goes when it would stop inside of a mention.
    static func caret(_ place: Int, from old: Int, around mentions: [NSRange]) -> Int {
        guard let inside = mentions.first(where: { $0.location < place && place < $0.upperBound }) else { return place }
        return place > old ? inside.upperBound : inside.location
    }

    /// A selection takes whole mentions.
    static func selection(_ range: NSRange, around mentions: [NSRange]) -> NSRange {
        mentions.filter { NSIntersectionRange($0, range).length > 0 }.reduce(range) { NSUnionRange($0, $1) }
    }

    /// What goes when a key deletes `range`.
    /// - Returns: `nil` when no mention would be left in half.
    static func deletion(_ range: NSRange, around mentions: [NSRange]) -> NSRange? {
        let whole = selection(range, around: mentions)
        return whole == range ? nil : whole
    }
}

/// What a message points to, in a text or by itself: its mark and its name.
public struct NMentionPill: View {
    private let reference: MessageReference
    private let action: (@MainActor () -> Void)?

    public init(_ reference: MessageReference, action: (@MainActor () -> Void)? = nil) {
        self.reference = reference
        self.action = action
    }

    public var body: some View {
        StatefulButton(action: { action?() }) {
            HStack(spacing: 4) {
                ServiceIcon(id: reference.iconID, name: reference.name, size: 13).accessibilityHidden(true)
                Text(reference.name).nText(.body, NTheme.textPrimary).lineLimit(1)
            }
            .padding(.leading, 5)
            .padding(.trailing, 7)
            .padding(.vertical, 1)
        } surface: { label, state in
            label
                .background(NTheme.textPrimary.opacity(state.isHovered ? 0.22 : 0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .disabled(action == nil)
        .nTooltip(reference.summary)
        .accessibilityLabel(reference.name)
        .accessibilityHint(reference.summary)
    }
}

extension MessageReference {
    /// For `ServiceIcon`.
    public nonisolated var iconID: String? {
        switch kind {
        case .note: "notes"
        case .meeting: "meetings"
        case .event: "calendar"
        case .project: "projects"
        case .skill: "skills"
        case .connection: serviceID
        }
    }

    public nonisolated var kindName: String {
        switch kind {
        case .note: L("Nota", "Note")
        case .meeting: L("Reunião", "Meeting")
        case .event: L("Evento", "Event")
        case .project: L("Projeto", "Project")
        case .skill: L("Skill", "Skill")
        case .connection: L("Conexão", "Connection")
        }
    }

    /// "Reunião · 12 mar".
    public nonisolated var summary: String { [kindName, detail].filter { !$0.isEmpty }.joined(separator: " · ") }
}
