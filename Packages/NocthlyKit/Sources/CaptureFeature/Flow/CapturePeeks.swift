import Foundation
import NocthlyCapture
import NocthlyCore

/// The notices of the capture flow.
enum CapturePeeks {
    nonisolated enum ActionID: String, CaseIterable, Sendable {
        case open = "capture.open"
        case copy = "capture.copy"
        case reveal = "capture.reveal"
        case allowScreen = "capture.allow-screen"
        case allowMicrophone = "capture.allow-microphone"
        case recordWithoutMicrophone = "capture.record-without-microphone"
        case dismiss = "capture.dismiss"
    }

    // MARK: Done

    static func screenshot(_ item: CaptureItem, isOnClipboard: Bool) -> Peek {
        let size = CaptureText.size(item)
        return Peek(
            symbol: "camera.viewfinder",
            title: L("Captura salva", "Screenshot saved"),
            message: isOnClipboard ? L("\(size), pronta para colar.", "\(size), ready to paste.") : size,
            actions: [action(.open, L("Editar", "Edit"), isPrimary: true)]
                + (isOnClipboard ? [] : [action(.copy, L("Copiar", "Copy"))])
                + [action(.reveal, L("Mostrar no Finder", "Show in Finder"))],
            route: .captures(capture: item.id)
        )
    }

    static func recording(_ item: CaptureItem) -> Peek {
        Peek(
            symbol: "video", title: L("Gravação salva", "Recording saved"),
            message: summary(of: item), actions: fileActions, route: .captures(capture: item.id)
        )
    }

    /// A cut that was still being written when the panel closed.
    static func cut(_ item: CaptureItem) -> Peek {
        Peek(
            symbol: "scissors", title: L("Corte salvo", "Cut saved"), message: summary(of: item), route: .captures(capture: item.id)
        )
    }

    /// The recording ended without anyone asking.
    static func interrupted(_ interruption: RecordingInterruption) -> Peek {
        Peek(
            symbol: "video.slash", title: L("A gravação parou", "The recording stopped"),
            message: interruption.message, actions: interruption.item == nil ? [] : fileActions,
            route: interruption.item.map { .captures(capture: $0.id) }, duration: 12
        )
    }

    /// The chosen folder is gone, so the capture went to the standard one.
    static func savedElsewhere(_ item: CaptureItem) -> Peek {
        let folder = item.fileURL.deletingLastPathComponent().lastPathComponent
        return Peek(
            symbol: "folder.badge.questionmark", title: L("Captura salva em outra pasta", "Saved to another folder"),
            message: L("A pasta escolhida não está disponível. Usei “\(folder)”, em Imagens.",
                       "The folder you chose is not available. I used “\(folder)” in Pictures."),
            actions: [
                action(.reveal, L("Mostrar no Finder", "Show in Finder"), isPrimary: true),
                action(.dismiss, L("Fechar", "Close")),
            ],
            route: .settings(.capture), duration: 12
        )
    }

    // MARK: Permissions

    static func screenPermission() -> Peek {
        Peek(
            symbol: "lock.display", title: L("Falta liberar a Gravação de Tela", "Screen Recording is not allowed yet"),
            message: L("O macOS só deixa capturar depois disso. Talvez seja preciso reabrir o Nocthly.",
                       "macOS needs it to capture anything. You may have to reopen Nocthly afterwards."),
            actions: [
                action(.allowScreen, L("Abrir Ajustes", "Open Settings"), isPrimary: true),
                action(.dismiss, L("Agora não", "Not now")),
            ],
            duration: 20
        )
    }

    static func microphonePermission() -> Peek {
        Peek(
            symbol: "mic.slash", title: L("O microfone não está liberado", "The microphone is not allowed"),
            message: L("Libere nos Ajustes do Sistema ou grave sem a sua voz.",
                       "Allow it in System Settings, or record without your voice."),
            actions: [
                action(.recordWithoutMicrophone, L("Gravar sem microfone", "Record without it"), isPrimary: true),
                action(.allowMicrophone, L("Abrir Ajustes", "Open Settings")),
            ],
            duration: 20
        )
    }

    // MARK: Failures

    static func notCaptured(_ error: any Error) -> Peek {
        failure(L("A captura não foi feita", "Nothing was captured"), error)
    }

    static func notRecorded(_ error: any Error) -> Peek {
        failure(L("A gravação não começou", "The recording did not start"), error)
    }

    static func recordingNotSaved(_ error: any Error) -> Peek {
        failure(L("A gravação não foi salva", "The recording was not saved"), error)
    }

    static func notSaved(_ error: any Error, isOnClipboard: Bool) -> Peek {
        guard isOnClipboard else { return failure(L("A captura não foi salva", "The screenshot was not saved"), error) }
        return Peek(
            symbol: "exclamationmark.triangle", title: L("A captura não foi salva", "The screenshot was not saved"),
            message: L("Deixei a imagem na área de transferência. ", "I left the image on the clipboard. ")
                + CaptureText.message(for: error),
            duration: 12
        )
    }

    static func notCut(_ error: any Error) -> Peek {
        failure(L("O corte não foi salvo", "The cut was not saved"), error)
    }

    static func notCopied(_ error: any Error) -> Peek {
        failure(L("Não deu para copiar", "It could not be copied"), error)
    }

    private static func failure(_ title: String, _ error: any Error) -> Peek {
        Peek(symbol: "exclamationmark.triangle", title: title, message: CaptureText.message(for: error), duration: 10)
    }

    // MARK: Parts

    private static func summary(of item: CaptureItem) -> String {
        [item.duration.map(CaptureText.duration), CaptureText.size(item)].compactMap(\.self).joined(separator: " · ")
    }

    private static var fileActions: [Peek.Action] {
        [
            action(.open, L("Abrir", "Open"), isPrimary: true),
            action(.copy, L("Copiar", "Copy")),
            action(.reveal, L("Mostrar no Finder", "Show in Finder")),
        ]
    }

    private static func action(_ id: ActionID, _ title: String, isPrimary: Bool = false) -> Peek.Action {
        Peek.Action(id: id.rawValue, title: title, isPrimary: isPrimary)
    }
}
