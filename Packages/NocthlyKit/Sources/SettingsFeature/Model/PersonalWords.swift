import Foundation
import NocthlyCore

/// The words of what the assistant knows and of how it answers.
nonisolated enum PersonalWords {
    static func title(of part: PersonalModel.Part) -> String {
        switch part {
        case .preferences: L("Preferências", "Preferences")
        case .knowledge: SettingID.knowledge.title
        case .glossary: SettingID.glossary.title
        case .memory: SettingID.memory.title
        }
    }

    // MARK: Preferences

    static func name(of tone: AppSettings.Assistant.Tone) -> String {
        switch tone {
        case .natural: L("Natural", "Natural")
        case .direct: L("Direto", "Direct")
        case .formal: L("Formal", "Formal")
        case .friendly: L("Amigável", "Friendly")
        }
    }

    static let lengths: [AppSettings.Assistant.Length] = [.short, .balanced, .detailed]

    static func name(of length: AppSettings.Assistant.Length) -> String {
        switch length {
        case .short: L("Curta", "Short")
        case .balanced: L("Média", "Medium")
        case .detailed: L("Detalhada", "Detailed")
        }
    }

    static var question: String { L("O que falta para quinta?", "What is left for Thursday?") }

    /// How an answer to `question` sounds. Written by hand: nothing is asked to a model.
    static func example(_ tone: AppSettings.Assistant.Tone, _ length: AppSettings.Assistant.Length) -> String {
        switch (tone, length) {
        case (.natural, .short): L("Falta gravar o vídeo e publicar as notas da versão.", "The video still has to be recorded and the release notes published.")
        case (.natural, .balanced): L(
            "Está quase tudo pronto. Falta gravar o vídeo e publicar as notas da versão. Os textos a Marina já revisou.",
            "Almost everything is ready. The video still has to be recorded and the release notes published. Marina has already reviewed the texts."
        )
        case (.natural, .detailed): L(
            "Está quase tudo pronto: o escopo fechou e a Marina revisou os textos. Falta gravar o vídeo, que depende do roteiro, e publicar as notas da versão. Se o vídeo sair hoje, quinta fica tranquila.",
            "Almost everything is ready: the scope is closed and Marina reviewed the texts. The video still has to be recorded, which depends on the script, and the release notes published. If the video is done today, Thursday looks fine."
        )
        case (.direct, .short): L("Vídeo e notas da versão.", "Video and release notes.")
        case (.direct, .balanced): L(
            "Duas coisas: gravar o vídeo e publicar as notas da versão. O resto está pronto.",
            "Two things: record the video and publish the release notes. The rest is done."
        )
        case (.direct, .detailed): L(
            "Duas coisas. Vídeo: depende do roteiro, grave hoje. Notas da versão: publique depois do vídeo. Escopo e textos estão prontos.",
            "Two things. Video: it depends on the script, record it today. Release notes: publish them after the video. Scope and texts are done."
        )
        case (.formal, .short): L("Restam a gravação do vídeo e a publicação das notas da versão.", "The recording of the video and the publication of the release notes remain.")
        case (.formal, .balanced): L(
            "Restam dois itens: a gravação do vídeo e a publicação das notas da versão. Os textos já foram revisados.",
            "Two items remain: the recording of the video and the publication of the release notes. The texts have been reviewed."
        )
        case (.formal, .detailed): L(
            "Restam dois itens. A gravação do vídeo depende do roteiro, previsto para hoje. A publicação das notas da versão vem em seguida. O escopo foi concluído e os textos foram revisados pela Marina.",
            "Two items remain. The recording of the video depends on the script, which is expected today. The publication of the release notes follows. The scope is complete and the texts have been reviewed by Marina."
        )
        case (.friendly, .short): L("Só o vídeo e as notas da versão. Falta pouco!", "Just the video and the release notes. You are almost there!")
        case (.friendly, .balanced): L(
            "Falta pouco! É só gravar o vídeo e publicar as notas da versão. Os textos a Marina já revisou.",
            "You are almost there! Just record the video and publish the release notes. Marina has already reviewed the texts."
        )
        case (.friendly, .detailed): L(
            "Falta pouco! O escopo fechou e a Marina já revisou os textos. Agora é gravar o vídeo, assim que o roteiro chegar, e depois publicar as notas da versão. Se quiser, eu começo um rascunho delas.",
            "You are almost there! The scope is closed and Marina has already reviewed the texts. Now record the video, as soon as the script arrives, and then publish the release notes. If you like, I can start a draft of them."
        )
        }
    }

    /// The languages an answer can be fixed to.
    static func languages(current: String?) -> [(code: String?, name: String)] {
        var codes = MeetingLanguages.identifiers
        if let current, !codes.contains(current) { codes.append(current) }
        return [(nil, L("O da pergunta", "Same as the question"))] + codes.map { ($0, MeetingLanguages.name(of: $0)) }
    }

    // MARK: Memory

    static let choices: [AppSettings.Assistant.Memory] = [.asks, .automatic, .off]

    static func name(of choice: AppSettings.Assistant.Memory) -> String {
        switch choice {
        case .asks: L("Pergunta antes", "Asks first")
        case .automatic: L("Sozinho", "By itself")
        case .off: L("Desligada", "Off")
        }
    }

    static func consequence(of choice: AppSettings.Assistant.Memory) -> String {
        switch choice {
        case .asks: L("Você lê cada uma antes de guardar", "You read each one before it is kept")
        case .automatic: L("Guarda o que você conta. O que vem de fora ou é íntimo, pergunta.", "Keeps what you tell it. What comes from outside or is private, it asks.")
        case .off: L("Não guarda nem usa as que já existem", "Keeps nothing and does not use what is here")
        }
    }

    // MARK: Knowledge

    static func symbol(of kind: KnowledgeSource.Kind) -> String {
        switch kind {
        case .file: "doc.text"
        case .folder: "folder"
        case .text: "text.alignleft"
        }
    }

    /// What it is and how it is going, in a few words.
    static func status(of source: KnowledgeSource) -> String {
        switch source.state {
        case .waiting: return L("Na fila", "Waiting")
        case .reading(let done, let total):
            return total > 1 ? L("Lendo \(number(done)) de \(number(total))", "Reading \(number(done)) of \(number(total))") : L("Lendo", "Reading")
        case .failed(let problem): return problem.localizedDescription
        case .ready: break
        }
        switch source.kind {
        case .text: return L("Texto", "Text")
        case .file:
            let kind = source.url?.pathExtension.uppercased() ?? ""
            return kind.isEmpty ? L("Arquivo", "File") : kind
        case .folder:
            let files = source.fileCount == 1 ? L("1 arquivo", "1 file") : L("\(number(source.fileCount)) arquivos", "\(number(source.fileCount)) files")
            guard source.skippedCount > 0 else { return files }
            return files + " · " + L("\(number(source.skippedCount)) de fora", "\(number(source.skippedCount)) left out")
        }
    }

    /// Whether the way out is to point at the place again. Reading it again would find the same.
    static func isElsewhere(_ source: KnowledgeSource) -> Bool {
        switch source.state {
        case .failed(.missing), .failed(.notAllowed): true
        default: false
        }
    }

    private static func number(_ number: Int) -> String { number.formatted(.number.locale(AppLanguage.current.locale)) }
}
