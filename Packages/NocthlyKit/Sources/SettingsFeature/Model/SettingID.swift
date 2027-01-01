import Foundation
import NocthlyCore

/// Settings that are only shown after a click.
nonisolated enum SettingsFold: Hashable, Sendable {
    case shortcuts, instructions, answers, meetings, recordings, erasure
}

/// Every setting that can be looked for: where it is, what it is called and what people may call it instead.
nonisolated enum SettingID: String, CaseIterable, Hashable, Sendable {
    // Geral
    case mainShortcut, otherShortcuts, opensWithPull, language, dictationLanguage, openAtLogin, screen, opensWithKeyboard, outsideClick
    // Aparência
    case background, translucency, motion
    // Inteligência
    case claude, chatGPT, gemini, onThisMac, assistantModel, meetingModel, otherModels
    // Assistente
    case name, role, tone, answerLength, answerLanguage, instructions, skills, knowledge, glossary, memory
    // Onde guardar
    case place, meetingImages, captureFiles, noteFiles
    // Reuniões
    case transcription, beforeMeetings, calledByName, automaticImages, audio, noticesMeetings, insights, meetingNote, meetingDays
    // Capturas
    case imageFormat, opensEditor, copies, screenshotPointer, quality, systemSound, microphone, frameRate, recordingPointer, captureFolder
    // Notas
    case textSize, notesFolder
    // Copiados
    case clipboardHistory, clipboardPause, clipboardDays, clipboardPreviews, clipboardSecrets, clipboardApps, clipboardErasure
    // Tocando agora
    case player, playerWhenClosed, playerTracks, playerOfficial, playerSource
    // Privacidade
    case hiding, closesInCalls, dataFlow, permissions, allowedTools, export, erasure, updates, licences, introduction

    var section: SettingsSection {
        switch self {
        case .mainShortcut, .otherShortcuts, .opensWithPull, .language, .dictationLanguage, .openAtLogin, .screen, .opensWithKeyboard, .outsideClick: .general
        case .background, .translucency, .motion: .appearance
        case .claude, .chatGPT, .gemini, .onThisMac, .assistantModel, .meetingModel, .otherModels: .ai
        case .name, .role, .tone, .answerLength, .answerLanguage, .instructions, .skills, .knowledge, .glossary, .memory: .assistant
        case .place, .meetingImages, .captureFiles, .noteFiles: .storage
        case .beforeMeetings, .calledByName, .automaticImages, .audio, .noticesMeetings, .insights, .meetingNote, .meetingDays, .transcription: .meetings
        case .imageFormat, .opensEditor, .copies, .screenshotPointer, .quality, .systemSound, .microphone, .frameRate, .recordingPointer,
             .captureFolder: .capture
        case .textSize, .notesFolder: .notes
        case .clipboardHistory, .clipboardPause, .clipboardDays, .clipboardPreviews, .clipboardSecrets, .clipboardApps, .clipboardErasure: .clipboard
        case .player, .playerWhenClosed, .playerTracks, .playerOfficial, .playerSource: .player
        case .hiding, .closesInCalls, .dataFlow, .permissions, .allowedTools, .export, .erasure, .updates, .licences, .introduction: .privacy
        }
    }

    /// What has to be open for it to be seen.
    var fold: SettingsFold? {
        switch self {
        case .otherShortcuts: .shortcuts
        case .otherModels: .answers
        case .instructions: .instructions
        case .noticesMeetings, .insights, .meetingNote, .meetingDays: .meetings
        case .frameRate, .recordingPointer, .screenshotPointer: .recordings
        case .erasure: .erasure
        default: nil
        }
    }

    /// The part of the assistant's section it is in.
    var part: PersonalModel.Part? {
        switch self {
        case .name, .role, .tone, .answerLength, .answerLanguage, .instructions: .preferences
        case .skills: .skills
        case .knowledge: .knowledge
        case .glossary: .glossary
        case .memory: .memory
        default: nil
        }
    }

    /// In the language of the interface.
    var title: String {
        let words = words
        return L(words.portuguese, words.english)
    }

    struct Words {
        var portuguese: String
        var english: String
        /// Other words for the same thing, in both languages.
        var others: String

        init(_ portuguese: String, _ english: String, _ others: String = "") {
            self.portuguese = portuguese
            self.english = english
            self.others = others
        }
    }

    var words: Words {
        switch self {
        case .mainShortcut: Words("Abrir ou fechar", "Open or close", "atalho principal tecla teclado chamar hotkey shortcut keyboard key main")
        case .otherShortcuts: Words("Outros atalhos", "Other shortcuts", "tecla teclado perguntar nota rápida capturar gravar esconder pânico copiados colar música tocando hotkey keyboard ask quick note capture record hide panic clipboard paste music playing")
        case .opensWithPull: Words("Abrir puxando o notch", "Open by pulling the notch", "dois dedos gesto trackpad arrastar deslizar rolar roda mouse baixo two fingers gesture drag swipe scroll wheel down")
        case .language: Words("Idioma", "Language", "língua português inglês tradução portuguese english translation locale")
        case .dictationLanguage: Words("Idioma do ditado", "Dictation language", "língua falar voz microfone arquivo áudio transcrição falado speak spoken voice microphone file audio transcription")
        case .openAtLogin: Words("Abrir ao iniciar sessão", "Open at login", "login ligar iniciar automático startup launch boot start")
        case .screen: Words("Tela", "Screen", "monitor display ponteiro externo pointer external")
        case .opensWithKeyboard: Words("Abrir pronto para digitar", "Open ready to type", "teclado foco escrever cursor keyboard focus write")
        case .outsideClick: Words("Fechar ao clicar fora", "Close when clicking outside", "sumir esconder dismiss hide")
        case .background: Words("Fundo", "Background", "preto gradiente cor tema aparência black gradient colour color theme solid")
        case .translucency: Words("Transparência", "Transparency", "translucidez vidro opacidade desfoque glass opacity blur translucency")
        case .motion: Words("Animações", "Animations", "movimento reduzir transições motion reduce transitions")
        case .claude: Words("Claude", "Claude", "anthropic chave api assinatura conta provedor key subscription account provider")
        case .chatGPT: Words("ChatGPT", "ChatGPT", "openai codex gpt chave api assinatura conta provedor key subscription account provider")
        case .gemini: Words("Gemini", "Gemini", "google antigravity chave api assinatura conta provedor key subscription account provider")
        case .onThisMac: Words("Neste Mac", "On this Mac", "apple intelligence local offline aparelho device")
        case .assistantModel: Words("Assistente", "Assistant", "modelo esforço raciocínio pensar ia inteligência model effort reasoning think ai intelligence")
        case .meetingModel: Words("Reuniões", "Meetings", "modelo esforço resposta resumo ia model effort answer summary ai")
        case .otherModels: Words("Outras tarefas", "Other tasks", "modelo resumo título rápidas model summary titles quick")
        case .name: Words("Como chamam você", "What people call you", "nome apelido name nickname alias")
        case .role: Words("O que você faz", "What you do", "trabalho cargo profissão área sobre mim job role work about me profession")
        case .tone: Words("Tom", "Tone", "estilo jeito voz personalidade direto formal amigável style voice personality friendly")
        case .answerLength: Words("Tamanho das respostas", "Length of the answers", "curta breve longa detalhada short brief long detailed size")
        case .answerLanguage: Words("Idioma das respostas", "Language of the answers", "língua responder português inglês answer english portuguese")
        case .instructions: Words("Instruções", "Instructions", "personalizar tom prompt sistema preferências custom tone system preferences")
        case .skills: Words("Skills", "Skills", "habilidades agentes receitas instruções SKILL.md claude agents abilities recipes instructions")
        case .knowledge: Words("Conhecimento", "Knowledge", "arquivos pastas documentos pdf consultar base contexto files folders documents context look up")
        case .glossary: Words("Jargões", "Glossary", "termos siglas palavras vocabulário dicionário glossário pronúncia terms acronyms words vocabulary dictionary jargon")
        case .memory: Words("Memória", "Memory", "lembrar lembranças esquecer aprender remember memories forget learn")
        case .place: Words("Onde guardar", "Where to save", "pasta nuvem drive dropbox google icloud onedrive box obsidian folder cloud storage location")
        case .meetingImages: Words("Arquivos das reuniões", "Meeting files", "imagens fotos slides telas transcrição images photos screenshots transcript")
        case .captureFiles: Words("Capturas e gravações", "Captures and recordings", "arquivos pasta files folder")
        case .noteFiles: Words("Notas em Markdown", "Notes as Markdown", "md arquivos exportar obsidian files export")
        case .beforeMeetings: Words("Avisar antes da reunião", "Tell me before a meeting", "notificação notificações lembrete lembrar minutos agenda calendário evento notification reminder remind minutes calendar event")
        case .calledByName: Words("Avisar quando chamarem você", "Tell me when my name comes up", "nome alerta resposta name alert answer")
        case .automaticImages: Words("Imagens automáticas", "Automatic images", "fotos captura tela compartilhada slides photos screenshots shared screen")
        case .audio: Words("Guardar o áudio", "Keep the audio", "som gravação voz sound recording voice")
        case .noticesMeetings: Words("Avisar das reuniões", "Meeting notices", "perceber detectar chamada automático repetir silenciar sempre nunca notice detect call repeat mute always never zoom meet teams")
        case .insights: Words("Ideias ao vivo", "Live insights", "sugestões suggestions")
        case .meetingNote: Words("Criar nota com o resumo", "Create a note with the summary", "ata resumo minutes recap")
        case .meetingDays: Words("Apagar reuniões depois de", "Erase meetings after", "dias prazo guardar por tempo limite retenção days keep for limit retention")
        case .transcription: Words("Transcrição", "Transcription", "motor multilíngue vozes nemotron deepgram elevenlabs nuvem chave rápida engine multilingual voices speech cloud key fast")
        case .imageFormat: Words("Formato", "Format", "png jpeg heic imagem image")
        case .opensEditor: Words("Abrir o editor", "Open the editor", "editar anotar edit annotate markup")
        case .copies: Words("Copiar na hora", "Copy right away", "área de transferência clipboard")
        case .screenshotPointer: Words("Ponteiro nas capturas", "Pointer in screenshots", "cursor mouse seta arrow")
        case .quality: Words("Qualidade", "Quality", "vídeo tamanho gravação video size recording")
        case .systemSound: Words("Som do Mac", "Mac audio", "áudio sistema audio system")
        case .microphone: Words("Microfone", "Microphone", "voz som mic voice sound")
        case .frameRate: Words("Quadros por segundo", "Frames per second", "fps vídeo fluidez video smooth")
        case .recordingPointer: Words("Ponteiro nas gravações", "Pointer in recordings", "cursor mouse seta arrow")
        case .captureFolder: Words("Pasta das capturas", "Captures folder", "salvar onde local save where location")
        case .textSize: Words("Tamanho da letra", "Text size", "fonte texto maior font bigger")
        case .notesFolder: Words("Pasta das notas", "Notes folder", "espelho markdown obsidian cofre mirror vault")
        case .clipboardHistory: Words("Guardar o que eu copio", "Keep what I copy", "histórico área de transferência colar ligar desligar clipboard history paste turn on off")
        case .clipboardPause: Words("Pausar", "Pause", "parar copiados suspender hora stop hour hold")
        case .clipboardDays: Words("Apagar depois de", "Erase after", "dias prazo guardar por tempo limite itens days keep for limit items")
        case .clipboardPreviews: Words("Prévia dos links", "Link previews", "site página imagem título internet rede open graph website page picture title network")
        case .clipboardSecrets: Words("O que parece segredo", "What looks like a secret", "senha chave token cartão password key card")
        case .clipboardApps: Words("Apps que ficam de fora", "Apps left out", "excluir ignorar senhas 1password bitwarden aplicativos exclude ignore passwords applications")
        case .clipboardErasure: Words("Apagar o histórico", "Erase the history", "limpar excluir copiados clear delete remove")
        case .player: Words("Mostrar o que está tocando", "Show what is playing", "player música vídeo podcast tocando capa desligar music video song cover turn off")
        case .playerWhenClosed: Words("Mostrar com o notch fechado", "Show with the notch closed", "capa barras música tocando cover bars music playing")
        case .playerTracks: Words("Avisar quando a faixa mudar", "Announce each new track", "música próxima aviso título song next notice title")
        case .playerOfficial: Words("Só caminhos oficiais", "Official methods only", "privado adaptador navegador private adapter browser")
        case .playerSource: Words("De onde vem", "Where it comes from", "apps spotify música permissão automação music permission automation")
        case .hiding: Words("Ocultar o Nocthly", "Hide Nocthly", "invisível compartilhar tela captura testar invisible share screen capture test stealth")
        case .closesInCalls: Words("Fechar quando uma chamada começar", "Close when a call starts", "recolher reunião collapse meeting")
        case .dataFlow: Words("O que sai deste Mac", "What leaves this Mac", "dados local nuvem envia data cloud sends")
        case .permissions: Words("Permissões", "Permissions", "microfone tela calendário acesso microphone screen calendar access")
        case .allowedTools: Words("O que roda sem perguntar", "What runs without asking", "ferramentas aprovação sempre permitir ações tools approval always allow actions")
        case .export: Words("Exportar tudo", "Export everything", "dados levar cópia backup portabilidade lgpd data take copy portability gdpr")
        case .erasure: Words("Apagar dados", "Erase data", "excluir limpar histórico delete clear history remove")
        case .updates: Words("Procurar atualização", "Check for updates", "versão nova version new")
        case .licences: Words("Licenças", "Licenses", "código aberto créditos terceiros open source credits third party licences")
        case .introduction: Words("Rever a apresentação", "See the introduction again", "começo tutorial início start onboarding welcome")
        }
    }
}

/// Finds settings by the start of the words of their names, in either language and with or without accents.
nonisolated enum SettingsSearch {
    static func results(for query: String) -> [SettingID] {
        let wanted = words(in: query)
        guard !wanted.isEmpty else { return [] }
        return SettingID.allCases.enumerated()
            .compactMap { index, id in rank(of: id, for: wanted).map { (id: id, rank: $0, index: index) } }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.id)
    }

    /// The name on the screen comes before the one in the other language, and both before the other words.
    private static func rank(of id: SettingID, for wanted: [String]) -> Int? {
        let own = words(in: id.title), names = words(in: id.words.portuguese + " " + id.words.english)
        if matches(wanted, own) { return own.first.map { $0.hasPrefix(wanted[0]) } == true ? 0 : 1 }
        if matches(wanted, names) { return 2 }
        return matches(wanted, names + words(in: id.words.others) + words(in: id.section.title)) ? 3 : nil
    }

    private static func matches(_ wanted: [String], _ words: [String]) -> Bool {
        wanted.allSatisfy { start in words.contains { $0.hasPrefix(start) } }
    }

    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
