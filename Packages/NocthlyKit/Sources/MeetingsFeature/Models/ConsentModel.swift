import Foundation
import NocthlyCore
import Observation

/// The step before listening.
@Observable
final class ConsentModel {
    let form: ConsentForm
    let service: String?
    private(set) var disclosure: MeetingDisclosure
    var noticeLanguage: AppLanguage
    private(set) var microphone: PermissionStatus?
    private(set) var systemAudio: PermissionStatus?
    private(set) var isStarting = false
    private(set) var problem: String?
    @ObservationIgnored private let services: AppServices
    /// What the meeting begins with when nothing is said here.
    @ObservationIgnored private let usuallyKeepsImages: Bool

    init(request: MeetingStartRequest, services: AppServices, settings: AppSettings) {
        form = ConsentForm(request: request)
        service = CallService.id(of: request)
        disclosure = MeetingDisclosure(settings: settings, request: request)
        usuallyKeepsImages = settings.meetings.capturesSharedScreen
        noticeLanguage = settings.meetings.locale.map { $0.lowercased().hasPrefix("pt") ? .portuguese : .english } ?? AppLanguage.current
        self.services = services
    }

    /// For this meeting only.
    var keepsImages: Bool {
        get { disclosure.keepsImages }
        set { disclosure.keepsImages = newValue }
    }

    var notice: String { disclosure.notice(in: noticeLanguage) }

    func readPermissions() async {
        microphone = await services.permissions.status(of: .microphone)
        systemAudio = await services.permissions.status(of: .systemAudio)
    }

    func allow(_ kind: PermissionKind) async {
        await services.permissions.grant(kind)
        await readPermissions()
    }

    func copyNotice() { services.system.copyToClipboard(notice) }

    func dismissProblem() { problem = nil }

    /// The person pressed "I told everyone, start".
    /// - Returns: the meeting that began, or `nil` when it could not start.
    func toldEveryone() async -> UUID? {
        guard !isStarting else { return nil }
        let told = form.toldEveryone()
        isStarting = true
        problem = nil
        defer { isStarting = false }
        do {
            // Without it the person would be missing from the transcript.
            if await services.permissions.status(of: .microphone) == .notDetermined {
                _ = await services.permissions.request(.microphone)
            }
            let id = try await MeetingStarter(control: services.meetingControl).start(told)
            if keepsImages != usuallyKeepsImages { await services.meetingControl.setSnapshots(keepsImages) }
            return id
        } catch is CancellationError {
            return nil
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }
}
