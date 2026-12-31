import Foundation
import NocthlyCore
import Observation

/// The step before listening.
@Observable
final class ConsentModel {
    /// What the person changed here. `nil` follows the settings.
    struct Choices: Hashable, Sendable {
        var keepsImages: Bool?
        var noticeLanguage: AppLanguage?
        var place: Place?
    }

    /// The project the meeting goes into, or none.
    struct Place: Hashable, Sendable {
        var project: UUID?
    }

    let form: ConsentForm
    let service: String?
    /// Bundle id of the app of the call.
    let app: String?
    private(set) var disclosure: MeetingDisclosure
    var noticeLanguage: AppLanguage { didSet { choices.noticeLanguage = noticeLanguage } }
    /// Whose sound is heard: the person's and everybody else's.
    static let sounds: [PermissionKind] = [.microphone, .systemAudio]
    /// `nil` until it is known, which takes an instant.
    private(set) var place: Place?
    private(set) var isStarting = false
    private(set) var problem: String?
    private var center: PermissionCenter { services.permissionCenter }
    @ObservationIgnored private let services: AppServices
    /// What the meeting begins with when nothing is said here.
    @ObservationIgnored private let usuallyKeepsImages: Bool
    @ObservationIgnored private var choices: Choices { didSet { if choices != oldValue { onChoice(choices) } } }
    @ObservationIgnored private let onChoice: @MainActor (Choices) -> Void

    init(
        request: MeetingStartRequest, services: AppServices, settings: AppSettings, choices: Choices = Choices(),
        onChoice: @escaping @MainActor (Choices) -> Void = { _ in }
    ) {
        form = ConsentForm(request: request)
        service = CallService.id(of: request)
        app = request.call?.bundleID
        disclosure = MeetingDisclosure(settings: settings, request: request)
        usuallyKeepsImages = settings.meetings.capturesSharedScreen
        noticeLanguage = choices.noticeLanguage
            ?? settings.meetings.locale.map { $0.lowercased().hasPrefix("pt") ? .portuguese : .english } ?? AppLanguage.current
        self.services = services
        self.choices = choices
        place = choices.place
        self.onChoice = onChoice
        if let keepsImages = choices.keepsImages { disclosure.keepsImages = keepsImages }
    }

    /// For this meeting only.
    var keepsImages: Bool {
        get { disclosure.keepsImages }
        set {
            disclosure.keepsImages = newValue
            choices.keepsImages = newValue
        }
    }

    /// What is said here has to be true when the meeting begins, and the settings can change meanwhile.
    func follow(_ settings: AppSettings) {
        let keepsImages = keepsImages
        disclosure = MeetingDisclosure(settings: settings, request: form.request)
        disclosure.keepsImages = keepsImages
    }

    /// Loads what turns the audio into text, so that the first words come at once. Nothing is heard.
    func warmUp() async { await services.meetingControl.prepareToListen() }

    /// Finds where the meeting goes, unless the person already said.
    func findPlace() async {
        guard place == nil else { return }
        let project = await MeetingPlace.project(for: form.request, services: services)
        if place == nil { place = Place(project: project?.id) }
    }

    func choose(_ project: UUID?) {
        place = Place(project: project)
        choices.place = place
    }

    var notice: String { disclosure.notice(in: noticeLanguage) }

    /// `nil` while it is not known.
    func phase(of kind: PermissionKind) -> PermissionPhase? { center.isKnown(kind) ? center.phase(of: kind) : nil }

    /// For as long as the screen is here.
    func followPermissions() async { await center.watch(Self.sounds) }

    func allow(_ kind: PermissionKind) async { await center.ask(kind) }

    func reopen() { services.system.reopen() }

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
            await findPlace()
            let id = try await MeetingStarter(control: services.meetingControl).start(told, in: place?.project)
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
