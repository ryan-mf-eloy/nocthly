import Foundation
import NocthlyCore
import Observation

/// The AI on one note. What it writes goes straight to its place in the text, where it is easiest to judge, but the
/// note is only saved with it once the person keeps it.
@Observable
final class NoteAssist {
    enum Stage: Equatable {
        case closed
        /// Waiting for the person to choose what to do.
        case asking
        case writing
        /// Written, but the note changed meanwhile, or is not on screen. The person says when it goes in.
        case ready(NoteAIResult)
        /// In the text. The person keeps it or undoes it.
        case applied(NoteAIResult, NoteAIPlacement)
        /// There was nothing to correct.
        case unchanged
        case failed(message: String, needsSettings: Bool)
        /// No AI is set up.
        case unavailable
    }

    private(set) var stage: Stage = .closed
    /// The text written so far.
    private(set) var output = ""
    /// The words of the free request.
    var request = ""
    /// Position in `NoteAIAction.all` reached with the arrows.
    private(set) var highlighted: Int?
    /// The part of the note the request is about, fixed when it is made. `nil` for the whole note.
    private(set) var selection: String?
    private(set) var action: NoteAIAction?

    @ObservationIgnored private weak var document: NoteDocument?
    @ObservationIgnored private let fixedEditor: (any NoteEditing)?
    @ObservationIgnored private let text: any TextGenerating
    @ObservationIgnored private let backends: [any AgentBackend]
    @ObservationIgnored private let instructions: () -> String
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var checking: Task<Void, Never>?

    /// - Parameter editor: replaces the document's own editor in tests.
    init(
        text: any TextGenerating, backends: [any AgentBackend], instructions: @escaping () -> String = { "" },
        editor: (any NoteEditing)? = nil
    ) {
        self.text = text
        self.backends = backends
        self.instructions = instructions
        fixedEditor = editor
    }

    func attach(to document: NoteDocument) { self.document = document }

    var isOpen: Bool { stage != .closed }
    /// Something the person would miss if it were gone when they come back to the note.
    var isUnfinished: Bool {
        switch stage {
        case .writing, .ready, .applied: true
        case .closed, .asking, .unchanged, .failed, .unavailable: false
        }
    }
    /// Only a free request makes sense in an empty note.
    var canUseText: Bool { document?.isBlank == false }

    private var editor: (any NoteEditing)? { fixedEditor ?? document?.controller }
    private var selectedText: String { editor?.selectedText ?? "" }

    // MARK: Asking

    func open() {
        guard !isOpen else { return }
        captureSelection()
        request = ""
        highlighted = nil
        stage = .asking
        editor?.mark(.chosen)
        checking = Task { [backends] in
            for backend in backends where await backend.availability().isReady { return }
            if !Task.isCancelled, stage == .asking { stage = .unavailable }
        }
    }

    func moveHighlight(by step: Int) {
        guard canUseText else { return }
        let count = NoteAIAction.all.count
        highlighted = highlighted.map { ($0 + step + count) % count } ?? (step > 0 ? 0 : count - 1)
    }

    /// Return: the words typed, or the highlighted action when there are none.
    /// - Returns: whether anything was asked.
    @discardableResult
    func submit() -> Bool {
        let words = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            run(.custom(words))
        } else if let highlighted {
            run(NoteAIAction.all[highlighted])
        } else {
            return false
        }
        return true
    }

    func run(_ action: NoteAIAction) {
        // Asking for more is a way of keeping what is there.
        keep()
        if !isOpen { captureSelection() }
        start(action)
    }

    private func start(_ action: NoteAIAction) {
        guard let document else { return }
        stop()
        self.action = action
        output = ""
        let note = document.text
        let prompt: NoteAIPrompt
        do {
            prompt = try NoteAIPrompt(action, note: note, selection: selection, instructions: instructions())
        } catch {
            return fail(Self.message(for: error))
        }
        stage = .writing
        editor?.mark(.working)
        let draft = NoteAIResult(action: action, output: "", note: note, selection: selection)
        task = Task { await write(prompt, for: draft) }
    }

    /// The same request once more, on the text as it was.
    func retry() {
        guard let action else { return }
        let selection = selection
        undo()
        self.selection = selection
        start(action)
    }

    private func write(_ prompt: NoteAIPrompt, for draft: NoteAIResult) async {
        do {
            let stream = text.streamText(system: prompt.system, prompt: prompt.prompt, images: [], purpose: draft.action.purpose)
            for try await partial in stream {
                guard !Task.isCancelled else { return }
                output = partial
            }
            guard !Task.isCancelled else { return }
            finish(draft)
        } catch {
            guard !Task.isCancelled else { return }
            fail(error.localizedDescription, needsSettings: Self.needsSettings(error))
        }
    }

    private func fail(_ message: String, needsSettings: Bool = false) {
        editor?.mark(nil)
        stage = .failed(message: message, needsSettings: needsSettings)
    }

    private func finish(_ draft: NoteAIResult) {
        var result = draft
        result.output = NoteAIResult.cleaned(output, original: draft.selection ?? draft.note)
        guard !result.output.isEmpty else { return fail(L("A IA não escreveu nada.", "The AI wrote nothing.")) }
        output = result.output
        stage = .ready(result)
        settle()
    }

    /// Stops the writing. What is there goes below the text, since it does not stand for all of it.
    func interrupt() {
        guard stage == .writing, let action, let document else { return }
        stop()
        guard output.contains(where: { !$0.isWhitespace }) else {
            // Words that were typed are not lost.
            guard case .custom = action else { return close() }
            stage = .asking
            editor?.mark(.chosen)
            return
        }
        finish(NoteAIResult(action: action, output: "", note: document.text, selection: selection, isPartial: true))
    }

    // MARK: In the text

    /// The note came back to the screen, maybe with something that ended while it was away.
    func resume() {
        switch stage {
        case .writing where selection == nil: editor?.mark(.working)
        case .applied(let result, .replace) where result.selection == nil: editor?.mark(.changed)
        default: settle()
        }
    }

    /// Puts what was written in its place, unless the person has been writing there meanwhile.
    private func settle() {
        guard case .ready(let result) = stage, let document, document.text == result.note else {
            if case .ready = stage { editor?.mark(nil) }
            return
        }
        if document.isBlank {
            // There is no text to compare it with, and undo takes it out again.
            write(result.edit(.insert, in: document.text, selected: ""))
            return finishAnswer()
        }
        guard let editor, editor.isMounted else { return }
        let placement = result.suggestedPlacement(in: document.text, selected: selectedText)
        let edit = result.edit(placement, in: document.text, selected: selectedText)
        if document.propose({ write(edit) }) {
            stage = .applied(result, placement)
            editor.mark(.changed)
        } else {
            editor.mark(nil)
            stage = .unchanged
        }
    }

    private func write(_ edit: NoteAIEdit) {
        guard let editor, editor.isMounted else {
            if case .everything(let markdown) = edit { document?.edit(markdown) }
            return
        }
        switch edit {
        case .selection(let markdown): editor.replaceSelection(with: markdown)
        case .everything(let markdown): editor.replaceAll(with: markdown)
        }
    }

    // MARK: Answering

    func keep() {
        guard case .applied = stage else { return }
        document?.settleProposal(keeps: true)
    }

    /// The text goes back to what it was.
    func undo() {
        guard case .applied = stage, let document, let original = document.original else { return }
        editor?.undo()
        guard document.original != nil else { return }
        // The editor was opened again meanwhile, and has no steps to go back.
        if let editor, editor.isMounted { editor.replaceAll(with: original) }
        document.settleProposal(keeps: false)
    }

    /// Brings the original back and puts what was written below it.
    func keepBoth() {
        guard case .applied(let result, .replace) = stage, let document else { return }
        undo()
        write(result.edit(.insert, in: document.text, selected: ""))
    }

    /// Puts in what had been waiting.
    func accept() {
        guard case .ready(let result) = stage, let document else { return }
        let placement = result.suggestedPlacement(in: document.text, selected: selectedText)
        write(result.edit(placement, in: document.text, selected: selectedText))
        close()
    }

    /// The document was told what the person decided, by a button or by going on writing.
    func proposalSettled() {
        if case .applied = stage { finishAnswer() }
    }

    /// Throws away what is not in the text.
    func close() {
        if case .applied = stage { return undo() }
        finishAnswer()
    }

    private func finishAnswer() {
        stop()
        checking?.cancel()
        checking = nil
        if stage != .closed { editor?.mark(nil) }
        stage = .closed
        output = ""
        selection = nil
    }

    private func stop() {
        task?.cancel()
        task = nil
    }

    private func captureSelection() {
        let selected = selectedText
        selection = selected.contains { !$0.isWhitespace } ? selected : nil
    }

    private static func message(for problem: NoteAIPrompt.Problem) -> String {
        switch problem {
        case .nothingToRead: L("A nota está vazia.", "The note is empty.")
        case .tooLong: L("É longo demais. Selecione uma parte.", "This is too long. Select a part of it.")
        }
    }

    private static func needsSettings(_ error: any Error) -> Bool {
        switch error as? AgentError {
        case .missingKey, .unauthorized, .unavailable: true
        case .rateLimited, .overloaded, .network, .invalidResponse, .processFailed, nil: false
        }
    }
}
