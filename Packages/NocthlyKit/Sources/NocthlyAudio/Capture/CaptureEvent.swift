import NocthlyCore

/// What happens while a source is captured, apart from the audio itself.
enum CaptureEvent: Hashable, Sendable {
    /// The person answered the permission dialog, if there was one.
    case opening
    /// Audio arrives, for the first time or again.
    case started
    /// The person said no, now or before. It can still change.
    case microphoneDenied
    case noInputDevice
    case microphoneStopped
    /// The meeting app has no audio process to listen to.
    case waitingForApp
    /// macOS asked for the permission and nobody answered.
    case notAllowed
    /// Only zeros for a while, although the app plays something.
    case onlySilence
    case systemAudioStopped

    /// `nil` when there is nothing to tell the person.
    var warning: MeetingWarning? {
        guard let message else { return nil }
        let permission: PermissionKind? = switch self {
        case .microphoneDenied: .microphone
        case .onlySilence, .notAllowed: .systemAudio
        default: nil
        }
        return MeetingWarning(message, permission: permission)
    }

    private var message: String? {
        switch self {
        case .opening, .started: nil
        case .microphoneDenied:
            L("Sem acesso ao microfone, só os outros são transcritos.", "Without access to the microphone, only the others are transcribed.")
        case .noInputDevice:
            L("Nenhum microfone conectado. Conecte um e a sua voz entra na transcrição.",
              "No microphone connected. Connect one and your voice joins the transcript.")
        case .microphoneStopped:
            L("O microfone parou de enviar áudio. Troque o dispositivo de entrada nos Ajustes de Som.",
              "The microphone stopped sending audio. Choose another input device in Sound settings.")
        case .waitingForApp:
            L("O app da reunião ainda não tocou áudio. Os outros aparecem assim que ele tocar.",
              "The meeting app has not played any audio yet. The others appear as soon as it does.")
        case .notAllowed:
            L("Só a sua voz é transcrita. Falta permitir o áudio dos outros.",
              "Only your voice is transcribed. The others' audio is not allowed yet.")
        case .onlySilence:
            L("Só chega silêncio do app da reunião. Se alguém está falando, falta permitir o áudio do sistema.",
              "Only silence comes from the meeting app. If someone is speaking, system audio is not allowed yet.")
        case .systemAudioStopped:
            L("O áudio dos outros participantes parou de chegar. A sua voz continua sendo transcrita.",
              "The other participants' audio stopped arriving. Your voice is still transcribed.")
        }
    }
}

/// Wakes a capture loop when something changed, and once a second for what cannot be observed.
/// Several changes in a row wake it once.
struct CaptureSignals: Sendable {
    let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    func send() { continuation.yield() }

    /// Runs until cancelled.
    func tick(every interval: Duration = .seconds(1)) async {
        while (try? await Task.sleep(for: interval)) != nil { send() }
    }
}
