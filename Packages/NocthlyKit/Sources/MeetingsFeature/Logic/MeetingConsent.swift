import Foundation
import NocthlyCore

/// What the person asked to assist, before anything is heard.
public nonisolated struct MeetingStartRequest: Hashable, Sendable {
    public var call: DetectedMeeting?
    public var event: CalendarEvent?

    /// - Parameters:
    ///   - call: the call the detector noticed. `nil` listens to all system audio.
    ///   - event: the calendar event it belongs to, when known.
    public init(call: DetectedMeeting? = nil, event: CalendarEvent? = nil) {
        self.call = call
        self.event = event
    }

    var title: String {
        for title in [event?.title, call?.title] {
            let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty { return title }
        }
        guard let app = call?.appName, !app.isEmpty else { return L("Nova reunião", "New meeting") }
        return L("Reunião no \(app)", "\(app) meeting")
    }
}

/// Proof that the person said the participants were told. Only the form below makes one, and only a start with one
/// reaches the microphone. It is never stored: the next meeting asks again.
nonisolated struct ParticipantsTold: Hashable, Sendable {
    let request: MeetingStartRequest
    fileprivate init(request: MeetingStartRequest) { self.request = request }
}

nonisolated struct ConsentForm: Hashable, Sendable {
    let request: MeetingStartRequest
    var hasToldParticipants = false

    init(request: MeetingStartRequest) { self.request = request }

    var confirmation: ParticipantsTold? { hasToldParticipants ? ParticipantsTold(request: request) : nil }
}

/// The only place in the module that starts the meeting service.
nonisolated struct MeetingStarter: Sendable {
    enum ResumeOutcome: Hashable, Sendable {
        case resumed
        /// The meeting is over, so going on would be a new one, and that asks for consent.
        case needsConsent
    }

    private let control: any MeetingControlling

    init(control: any MeetingControlling) { self.control = control }

    func start(_ told: ParticipantsTold) async throws -> UUID {
        try await control.start(told.request.call, event: told.request.event)
    }

    /// Listens again after the transcription failed. The participants were already told about this meeting.
    func resume(_ meetingID: UUID) async throws -> ResumeOutcome {
        var current: LiveMeeting?
        for await live in control.live() {
            current = live
            break
        }
        guard let current, Self.canResume(current), current.record.meeting.id == meetingID else { return .needsConsent }
        let id = try await control.start(nil, event: nil)
        guard id == meetingID else {
            // It ended in between and a new one began without anybody agreeing to it.
            await control.stop()
            return .needsConsent
        }
        return .resumed
    }

    static func canResume(_ live: LiveMeeting) -> Bool {
        guard case .failed = live.status else { return false }
        return live.record.meeting.endedAt == nil
    }
}

/// What is heard, what stays and what leaves the Mac, given the settings in force.
nonisolated struct MeetingDisclosure: Hashable, Sendable {
    enum Destination: Hashable, Sendable {
        /// Every model used by meetings runs on this Mac.
        case thisMac
        /// Names of the providers, in the order they are used. Empty when none was chosen yet.
        case providers([String])
    }

    var appName: String?
    var keepsAudio: Bool
    /// Without this, only the images the person saves by hand.
    var watchesScreen: Bool
    var destination: Destination

    init(settings: AppSettings, request: MeetingStartRequest) {
        let app = request.call?.appName ?? ""
        appName = app.isEmpty ? nil : app
        keepsAudio = settings.meetings.keepsAudio
        watchesScreen = settings.meetings.capturesSharedScreen
        let backends = [ModelPurpose.summary, .quick, .meetingAnswer].compactMap { settings.model(for: $0)?.backend }
        if !backends.isEmpty, backends.allSatisfy({ $0 == .appleOnDevice }) {
            destination = .thisMac
        } else {
            var names: [String] = []
            for backend in backends where backend != .appleOnDevice && !names.contains(backend.displayName) { names.append(backend.displayName) }
            destination = .providers(names)
        }
    }

    var listens: String {
        let sound = appName.map { L("Seu microfone e o som do \($0).", "Your microphone and the sound from \($0).") }
            ?? L("Seu microfone e todo o som que sai deste Mac.", "Your microphone and all the sound this Mac plays.")
        guard watchesScreen else { return sound }
        return sound + " " + L("Também guarda imagens da tela compartilhada.", "It also keeps images of the shared screen.")
    }

    var stays: String {
        keepsAudio
            ? L("A transcrição é feita e guardada aqui. O áudio também fica guardado, como você pediu nos Ajustes.",
                "The transcript is made and kept here. The audio is kept too, as you chose in Settings.")
            : L("A transcrição é feita e guardada aqui. O áudio é descartado na hora.",
                "The transcript is made and kept here. The audio is discarded right away.")
    }

    var leaves: String {
        guard case .providers(let names) = destination else {
            return L("Nada. O modelo escolhido roda neste Mac.", "Nothing. The model you chose runs on this Mac.")
        }
        let provider = names.isEmpty
            ? L("o provedor de IA escolhido nos Ajustes", "the AI provider chosen in Settings")
            : names.joined(separator: L(" e ", " and "))
        let sent = watchesScreen
            ? L("Trechos da transcrição e imagens da tela vão para \(provider), para os insights, as respostas e o resumo.",
                "Parts of the transcript and images of the screen go to \(provider) for insights, answers and the summary.")
            : L("Trechos da transcrição vão para \(provider), para os insights, as respostas e o resumo. Imagens da tela, só as que você guardar.",
                "Parts of the transcript go to \(provider) for insights, answers and the summary. Images of the screen, only the ones you save.")
        // Only models with tools can do it, and the one on this Mac has none.
        return sent + " " + L("As respostas também podem consultar suas conexões.", "Answers can also look things up in your connections.")
    }

    /// Ready to paste in the chat of the call. In the language of the meeting, not of the interface.
    func notice(in language: AppLanguage) -> String {
        let isLocal = destination == .thisMac
        switch language {
        case .portuguese:
            return "Oi, pessoal. Estou usando o Nocthly para transcrever e resumir esta reunião no meu Mac. "
                + (keepsAudio ? "O áudio fica guardado só comigo" : "O áudio não é gravado")
                + (isLocal ? " e nada sai do meu computador. " : " e trechos do texto são lidos por uma IA. ")
                + "Se alguém preferir que eu desligue, é só me avisar."
        case .english:
            return "Hi, everyone. I'm using Nocthly to transcribe and summarize this meeting on my Mac. "
                + (keepsAudio ? "The audio is kept only by me" : "The audio is not recorded")
                + (isLocal ? " and nothing leaves my computer. " : " and parts of the text are read by an AI. ")
                + "If anyone would rather I turn it off, just tell me."
        }
    }
}
