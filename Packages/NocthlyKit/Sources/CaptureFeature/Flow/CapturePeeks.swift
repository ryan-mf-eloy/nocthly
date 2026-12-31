import Foundation
import NocthlyCapture
import NocthlyCore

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

    /// The chosen folder is gone, so the capture went to the standard one.
    static func savedElsewhere(_ item: CaptureItem) -> Peek {
        let folder = item.fileURL.deletingLastPathComponent().lastPathComponent
        return Peek(
            symbol: "folder.badge.questionmark", title: L("Salva em outra pasta", "Saved to another folder"),
            message: L("A pasta escolhida não está disponível. Usei “\(folder)”, em Imagens.",
                       "The folder you chose is not available. I used “\(folder)” in Pictures."),
            actions: [action(.reveal, L("Mostrar no Finder", "Show in Finder"), isPrimary: true)],
            route: .settings(.capture), duration: 12
        )
    }

    // MARK: Permissions

    static func screenPermission() -> Peek {
        Peek(
            symbol: "record.circle", title: L("Libere a Gravação de Tela para capturar", "Allow Screen Recording to capture"),
            actions: [action(.allowScreen, L("Liberar", "Allow"), isPrimary: true)],
            duration: 20
        )
    }

    static func microphonePermission() -> Peek {
        Peek(
            symbol: "mic.slash", title: L("O microfone não está liberado", "The microphone is not allowed"),
            actions: [
                action(.recordWithoutMicrophone, L("Gravar sem ele", "Record without it"), isPrimary: true),
                action(.allowMicrophone, L("Liberar", "Allow")),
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
