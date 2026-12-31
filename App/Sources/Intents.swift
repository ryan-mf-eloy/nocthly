import AppIntents
import NocthlyCore
import NocthlyShell

/// The running shell, for the intents, which the system creates on its own.
@MainActor
enum ShellAccess {
    weak static var shell: Shell?

    static func current() throws -> Shell {
        guard let shell else { throw IntentFailure.notReady }
        return shell
    }
}

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    var localizedStringResource: LocalizedStringResource { "O Nocthly ainda está abrindo. Tente de novo." }
}

struct OpenNocthlyIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir o Nocthly"
    static let description = IntentDescription("Abre o painel no notch.")

    @MainActor func perform() async throws -> some IntentResult {
        try ShellAccess.current().open()
        return .result()
    }
}

struct AskNocthlyIntent: AppIntent {
    static let title: LocalizedStringResource = "Perguntar ao Nocthly"
    static let description = IntentDescription("Abre o assistente com a sua pergunta.")

    @Parameter(title: "Pergunta", requestValueDialog: "O que você quer perguntar?")
    var question: String

    static var parameterSummary: some ParameterSummary { Summary("Perguntar \(\.$question) ao Nocthly") }

    @MainActor func perform() async throws -> some IntentResult {
        let shell = try ShellAccess.current()
        shell.services.handoff.ask(AssistantDraft(text: question, sendsNow: true), in: shell.notch)
        return .result()
    }
}

struct NewNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Criar nota no Nocthly"
    static let description = IntentDescription("Cria uma nota com o texto, ou abre uma nota vazia para você escrever.")

    @Parameter(title: "Texto", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String?

    @MainActor func perform() async throws -> some IntentResult {
        let shell = try ShellAccess.current()
        guard let text, !text.isEmpty else {
            shell.newNote()
            return .result()
        }
        try await shell.services.notes.save(Note(body: text))
        return .result()
    }
}

struct TakeScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Capturar a tela com o Nocthly"
    static let description = IntentDescription("Escolha uma área, janela ou tela para capturar.")

    @MainActor func perform() async throws -> some IntentResult {
        try ShellAccess.current().services.system.beginScreenshot()
        return .result()
    }
}

struct RecordScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Gravar a tela com o Nocthly"
    static let description = IntentDescription("Começa a escolher o que gravar, ou encerra a gravação em curso.")

    @MainActor func perform() async throws -> some IntentResult {
        try ShellAccess.current().services.system.beginRecording()
        return .result()
    }
}

struct SystemShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenNocthlyIntent(), phrases: ["Abrir o \(.applicationName)"],
            shortTitle: "Abrir", systemImageName: "face.smiling"
        )
        AppShortcut(
            intent: AskNocthlyIntent(), phrases: ["Perguntar ao \(.applicationName)"],
            shortTitle: "Perguntar", systemImageName: "bubble.left.and.text.bubble.right"
        )
        AppShortcut(
            intent: NewNoteIntent(), phrases: ["Nova nota no \(.applicationName)"],
            shortTitle: "Nova nota", systemImageName: "note.text.badge.plus"
        )
        AppShortcut(
            intent: TakeScreenshotIntent(), phrases: ["Capturar a tela com o \(.applicationName)"],
            shortTitle: "Capturar", systemImageName: "viewfinder"
        )
        AppShortcut(
            intent: RecordScreenIntent(), phrases: ["Gravar a tela com o \(.applicationName)"],
            shortTitle: "Gravar", systemImageName: "record.circle"
        )
    }
}
