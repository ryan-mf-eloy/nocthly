import Foundation
import NocthlyCore
import Observation

/// The words of "erase data". Says how many items go and what stays.
nonisolated enum ErasureText {
    static func title(of scope: DataScope) -> String {
        switch scope {
        case .conversations: L("Conversas", "Conversations")
        case .meetings: L("Reuniões", "Meetings")
        case .notes: L("Notas", "Notes")
        case .clips: L("Copiados", "Clipboard")
        case .personal: L("O que o assistente sabe", "What the assistant knows")
        case .everything: L("Tudo", "Everything")
        }
    }

    static func amount(_ scope: DataScope, _ count: StoredDataCount) -> String {
        let number = count[scope]
        guard number > 0 else { return L("Nada guardado", "Nothing stored") }
        return switch scope {
        case .conversations: conversations(number)
        case .meetings: meetings(number)
        case .notes: notes(number)
        case .clips: clips(number)
        case .personal, .everything: plural(number, L("item", "item"), L("itens", "items"))
        }
    }

    static func question(_ scope: DataScope, _ count: StoredDataCount) -> String {
        switch scope {
        case .everything: L("Apagar tudo?", "Erase everything?")
        case .personal: L("Apagar o que o assistente sabe?", "Erase what the assistant knows?")
        case .conversations, .meetings, .notes, .clips: L("Apagar \(amount(scope, count))?", "Erase \(amount(scope, count))?")
        }
    }

    /// - Parameter isMirrored: the notes are also kept as files in a folder of the person.
    static func consequence(_ scope: DataScope, _ count: StoredDataCount, isMirrored: Bool) -> String {
        var sentences: [String] = []
        switch scope {
        case .conversations:
            sentences.append(L("As mensagens e os arquivos anexados somem do Nocthly. Um programa como o claude pode ter a própria cópia.",
                               "Their messages and attached files go away from Nocthly. A program such as claude may have its own copy."))
        case .meetings:
            sentences.append(L("Transcrições, resumos e imagens somem do app. As notas criadas a partir delas e os arquivos na sua pasta ficam.",
                               "Transcripts, summaries and images go away from the app. Notes made from them and the files in your folder stay."))
        case .notes:
            sentences.append(L("O texto e as imagens somem deste Mac.", "Their text and images go away from this Mac."))
        case .clips:
            sentences.append(L("O histórico some deste Mac, com os itens fixados. O que está copiado agora continua pronto para colar.",
                               "The history goes away from this Mac, pinned items included. What is copied now is still there to paste."))
        case .personal:
            sentences.append(L("Somem do Nocthly: \(list(count.personal)). Seus arquivos e suas preferências ficam.",
                               "This goes away from Nocthly: \(list(count.personal)). Your files and your preferences stay."))
        case .everything:
            sentences.append(L("Somem do Nocthly: \(list(count)).", "This goes away from Nocthly: \(list(count))."))
        }
        if isMirrored, scope == .notes || scope == .everything, count.notes > 0 {
            sentences.append(L("As cópias em Markdown também são apagadas.", "The Markdown copies are erased too."))
        }
        if scope == .everything {
            sentences.append(L("Ficam os ajustes, as chaves de IA e de transcrição, os arquivos de reuniões e capturas na sua pasta e as cópias de programas como o claude.",
                               "Your settings, your AI and transcription keys, the meeting and capture files in your folder and the copies of programs such as claude stay."))
        }
        sentences.append(L("Não dá para desfazer.", "This cannot be undone."))
        return sentences.joined(separator: " ")
    }

    static func confirmation(_ scope: DataScope) -> String {
        scope == .everything ? L("Apagar tudo", "Erase everything") : L("Apagar", "Erase")
    }

    static func done(_ scope: DataScope) -> String {
        switch scope {
        case .conversations: L("Conversas apagadas", "Conversations erased")
        case .meetings: L("Reuniões apagadas", "Meetings erased")
        case .notes: L("Notas apagadas", "Notes erased")
        case .clips: L("Copiados apagados", "Clipboard erased")
        case .personal: L("Conhecimento, jargões e memória apagados", "Knowledge, glossary and memory erased")
        case .everything: L("Tudo apagado", "Everything erased")
        }
    }

    private static func list(_ count: StoredDataCount) -> String {
        let parts = [
            (count.conversations, conversations(count.conversations)),
            (count.meetings, meetings(count.meetings)),
            (count.notes, notes(count.notes)),
            (count.captures, plural(count.captures, L("captura no histórico", "capture in the history"), L("capturas no histórico", "captures in the history"))),
            (count.connections, plural(count.connections, L("conexão", "connection"), L("conexões", "connections"))),
            (count.clips, clips(count.clips)),
            (count.projects, plural(count.projects, L("projeto", "project"), L("projetos", "projects"))),
            (count.knowledge, plural(count.knowledge, L("fonte de conhecimento", "knowledge source"), L("fontes de conhecimento", "knowledge sources"))),
            (count.skills, plural(count.skills, L("skill", "skill"), L("skills", "skills"))),
            (count.terms, plural(count.terms, L("jargão", "glossary term"), L("jargões", "glossary terms"))),
            (count.memories, plural(count.memories, L("memória", "memory"), L("memórias", "memories"))),
        ]
        return parts.filter { $0.0 > 0 }.map(\.1).formatted(.list(type: .and).locale(AppLanguage.current.locale))
    }

    private static func conversations(_ number: Int) -> String {
        plural(number, L("conversa", "conversation"), L("conversas", "conversations"))
    }

    private static func meetings(_ number: Int) -> String {
        plural(number, L("reunião", "meeting"), L("reuniões", "meetings"))
    }

    private static func notes(_ number: Int) -> String {
        plural(number, L("nota", "note"), L("notas", "notes"))
    }

    private static func clips(_ number: Int) -> String {
        plural(number, L("item copiado", "copied item"), L("itens copiados", "copied items"))
    }

    private static func plural(_ number: Int, _ one: String, _ many: String) -> String {
        "\(number.formatted(.number.locale(AppLanguage.current.locale))) \(number == 1 ? one : many)"
    }
}

private nonisolated extension StoredDataCount {
    /// Only what goes with `DataScope.personal`.
    var personal: StoredDataCount { StoredDataCount(terms: terms, memories: memories, knowledge: knowledge, skills: skills) }
}

@Observable
final class ErasureModel {
    /// `nil` until counted.
    private(set) var count: StoredDataCount?
    /// Waiting for the confirmation.
    var asking: DataScope?
    var isAsking: Bool {
        get { asking != nil }
        set { if !newValue { asking = nil } }
    }
    private(set) var erasing: DataScope?
    private(set) var problem: String?
    @ObservationIgnored private let eraser: any DataErasing

    init(eraser: any DataErasing) { self.eraser = eraser }

    func load() async {
        do {
            count = try await eraser.count()
            problem = nil
        } catch {
            problem = L("Não deu para contar os dados guardados.", "Could not count the stored data.")
        }
    }

    /// - Returns: whether it is all gone.
    func erase(_ scope: DataScope) async -> Bool {
        guard erasing == nil else { return false }
        erasing = scope
        defer { erasing = nil }
        do {
            try await eraser.erase(scope)
            await load()
            return true
        } catch {
            await load()
            problem = L("Nem tudo foi apagado: \(error.localizedDescription)", "Not everything was erased: \(error.localizedDescription)")
            return false
        }
    }
}
