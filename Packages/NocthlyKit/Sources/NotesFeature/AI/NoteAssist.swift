import Foundation
import NocthlyCore
import Observation

/// The AI on one note: from the request to the preview the person accepts or throws away. The note is never touched
/// before that.
@Observable
final class NoteAssist {
    enum Stage: Equatable {
        case closed
        /// Waiting for the person to choose what to do.
        case asking
        case writing
        case ready(NoteAIResult)
        case failed(message: String, needsSettings: Bool)
        /// No AI is set up.
        case unavailable
    }

    private(set) var stage: Stage = .closed
    /// The text written so far.
    private(set) var output = ""
    /// The text of the free request.
    var request = ""
    /// Position in `NoteAIAction.all` reached with the arrows.
    private(set) var highlighted: Int?
    /// The part of the note the request is about, fixed when the box opens. `nil` for the whole note.
    private(set) var selection: String?
    private(set) var action: NoteAIAction?

    @ObservationIgnored private weak var document: NoteDocument?
    @ObservationIgnored private let editor: (any NoteEditing)?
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
        self.editor = editor
    }

    func attach(to document: NoteDocument) { self.document = document }

    var isOpen: Bool { stage != .closed }
    /// Only a free request makes sense in an empty note.
    var canUseText: Bool { document?.isBlank == false }

    // MARK: Asking

    func open() {
        guard !isOpen else { return }
        captureSelection()
        request = ""
        highlighted = nil
        stage = .asking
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
    func submit() {
        let words = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            run(.custom(words))
        } else if let highlighted {
            run(NoteAIAction.all[highlighted])
        }
    }

    func run(_ action: NoteAIAction) {
        guard let document else { return }
        if !isOpen { captureSelection() }
        stop()
        self.action = action
        output = ""
        let note = document.text
        let prompt: NoteAIPrompt
        do {
            prompt = try NoteAIPrompt(action, note: note, selection: selection, instructions: instructions())
        } catch {
            stage = .failed(message: Self.message(for: error), needsSettings: false)
            return
        }
        stage = .writing
        let draft = NoteAIResult(action: action, output: "", note: note, selection: selection)
        task = Task { await write(prompt, for: draft) }
    }

    func retry() {
        if let action { run(action) }
    }

    /// Goes back to choosing, with the words typed before still there.
    func askAgain() {
        stop()
        output = ""
        stage = .asking
    }

    private func write(_ prompt: NoteAIPrompt, for draft: NoteAIResult) async {
        do {
            let stream = text.streamText(system: prompt.system, prompt: prompt.prompt, images: [], purpose: draft.action.purpose)
            for try await partial in stream {
                guard !Task.isCancelled else { return }
                output = partial
            }
            guard !Task.isCancelled else { return }
            finish(draft, isPartial: false)
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(message: error.localizedDescription, needsSettings: Self.needsSettings(error))
        }
    }

    private func finish(_ draft: NoteAIResult, isPartial: Bool) {
        var result = draft
        result.output = NoteAIResult.cleaned(output, original: draft.selection ?? draft.note)
        result.isPartial = isPartial
        guard !result.output.isEmpty else {
            stage = .failed(message: L("A IA não escreveu nada.", "The AI wrote nothing."), needsSettings: false)
            return
        }
        output = result.output
        stage = .ready(result)
    }

    // MARK: Answering

    /// Stops the writing and keeps what is there for the person to use.
    func interrupt() {
        guard stage == .writing, let action, let document else { return }
        stop()
        guard output.contains(where: { !$0.isWhitespace }) else { return askAgain() }
        finish(NoteAIResult(action: action, output: "", note: document.text, selection: selection), isPartial: true)
    }

    var result: NoteAIResult? { if case .ready(let result) = stage { result } else { nil } }

    var canReplace: Bool {
        guard let result, let document else { return false }
        return result.canReplace(in: document.text, selected: selectedText)
    }

    var suggestedPlacement: NoteAIPlacement {
        guard let result, let document else { return .insert }
        return result.suggestedPlacement(in: document.text, selected: selectedText)
    }

    /// Puts the result in the note, in one undo step.
    func accept(_ placement: NoteAIPlacement) {
        guard let result, let document else { return }
        let editor = self.editor ?? document.controller
        switch result.edit(placement, in: document.text, selected: selectedText) {
        case .selection(let markdown): editor.replaceSelection(with: markdown)
        case .everything(let markdown): editor.replaceAll(with: markdown)
        }
        close()
        editor.focus()
    }

    func close() {
        stop()
        checking?.cancel()
        checking = nil
        stage = .closed
        output = ""
        selection = nil
        action = nil
    }

    private func stop() {
        task?.cancel()
        task = nil
    }

    private var selectedText: String { (editor ?? document?.controller)?.selectedText ?? "" }

    private func captureSelection() {
        let selected = selectedText
        selection = selected.contains { !$0.isWhitespace } ? selected : nil
    }

    private static func message(for problem: NoteAIPrompt.Problem) -> String {
        switch problem {
        case .nothingToRead:
            L("A nota está vazia. Escreva algo primeiro ou faça um pedido.", "The note is empty. Write something first, or make a request.")
        case .tooLong:
            L("O texto é longo demais para uma resposta só. Selecione uma parte e tente de novo.",
              "The text is too long for a single answer. Select a part of it and try again.")
        }
    }

    private static func needsSettings(_ error: any Error) -> Bool {
        switch error as? AgentError {
        case .missingKey, .unauthorized, .unavailable: true
        case .rateLimited, .overloaded, .network, .invalidResponse, .processFailed, nil: false
        }
    }
}
