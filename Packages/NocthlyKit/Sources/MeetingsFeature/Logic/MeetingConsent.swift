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

    public init(_ details: CallDetails) { self.init(call: details.call, event: details.event) }

    /// `nil` when neither the calendar nor the call says it.
    var name: String? {
        [event?.title, call?.title].lazy.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    var title: String {
        if let name { return name }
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

    /// The press of the button that says "I told everyone". Nothing else may call it: no default, no shortcut, no
    /// memory of an earlier meeting.
    func toldEveryone() -> ParticipantsTold { ParticipantsTold(request: request) }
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

    /// - Parameter event: the one it belongs to, as the app thinks (`isSuggested`) or as the person said. The app still looks for
    ///   one when it thinks of none, but not when the person said so.
    func start(_ told: ParticipantsTold, event: CalendarEvent?, isSuggested: Bool = true, in project: UUID?) async throws -> UUID {
        let id = try await control.start(told.request.call, event: event, project: project)
        if !isSuggested { await control.link(to: event) }
        return id
    }

    /// Listens again after the transcription failed. The participants were already told about this meeting.
    func resume(_ meetingID: UUID) async throws -> ResumeOutcome {
        var current: LiveMeeting?
        for await live in control.live() {
            current = live
            break
        }
        guard let current, Self.canResume(current), current.record.meeting.id == meetingID else { return .needsConsent }
        // The meeting keeps the project it has.
        let id = try await control.start(nil, event: nil, project: nil)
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
    struct Provider: Hashable, Identifiable, Sendable {
        var id: String
        var name: String
    }

    enum Destination: Hashable, Sendable {
        /// Every model used by meetings runs on this Mac.
        case thisMac
        /// In the order they are used. Empty when none was chosen yet.
        case providers([Provider])
    }

    var appName: String?
    var isInBrowser: Bool
    /// What turns the audio into text.
    var engine: TranscriptionEngineID
    var keepsAudio: Bool
    /// What the others share is kept as images. Without this, only the ones the person saves by hand.
    var keepsImages: Bool
    var destination: Destination

    init(settings: AppSettings, request: MeetingStartRequest) {
        let app = request.call?.appName ?? ""
        appName = app.isEmpty ? nil : app
        isInBrowser = request.call?.isInBrowser ?? false
        engine = settings.meetings.engine
        keepsAudio = settings.meetings.keepsAudio
        keepsImages = settings.meetings.capturesSharedScreen
        let backends = [ModelPurpose.summary, .quick, .meetingAnswer].compactMap { settings.model(for: $0)?.backend }
        if !backends.isEmpty, backends.allSatisfy({ $0 == .appleOnDevice }) {
            destination = .thisMac
        } else {
            var providers: [Provider] = []
            for backend in backends where backend != .appleOnDevice && !providers.contains(where: { $0.name == backend.displayName }) {
                providers.append(Provider(id: backend.rawValue, name: backend.displayName))
            }
            destination = .providers(providers)
        }
    }

    /// Whose sound is heard besides the person's.
    var sound: String {
        if isInBrowser { return L("todo o som do navegador", "all the browser audio") }
        return appName.map { L("som do \($0)", "\($0) audio") } ?? L("todo o som deste Mac", "all the audio on this Mac")
    }

    /// The way of the audio.
    var audio: String {
        if let service = engine.serviceName {
            // Deepgram is asked not to keep it. ElevenLabs only accepts that from companies with a contract.
            let way = engine == .deepgram
                ? L("O áudio vai para a \(service), que não o guarda", "The audio goes to \(service), which does not keep it")
                : L("O áudio vai para a \(service), que pode guardá-lo", "The audio goes to \(service), which may keep it")
            return keepsAudio ? way + L(". Uma cópia fica neste Mac", ". A copy stays on this Mac") : way
        }
        return keepsAudio
            ? L("O áudio vira texto neste Mac e fica guardado nele", "Audio becomes text on this Mac and is kept on it")
            : L("O áudio vira texto neste Mac e é descartado", "Audio becomes text on this Mac and is discarded")
    }

    /// The way of the text.
    var text: String {
        guard case .providers(let providers) = destination else {
            return engine.sendsAudio
                ? L("O resumo é feito neste Mac", "The summary is made on this Mac")
                : L("O texto não sai deste Mac", "The text never leaves this Mac")
        }
        let name = providers.isEmpty
            ? L("a IA escolhida nos Ajustes", "the AI chosen in Settings")
            : providers.map { BackendID(rawValue: $0.id)?.nameInText ?? $0.name }.joined(separator: L(" e ", " and "))
        // Only models with tools look things up, and the one on this Mac has none.
        return keepsImages
            ? L("O texto e as imagens vão para \(name), que pode ler suas notas e conexões",
                "The text and the images go to \(name), which can read your notes and connections")
            : L("O texto e as imagens que você guardar vão para \(name), que pode ler suas notas e conexões",
                "The text and the images you save go to \(name), which can read your notes and connections")
    }

    /// For the chat, when the images were turned on after everybody had been told.
    static var imagesNotice: String {
        L("A partir de agora o Nocthly também guarda imagens do que for compartilhado. Se alguém preferir que eu desligue, é só me avisar.",
          "From now on Nocthly also keeps images of what is shared. If anyone would rather I turn it off, just tell me.")
    }

    /// Ready to paste in the chat of the call. In the language of the meeting, not of the interface.
    func notice(in language: AppLanguage) -> String {
        let service = engine.serviceName
        let isLocal = destination == .thisMac
        switch language {
        case .portuguese:
            return "Oi, pessoal. Estou usando o Nocthly para transcrever e resumir esta reunião" + (service == nil ? " no meu Mac" : "")
                + (keepsImages ? ", com imagens do que for compartilhado. " : ". ")
                + (service.map { "O áudio vai para a \($0) virar texto" + (keepsAudio ? " e fica guardado comigo" : "") }
                    ?? (keepsAudio ? "O áudio fica guardado só comigo" : "O áudio não é gravado"))
                + (isLocal ? (service == nil ? " e nada sai do meu computador. " : ". ") : keepsImages ? ", e uma IA lê o texto da reunião e as imagens. " : ", e uma IA lê o texto da reunião. ")
                + "Se alguém preferir que eu desligue, é só me avisar."
        case .english:
            return "Hi, everyone. I'm using Nocthly to transcribe and summarize this meeting" + (service == nil ? " on my Mac" : "")
                + (keepsImages ? ", with images of what is shared. " : ". ")
                + (service.map { "The audio goes to \($0) to become text" + (keepsAudio ? " and is kept by me" : "") }
                    ?? (keepsAudio ? "The audio is kept only by me" : "The audio is not recorded"))
                + (isLocal ? (service == nil ? " and nothing leaves my computer. " : ". ") : keepsImages ? ", and an AI reads the text of the meeting and the images. " : ", and an AI reads the text of the meeting. ")
                + "If anyone would rather I turn it off, just tell me."
        }
    }
}
