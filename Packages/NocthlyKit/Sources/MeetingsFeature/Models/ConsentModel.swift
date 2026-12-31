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
        var link: Link?
    }

    /// The event of the calendar the meeting belongs to, or none.
    struct Link: Hashable, Sendable {
        var event: CalendarEvent?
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
    /// What will be spoken. `nil` when the engine understands any language.
    private(set) var language: String?
    private var chosenNotice: AppLanguage?
    private var usualNotice: AppLanguage
    /// The one of the meeting, until the person says another.
    var noticeLanguage: AppLanguage {
        get { chosenNotice ?? usualNotice }
        set {
            chosenNotice = newValue
            choices.noticeLanguage = newValue
        }
    }
    /// `nil` until it is known, which takes as long as the calendar.
    private(set) var link: Link?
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
        chosenNotice = choices.noticeLanguage
        usualNotice = Self.notice(settings)
        language = Self.language(settings)
        link = choices.link ?? request.event.map(Link.init)
        self.services = services
        self.choices = choices
        place = choices.place
        self.onChoice = onChoice
        if let keepsImages = choices.keepsImages { disclosure.keepsImages = keepsImages }
    }

    private static func language(_ settings: AppSettings) -> String? {
        settings.meetings.engine.asksLanguage ? settings.meetingLanguage : nil
    }

    private static func notice(_ settings: AppSettings) -> AppLanguage {
        (settings.meetings.lastLocale ?? settings.meetings.locale).map { $0.lowercased().hasPrefix("pt") ? .portuguese : .english } ?? .current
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
        language = Self.language(settings)
        usualNotice = Self.notice(settings)
    }

    /// With the event the person chose, or without the one they said it is not.
    var title: String { link.map { MeetingStartRequest(call: form.request.call, event: $0.event).title } ?? form.request.title }

    /// Finds the event the meeting belongs to, unless it is known or the person already said.
    func findEvent() async {
        guard link == nil else { return }
        let event = await services.meetingControl.suggestedEvent(for: form.request.call)
        if link == nil { link = Link(event: event) }
    }

    /// The project may be another one with it.
    func link(to event: CalendarEvent?) async {
        link = Link(event: event)
        choices.link = link
        guard choices.place == nil else { return }
        let project = await MeetingPlace.project(for: MeetingStartRequest(call: form.request.call, event: event), services: services)
        if choices.place == nil, link?.event?.id == event?.id { place = Place(project: project?.id) }
    }

    /// Loads what turns the audio into text, so that the first words come at once. Nothing is heard.
    func warmUp() async { await services.meetingControl.prepareToListen() }

    /// Finds where the meeting goes, unless the person already said.
    func findPlace() async {
        guard place == nil else { return }
        let request = MeetingStartRequest(call: form.request.call, event: link?.event ?? form.request.event)
        let project = await MeetingPlace.project(for: request, services: services)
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
            let id = try await MeetingStarter(control: services.meetingControl).start(
                told, event: link?.event, isSuggested: choices.link == nil, in: place?.project
            )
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
