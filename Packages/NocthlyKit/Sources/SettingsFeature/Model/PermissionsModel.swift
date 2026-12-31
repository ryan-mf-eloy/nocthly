import Foundation
import NocthlyCore
import Observation

/// One permission as the person sees it.
nonisolated struct PermissionPresentation: Equatable, Sendable {
    enum Action: Equatable, Sendable { case request, openSettings }

    var title: String
    var reason: String
    var symbol: String
    var status: String
    var isGranted: Bool
    var action: Action?

    init(_ kind: PermissionKind, status: PermissionStatus?) {
        title = Self.title(of: kind)
        reason = Self.reason(for: kind)
        symbol = Self.symbol(of: kind)
        isGranted = status == .granted
        switch status {
        case nil: self.status = ""
        case .granted: self.status = L("Permitido", "Allowed")
        case .denied:
            self.status = L("Negado", "Denied")
            action = .openSettings
        case .notDetermined:
            self.status = L("Ainda não pedido", "Not asked yet")
            action = .request
        case .unknown:
            self.status = L("O macOS pergunta no primeiro uso", "macOS asks on first use")
            action = .openSettings
        }
    }

    var actionTitle: String {
        action == .openSettings ? L("Abrir Ajustes", "Open Settings") : L("Permitir", "Allow")
    }

    private static func title(of kind: PermissionKind) -> String {
        switch kind {
        case .microphone: L("Microfone", "Microphone")
        case .systemAudio: L("Áudio do sistema", "System audio")
        case .speechRecognition: L("Reconhecimento de fala", "Speech recognition")
        case .screenRecording: L("Gravação de tela", "Screen recording")
        case .calendar: L("Calendário", "Calendar")
        case .reminders: L("Lembretes", "Reminders")
        }
    }

    private static func reason(for kind: PermissionKind) -> String {
        switch kind {
        case .microphone: L("Transcrever a sua voz nas reuniões", "Transcribe your voice in meetings")
        case .systemAudio: L("Transcrever as outras pessoas da reunião", "Transcribe the other people in the meeting")
        case .speechRecognition: L("Transformar fala em texto, aqui no Mac", "Turn speech into text, on this Mac")
        case .screenRecording: L("Capturas, gravações e o teste de ocultação", "Captures, recordings and the hiding test")
        case .calendar: L("Mostrar a agenda e reconhecer a reunião", "Show your day and recognise the meeting")
        case .reminders: L("Guardar as tarefas que você escolher", "Save the tasks you choose")
        }
    }

    private static func symbol(of kind: PermissionKind) -> String {
        switch kind {
        case .microphone: "mic.fill"
        case .systemAudio: "speaker.wave.2.fill"
        case .speechRecognition: "text.bubble.fill"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .calendar: "calendar"
        case .reminders: "checklist"
        }
    }
}

@Observable
final class PermissionsModel {
    private(set) var statuses: [PermissionKind: PermissionStatus] = [:]
    private(set) var requesting: PermissionKind?
    /// Sent to System Settings, where the answer can change at any moment.
    private(set) var waiting: Set<PermissionKind> = []
    @ObservationIgnored private let service: any PermissionsService

    init(service: any PermissionsService) { self.service = service }

    /// The ones meetings need come first.
    static let order: [PermissionKind] = [.microphone, .systemAudio, .speechRecognition, .screenRecording, .calendar, .reminders]

    func presentation(for kind: PermissionKind) -> PermissionPresentation {
        PermissionPresentation(kind, status: statuses[kind])
    }

    var hasAnyGranted: Bool { statuses.values.contains(.granted) }
    var canCaptureScreen: Bool { statuses[.screenRecording] == .granted }

    func refresh() async {
        for kind in Self.order {
            let status = await service.status(of: kind)
            guard !Task.isCancelled else { return }
            if statuses[kind] != status { statuses[kind] = status }
            if status == .granted { waiting.remove(kind) }
        }
    }

    /// Asks, or opens the right pane of System Settings when macOS no longer lets an app ask.
    func act(on kind: PermissionKind) async {
        guard requesting == nil else { return }
        requesting = kind
        defer { requesting = nil }
        if presentation(for: kind).action == .openSettings {
            await service.openSettings(for: kind)
            // macOS never tells about the ones it calls unknown, so there is nothing to wait for.
            if statuses[kind] == .denied { waiting.insert(kind) }
        } else {
            let status = await service.request(kind)
            statuses[kind] = status
            if status != .granted, status != .unknown { waiting.insert(kind) }
        }
    }

    /// macOS does not announce changes made in System Settings, so it is asked again every two seconds, only while
    /// the person is there and this screen is visible.
    func followSystemSettings() async {
        while !waiting.isEmpty {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            await refresh()
        }
    }
}
