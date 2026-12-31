import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDesign

/// The notices of the capture flow.
enum CapturePeeks {
    nonisolated enum ActionID: String, CaseIterable, Sendable {
        case open = "capture.open"
        case copy = "capture.copy"
        case text = "capture.text"
        case ask = "capture.ask"
        case reveal = "capture.reveal"
        case allowScreen = "capture.allow-screen"
        case allowMicrophone = "capture.allow-microphone"
        case recordWithoutMicrophone = "capture.record-without-microphone"
        case pickWithSystem = "capture.pick-with-system"
        case pickWithSystemAnyway = "capture.pick-with-system-anyway"
    }

    // MARK: Done

    /// The picture itself, copied already, with what usually comes next.
    static func screenshot(_ item: CaptureItem, isOnClipboard: Bool) -> Peek {
        Peek(
            symbol: "camera.viewfinder", picture: picture(of: item),
            title: isOnClipboard ? L("Copiada", "Copied") : L("Salva", "Saved"),
            actions: (isOnClipboard ? [] : [action(.copy, L("Copiar", "Copy"), "doc.on.doc")]) + [
                action(.open, L("Anotar", "Annotate"), "pencil.tip.crop.circle", isPrimary: true),
                action(.text, L("Copiar o texto", "Copy the text"), "text.viewfinder"),
                action(.ask, L("Perguntar ao assistente", "Ask the assistant"), "bubble.left"),
            ],
            route: .captures(capture: item.id), duration: 5
        )
    }

    /// The editor closed with "Pronto".
    static func edited(_ item: CaptureItem) -> Peek {
        Peek(
            symbol: "checkmark", picture: picture(of: item), title: L("Copiada", "Copied"),
            actions: [
                action(.text, L("Copiar o texto", "Copy the text"), "text.viewfinder"),
                action(.ask, L("Perguntar ao assistente", "Ask the assistant"), "bubble.left"),
            ],
            route: .captures(capture: item.id), duration: 3
        )
    }

    static func recording(_ item: CaptureItem) -> Peek {
        Peek(
            symbol: "video", picture: picture(of: item), title: L("Vídeo salvo", "Video saved"), actions: videoActions,
            route: .captures(capture: item.id)
        )
    }

    /// What a crash left of a recording.
    static func recovered(_ item: CaptureItem) -> Peek {
        Peek(
            symbol: "video", picture: picture(of: item), title: L("Vídeo recuperado", "Video recovered"), actions: videoActions,
            route: .captures(capture: item.id), duration: 12
        )
    }

    /// A cut that was still being written when the panel closed.
    static func cut(_ item: CaptureItem) -> Peek {
        Peek(
            symbol: "scissors", picture: picture(of: item), title: L("Corte salvo", "Cut saved"), actions: videoActions,
            route: .captures(capture: item.id)
        )
    }

    /// What the picture says, on the clipboard now.
    static func text(_ text: String, of item: CaptureItem) -> Peek {
        guard !text.isEmpty else {
            return Peek(symbol: "text.viewfinder", title: L("Nenhum texto na imagem", "No text in the image"), route: .captures(capture: item.id))
        }
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return Peek(
            symbol: "checkmark", title: L("Texto copiado", "Text copied"), message: line.count > 110 ? line.prefix(110) + "…" : line,
            route: .captures(capture: item.id)
        )
    }

    /// The recording ended without anyone asking.
    static func interrupted(_ interruption: RecordingInterruption) -> Peek {
        Peek(
            symbol: "video.slash", title: L("A gravação parou", "The recording stopped"),
            message: interruption.message,
            actions: interruption.item == nil ? [] : [
                action(.open, L("Abrir", "Open"), isPrimary: true), action(.reveal, L("Mostrar no Finder", "Show in Finder")),
            ],
            route: interruption.item.map { .captures(capture: $0.id) }, duration: 12
        )
    }

    /// The folder chosen for captures is gone, so this one went to the general folder, which can be in a drive.
    static func savedElsewhere(_ item: CaptureItem) -> Peek {
        let folder = item.fileURL.deletingLastPathComponent().pathComponents.suffix(2).joined(separator: "/")
        return Peek(
            symbol: "folder.badge.questionmark", title: L("Salva em outra pasta", "Saved to another folder"),
            message: L("A pasta escolhida não está disponível. Usei “\(folder)”.",
                       "The folder you chose is not available. I used “\(folder)”."),
            actions: [action(.reveal, L("Mostrar no Finder", "Show in Finder"), isPrimary: true)],
            route: .settings(.capture), duration: 12
        )
    }

    // MARK: Permissions

    /// - Parameter canPick: offers the picker of macOS, which works without the permission.
    static func screenPermission(canPick: Bool) -> Peek {
        Peek(
            symbol: PermissionKind.screenRecording.symbol, title: L("Permita a Gravação de Tela para capturar", "Allow Screen Recording to capture"),
            actions: [action(.allowScreen, L("Permitir", "Allow"), isPrimary: true)]
                + (canPick ? [action(.pickWithSystem, L("Escolher só desta vez", "Pick just this once"))] : []),
            duration: 20
        )
    }

    /// Somebody may be seeing the screen, and the picker is a window of macOS.
    static func systemPickerShows() -> Peek {
        Peek(
            symbol: "eye", title: L("O seletor do macOS aparece para os outros", "Others can see the macOS picker"),
            message: L("Há uma reunião em curso. A janela aparece para quem vê a sua tela.",
                       "A meeting is in progress. Whoever sees your screen sees the window."),
            actions: [action(.pickWithSystemAnyway, L("Abrir mesmo assim", "Open anyway"), isPrimary: true)],
            duration: 20
        )
    }

    static func microphonePermission() -> Peek {
        Peek(
            symbol: "mic.slash", title: L("Falta permitir o microfone", "The microphone is not allowed"),
            actions: [
                action(.recordWithoutMicrophone, L("Gravar sem ele", "Record without it"), isPrimary: true),
                action(.allowMicrophone, L("Permitir", "Allow")),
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

    /// Something asked for in the editor failed after the panel closed. The changes wait in a draft.
    static func notFinished(_ error: any Error) -> Peek {
        failure(L("A captura não ficou pronta", "The capture is not ready"), error)
    }

    static func notCut(_ error: any Error) -> Peek {
        failure(L("O corte não foi salvo", "The cut was not saved"), error)
    }

    static func notOpened(_ error: any Error) -> Peek {
        failure(L("Não deu para abrir a captura", "The capture could not be opened"), error)
    }

    static func notCopied(_ error: any Error) -> Peek {
        failure(L("Não deu para copiar", "It could not be copied"), error)
    }

    private static func failure(_ title: String, _ error: any Error) -> Peek {
        Peek(symbol: "exclamationmark.triangle", title: title, message: CaptureText.message(for: error), duration: 10)
    }

    // MARK: Parts

    private static func picture(of item: CaptureItem) -> Peek.Picture {
        Peek.Picture(
            url: item.fileURL, ratio: item.pixelHeight > 0 ? Double(item.pixelWidth) / Double(item.pixelHeight) : 1.6, duration: item.duration
        )
    }

    private static var videoActions: [Peek.Action] {
        [
            action(.open, L("Ver e cortar", "Watch and cut"), "scissors", isPrimary: true),
            action(.copy, L("Copiar", "Copy"), "doc.on.doc"),
            action(.reveal, L("Mostrar no Finder", "Show in Finder"), "folder"),
        ]
    }

    private static func action(_ id: ActionID, _ title: String, _ symbol: String? = nil, isPrimary: Bool = false) -> Peek.Action {
        Peek.Action(id: id.rawValue, title: title, symbol: symbol, isPrimary: isPrimary)
    }
}
