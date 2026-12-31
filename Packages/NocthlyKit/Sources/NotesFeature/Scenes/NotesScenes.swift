import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum NotesScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("notes-list"),
            scene("notes-folded") { $0.toggleList() },
            // A table has more columns than the list leaves room for.
            scene("notes-wide") { model in
                model.select(NotesSamples.tableID)
                model.makeRoom()
            },
            scene("notes-meeting", route: NotesSamples.meetingNoteID),
            scene("notes-linked") { model in
                model.select(NotesSamples.meetingNoteID)
                model.open(.note(title: NotesSamples.draftTitle))
            },
            scene("notes-search", repository: NotesSamples.Repository(.normal)) { $0.query = "beta" },
            scene("notes-search-nothing", repository: NotesSamples.Repository(.normal)) { $0.query = L("orçamento anual", "yearly budget") },
            scene("notes-new") { $0.create() },
            scene("notes-quick", route: UUID()),
            scene("notes-empty", repository: NotesSamples.Repository(.empty)),
            scene("notes-deleted") { model in
                if let id = model.document?.id { model.delete(id) }
            },
            scene("notes-conflict") { $0.conflictKept() },
            scene("notes-ai-ask") { model in
                model.select(NotesSamples.draftID)
                model.openAssist()
            },
            scene("notes-ai-writing", text: NotesSamples.Writer(NotesSamples.improved, stopsAt: 96)) { model in
                model.select(NotesSamples.draftID)
                model.document?.assist.run(.improve)
            },
            scene("notes-ai-done", text: NotesSamples.Writer(NotesSamples.improved)) { model in
                model.select(NotesSamples.draftID)
                model.document?.assist.run(.improve)
            },
            scene("notes-ai-added", route: NotesSamples.meetingNoteID, text: NotesSamples.Writer(NotesSamples.summary)) {
                $0.document?.assist.run(.summarize)
            },
            scene("notes-ai-failed", text: NotesSamples.Writer("", failure: .rateLimited(retryAfter: 40))) {
                $0.document?.assist.run(.fix)
            },
            scene("notes-ai-missing", backends: []) { $0.openAssist() },
            scene("notes-save-failed", repository: NotesSamples.Repository(.readOnly)) { model in
                guard let document = model.document else { return }
                document.edit(document.text + "\n")
                document.saveNow()
            },
            scene("notes-loading", repository: NotesSamples.Repository(.neverAnswers)),
            scene("notes-error", repository: NotesSamples.Repository(.unreadable)),
        ]
    }

    /// - Parameters:
    ///   - route: the note to show alone; `nil` for the list with the most recent one beside it.
    ///   - prepare: takes the screen to the state of the scene once the notes are there.
    private static func scene(
        _ name: String, route: UUID? = nil, repository: (any NotesRepository)? = nil, text: (any TextGenerating)? = nil,
        backends: [any AgentBackend]? = nil, prepare: @escaping (NotesModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let size = NotchLayout.size(for: .notes(note: route))
        return SnapshotScene(name, size: size) {
            NotesScene(prepare: prepare) {
                var services = AppServices.demo()
                services.notes = repository ?? DemoNotes(NotesSamples.notes)
                if let text { services.text = text }
                if let backends { services.backends = backends }
                let notch = NotchModel()
                notch.send(.open(.notes(note: route)))
                return NotesModel(services: services, notch: notch, now: { DemoData.now })
            }
            .frame(width: size.width, height: size.height)
        }
    }
}

private struct NotesScene: View {
    let prepare: (NotesModel) -> Void
    @State private var model: NotesModel
    @State private var settings: SettingsStore

    init(prepare: @escaping (NotesModel) -> Void, model: () -> NotesModel) {
        self.prepare = prepare
        _model = State(initialValue: model())
        _settings = State(initialValue: Self.settings())
    }

    /// A new store changes the app to the language of its settings, and the renderer has already chosen one.
    private static func settings() -> SettingsStore {
        let language = AppLanguage.current
        let store = SettingsStore(fileURL: nil)
        store.settings.general.language = language
        AppLanguage.current = language
        return store
    }

    var body: some View {
        NotesRootView(model: model, settings: settings)
            .nocthlyEnvironment()
            .onChange(of: model.phase) { _, phase in
                if phase == .ready { prepare(model) }
            }
    }
}
