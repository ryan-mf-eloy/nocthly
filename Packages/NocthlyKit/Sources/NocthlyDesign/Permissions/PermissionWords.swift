import NocthlyCore

nonisolated extension PermissionKind {
    /// The name macOS gives it in System Settings.
    public var name: String {
        switch self {
        case .microphone: L("Microfone", "Microphone")
        case .systemAudio: L("Áudio do sistema", "System audio")
        case .screenRecording: L("Gravação de tela", "Screen recording")
        case .calendar: L("Calendário", "Calendar")
        case .reminders: L("Lembretes", "Reminders")
        }
    }

    /// What the person gets from it, in two or three words.
    public var purpose: String {
        switch self {
        case .microphone: L("Sua voz nas reuniões", "Your voice in meetings")
        case .systemAudio: L("A voz dos outros", "Everyone else's voice")
        case .screenRecording: L("Capturas e gravações", "Captures and recordings")
        case .calendar: L("Sua agenda", "Your schedule")
        case .reminders: L("Tarefas das reuniões", "Tasks from meetings")
        }
    }

    public var symbol: String {
        switch self {
        case .microphone: "mic"
        case .systemAudio: "speaker.wave.2"
        case .screenRecording: "viewfinder"
        case .calendar: "calendar"
        case .reminders: "checklist"
        }
    }
}

nonisolated extension PermissionPhase {
    /// The state in words. `nil` when the button says it all.
    public var words: String? {
        switch self {
        case .idle: nil
        case .asking: L("Responda ao aviso do macOS", "Answer the macOS question")
        case .waiting: L("Ligue o Nocthly nos Ajustes", "Turn on Nocthly in Settings")
        case .granted: L("Permitido", "Allowed")
        case .blocked(.denied): L("Bloqueado", "Blocked")
        case .blocked(.needsReopening): L("Permitido. Falta reabrir o Nocthly", "Allowed. Reopen Nocthly to use it")
        }
    }
}
