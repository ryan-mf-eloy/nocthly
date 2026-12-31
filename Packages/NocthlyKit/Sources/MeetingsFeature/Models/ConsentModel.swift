import Foundation
import NocthlyCore
import Observation

/// The step before listening.
@Observable
final class ConsentModel {
    private(set) var form: ConsentForm
    let disclosure: MeetingDisclosure
    var noticeLanguage: AppLanguage
    private(set) var microphone: PermissionStatus?
    private(set) var systemAudio: PermissionStatus?
    private(set) var isStarting = false
    private(set) var problem: String?
    @ObservationIgnored private let services: AppServices

    init(request: MeetingStartRequest, services: AppServices, settings: AppSettings) {
        form = ConsentForm(request: request)
        disclosure = MeetingDisclosure(settings: settings, request: request)
        noticeLanguage = settings.meetings.locale.map { $0.lowercased().hasPrefix("pt") ? .portuguese : .english } ?? AppLanguage.current
        self.services = services
    }

    var hasToldParticipants: Bool {
        get { form.hasToldParticipants }
        set { form.hasToldParticipants = newValue }
    }

    var canStart: Bool { form.confirmation != nil && !isStarting }
    var notice: String { disclosure.notice(in: noticeLanguage) }

    func readPermissions() async {
        microphone = await services.permissions.status(of: .microphone)
        systemAudio = await services.permissions.status(of: .systemAudio)
    }

    /// Asks for what is missing. macOS shows the system audio question by itself, the first time something is heard.
    func allow(_ kind: PermissionKind) async {
        let status = kind == .microphone ? microphone : systemAudio
        if kind == .microphone, status != .denied {
            _ = await services.permissions.request(kind)
        } else {
            await services.permissions.openSettings(for: kind)
        }
        await readPermissions()
    }

    func copyNotice() { services.system.copyToClipboard(notice) }

    func dismissProblem() { problem = nil }

    /// - Returns: the meeting that began, or `nil` without a confirmation or when it could not start.
    func start() async -> UUID? {
        guard !isStarting, let told = form.confirmation else { return nil }
        isStarting = true
        problem = nil
        defer { isStarting = false }
        do {
            return try await MeetingStarter(control: services.meetingControl).start(told)
        } catch is CancellationError {
            return nil
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }
}
