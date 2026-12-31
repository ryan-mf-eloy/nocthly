import Foundation

/// The steps of undo of one text. It is told of every change, whoever makes it: typing, an input method or a command.
nonisolated struct EditHistory: Sendable {
    private struct Step: Sendable {
        var location: Int
        var old: [UInt16]
        var new: [UInt16]
        var before: Range<Int>
        /// `nil` when it is just the end of the new text.
        var after: Range<Int>?
        var reveals = true

        var range: Range<Int> { location..<location + new.count }

        /// Adds a change next to what the step wrote, as if both had been one.
        mutating func join(_ change: Range<Int>, old: [UInt16], new: [UInt16]) {
            let before = old.prefix(max(location - change.lowerBound, 0))
            let after = old.suffix(max(change.upperBound - range.upperBound, 0))
            let kept = self.new.prefix(max(change.lowerBound - location, 0))
            let rest = self.new.dropFirst(change.upperBound - location)
            self.old = before + self.old + after
            self.new = kept + new + rest
            location = min(location, change.lowerBound)
        }
    }

    struct Move {
        var edit: TextEdit
        /// Whether the caret is where to look.
        var reveals: Bool
    }

    /// Older steps are forgotten.
    static let limit = 1_000

    private var done: [Step] = []
    private var undone: [Step] = []
    /// The last step still takes what is typed next to it.
    private var isOpen = false

    var canUndo: Bool { !done.isEmpty }
    var canRedo: Bool { !undone.isEmpty }

    /// - Parameters:
    ///   - range: what was replaced, before the change.
    ///   - selection: before the change.
    ///   - isComposing: an input method replaces what it wrote itself. That is never a step of its own.
    mutating func record(_ range: Range<Int>, old: [UInt16], new: [UInt16], selection: Range<Int>, isComposing: Bool = false) {
        guard old != new else { return }
        undone = []
        guard isOpen, var step = done.last, step.range.lowerBound <= range.upperBound, step.range.upperBound >= range.lowerBound,
              isComposing || (new.isEmpty ? step.new.isEmpty : old.isEmpty && !step.new.isEmpty) else {
            done.append(Step(location: range.lowerBound, old: old, new: new, before: selection))
            if done.count > Self.limit { done.removeFirst(done.count - Self.limit) }
            isOpen = true
            return
        }
        step.join(range, old: old, new: new)
        done.removeLast()
        // A composition that was given up leaves nothing to undo.
        if step.old == step.new { isOpen = false } else { done.append(step) }
    }

    /// What comes next is a new step.
    mutating func close() { isOpen = false }

    /// Ends the step of a command, which knows where it left the selection.
    mutating func close(after selection: Range<Int>, reveals: Bool) {
        if isOpen, let last = done.indices.last {
            done[last].after = selection
            done[last].reveals = reveals
        }
        isOpen = false
    }

    mutating func undo() -> Move? {
        isOpen = false
        guard let step = done.popLast() else { return nil }
        undone.append(step)
        return Move(edit: TextEdit(step.range, step.old, selection: step.before), reveals: step.reveals)
    }

    mutating func redo() -> Move? {
        isOpen = false
        guard let step = undone.popLast() else { return nil }
        done.append(step)
        let end = step.range.upperBound
        let edit = TextEdit(step.location..<step.location + step.old.count, step.new, selection: step.after ?? end..<end)
        return Move(edit: edit, reveals: step.reveals)
    }
}
