import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

/// Every state of the meetings area at its real size, with a fixed clock.
public enum MeetingsScenes {
    public static func all() -> [SnapshotScene] { lists + agendas + consents + lives + images + pasts + projects + compacts }

    // MARK: List

    private static var agendas: [SnapshotScene] {
        let stage = Stage(events: MeetingSamples.month), taller = AgendaBoard.detailHeight
        func pick(_ id: String) -> (MeetingsModel) -> Void {
            { model in
                if let event = MeetingSamples.month.first(where: { $0.id == id }) { model.agenda.select(AgendaItem(event, meeting: nil)) }
            }
        }
        return [
            scene("meetings-day", stage, view: .day),
            scene("meetings-day-picked", stage, view: .day, adding: taller, prepare: pick("m11")),
            scene("meetings-week", stage, view: .week),
            scene("meetings-week-picked", stage, view: .week, adding: taller, prepare: pick("m10")),
            scene("meetings-month", stage, view: .month),
            scene("meetings-month-picked", stage, view: .month, adding: taller, prepare: pick("m13")),
            scene("meetings-week-no-calendar", Stage(events: [], permissions: [.calendar: .notDetermined]), view: .week),
        ]
    }

    private static var lists: [SnapshotScene] {
        [
            scene("meetings-list", Stage()),
            scene("meetings-list-later", Stage(events: Array(MeetingSamples.events.dropFirst()))),
            scene("meetings-list-invitation", Stage(events: MeetingSamples.invitations)),
            scene("meetings-list-picked", Stage()) { model in if let event = MeetingSamples.events.last { model.list.pick(event) } },
            // The meetings before it, in the same series, a click away.
            scene("meetings-list-series", Stage(records: MeetingSamples.series.records, events: MeetingSamples.series.events)),
            // Nothing came from a calendar, so nothing says so.
            scene("meetings-list-loose", Stage(records: MeetingSamples.history.map { record in
                var record = record
                record.meeting.event = nil
                return record
            }, events: [])),
            scene("meetings-list-detected", Stage(control: SampleMeetingControl(call: MeetingSamples.call))),
            scene("meetings-list-detected-app", Stage(control: SampleMeetingControl(call: MeetingSamples.appCall))),
            scene("meetings-list-live", Stage(control: SampleMeetingControl(current: MeetingSamples.live()))),
            scene("meetings-list-no-calendar", Stage(events: [], permissions: [.calendar: .notDetermined])),
            scene("meetings-search", Stage()) { $0.list.query = "beta" },
            scene("meetings-search-empty", Stage()) { $0.list.query = L("orçamento", "budget") },
            scene("meetings-empty", Stage(records: [], events: [], permissions: [.calendar: .notDetermined])),
            scene("meetings-error", Stage(isUnreadable: true)),
            // The empty title of a meeting over a written one, to compare where they stand.
            SnapshotScene("meetings-title-keyboard", size: CGSize(width: 360, height: 100)) {
                VStack(alignment: .leading, spacing: NTheme.Space.s) {
                    EditableTitle(title: "", showsField: true) { _ in }
                    EditableTitle(title: L("Título da reunião", "Meeting title")) { _ in }
                }
                .padding(NTheme.Space.l)
                .keyboardInFirstField()
                .nocthlyEnvironment()
            },
        ]
    }

    // MARK: Consent

    private static var consents: [SnapshotScene] {
        func consent(
            _ name: String, _ stage: Stage = Stage(), call: DetectedMeeting = MeetingSamples.call,
            prepare: @escaping (ConsentModel) -> Void = { _ in }
        ) -> SnapshotScene {
            scene(name, stage) { model in
                model.receive(nil)
                model.ask(MeetingStartRequest(call: call))
                if case .consent(let consent) = model.screen { prepare(consent) }
            }
        }
        return [
            consent("meetings-consent"),
            // No mark of a service, and the icon of an app every Mac has.
            consent("meetings-consent-app", call: MeetingSamples.appCall),
            consent("meetings-consent-permissions", Stage(permissions: [.microphone: .denied, .systemAudio: .unknown])),
            // Nothing leaves the Mac, and this time without images.
            consent("meetings-consent-local", Stage(model: ModelRef(backend: .appleOnDevice, model: "apple"))) { $0.keepsImages = false },
            // A service turns the audio into text, and it is also kept here.
            consent("meetings-consent-cloud", Stage(engine: .deepgram)),
            consent("meetings-consent-cloud-kept", Stage(engine: .elevenLabs, keepsAudio: true)),
            SnapshotScene("meetings-event-menu", size: CGSize(width: 420, height: 270)) {
                var services = AppServices.demo()
                services.calendar = DemoCalendar(MeetingSamples.events)
                return VStack(alignment: .leading, spacing: NTheme.Space.s) {
                    NEventChip(
                        LinkedEvent(MeetingSamples.events[0]), beside: "", at: MeetingSamples.clock.now(), in: services,
                        calendar: MeetingSamples.clock.calendar, isOpen: true
                    ) { _ in }
                    Spacer()
                }
                // The menu has only the width of what it is in.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(NTheme.Space.l)
                .nocthlyEnvironment()
            },
            // It is an event of the calendar, and in the language of the last meeting.
            consent("meetings-consent-event", Stage(control: SampleMeetingControl(event: MeetingSamples.events[0]), lastLanguage: "en-US")),
            // The engine understands any language, and there is no calendar to be in.
            consent("meetings-consent-any-language", Stage(events: [], engine: .multilingual)),
        ]
    }

    // MARK: Live

    private static let liveID = DemoData.meetingID
    private static let liveRoute = NotchRoute.meetings(meeting: DemoData.meetingID)

    private static func live(
        _ name: String, _ meeting: LiveMeeting, control: SampleMeetingControl = SampleMeetingControl(),
        prepare: @escaping (MeetingsModel, LiveMeetingModel) -> Void = { _, _ in }
    ) -> SnapshotScene {
        var control = control
        control.current = meeting
        return scene(name, Stage(control: control, route: liveRoute)) { model in
            model.receive(meeting)
            if let live = model.live { prepare(model, live) }
        }
    }

    private static func isMention(_ insight: MeetingInsight) -> Bool { insight.kind == .mention }

    private static var lives: [SnapshotScene] {
        func empty(_ status: LiveMeeting.Status) -> LiveMeeting {
            MeetingSamples.live(status: status) {
                $0.record.segments = []
                $0.record.insights = []
                $0.record.shots = []
                $0.volatile = [:]
            }
        }
        let quiet = MeetingSamples.live { live in
            live.record.insights = []
            live.record.shots = []
            live.record.segments.removeLast()
            live.volatile = [:]
            live.snapshots = .waiting
        }
        // The person begins to answer, so what is being heard has a line of its own.
        let uncalled = MeetingSamples.live {
            $0.record.insights.removeAll(where: isMention)
            $0.volatile = [.me: L("Ficou em zero vírgula", "It was zero point")]
            $0.continued = [:]
        }
        let answering = SampleMeetingControl(
            answer: L("Vocês mantiveram o lançamento na quinta [20:36] e deixaram o painel para a próxima versão. Falta decidir quem", "You kept the launch on Thursday [20:36] and moved the dashboard to the next version. Still open: who"),
            finishesAnswer: false
        )
        let waiting = SampleMeetingControl(finishesAnswer: false)
        let question = L("O que perdi?", "What did I miss?")
        return [
            live("meetings-live", MeetingSamples.live()),
            live("meetings-live-calm", quiet),
            live("meetings-live-found", uncalled),
            live("meetings-live-called", MeetingSamples.live { live in
                for index in live.record.insights.indices where isMention(live.record.insights[index]) { live.record.insights[index].detail = nil }
            }),
            live("meetings-live-unanswered", MeetingSamples.live { live in
                for index in live.record.insights.indices where isMention(live.record.insights[index]) {
                    live.record.insights[index].detail = nil
                    live.unanswered.insert(live.record.insights[index].id)
                }
            }),
            live("meetings-live-asked", uncalled, control: waiting) { model, live in live.ask.ask(question) },
            live("meetings-live-answering", uncalled, control: answering) { model, live in live.ask.ask(question) },
            // The answer was put away, and the clock brings it back.
            live("meetings-live-history", MeetingSamples.live()) { _, live in
                Task {
                    await live.dismissFocus()
                    live.showsHistory = true
                }
            },
            live("meetings-live-starting", empty(.preparing(progress: nil))),
            live("meetings-live-downloading", empty(.preparing(progress: 0.42))),
            live("meetings-live-silent", empty(.listening)),
            live("meetings-live-loose", MeetingSamples.live { $0.record.meeting.event = nil }),
            // Another language, while the one before it is still heard.
            live("meetings-live-changing-language", MeetingSamples.live { $0.nextLanguage = .init(locale: "en-US") }),
            live("meetings-live-downloading-language", MeetingSamples.live { $0.nextLanguage = .init(locale: "es-ES", progress: 0.42) }),
            live("meetings-live-warning", MeetingSamples.live { $0.warning = microphoneWarning }),
            live("meetings-live-failed", MeetingSamples.live(status: .failed(message: L("O som do sistema parou de chegar", "The system sound stopped coming in")))),
            live("meetings-live-finishing", MeetingSamples.live(status: .finishing) { $0.record.meeting.endedAt = DemoData.now }),
        ]
    }

    // MARK: Images of a running meeting

    private static var images: [SnapshotScene] {
        func state(_ name: String, _ snapshots: LiveMeeting.Snapshots, keepsShots: Bool = false) -> SnapshotScene {
            live(name, MeetingSamples.live { live in
                live.snapshots = snapshots
                live.record.insights.removeAll(where: isMention)
                if !keepsShots { live.record.shots = [] }
            })
        }
        return [
            live("meetings-images-strip", MeetingSamples.live()) { _, live in live.shots.unfold() },
            live("meetings-images-full", MeetingSamples.live()) { _, live in if let shot = live.shots.all.last { live.shots.show(shot.id) } },
            // The transcript brought to the moment an image was shown.
            live("meetings-images-inline", MeetingSamples.live()) { _, live in live.go(to: 1238) },
            state("meetings-images-paused", .paused, keepsShots: true),
            state("meetings-images-off", .off),
            state("meetings-images-not-allowed", .notAllowed),
        ]
    }

    // MARK: Past

    private static var pasts: [SnapshotScene] {
        let id = MeetingSamples.pastID
        let route = NotchRoute.meetings(meeting: id)
        func past(_ name: String, control: SampleMeetingControl = SampleMeetingControl(), _ prepare: @escaping (PastMeetingModel) -> Void = { _ in }) -> SnapshotScene {
            scene(name, Stage(control: control, route: route, hasShots: true)) { model in
                model.receive(nil)
                if case .past(let past) = model.screen { prepare(past) }
            }
        }
        func loaded(_ name: String, _ prepare: @escaping (PastMeetingModel) -> Void) -> SnapshotScene {
            past(name) { past in
                Task {
                    await past.load()
                    prepare(past)
                }
            }
        }
        let answered = SampleMeetingControl(answer: L("Gravar o vídeo de demonstração hoje à tarde [23:21].", "Record the demo video this afternoon [23:21]."))
        return [
            past("meetings-past"),
            loaded("meetings-past-transcript") { $0.tab = .transcript },
            scene("meetings-past-found", Stage(route: route, hasShots: true)) {
                $0.receive(nil)
                $0.open(id, at: 1410, query: "beta")
            },
            loaded("meetings-past-images") { $0.tab = .images },
            loaded("meetings-past-image") { past in if let shot = past.shots.all.last { past.shots.show(shot.id) } },
            loaded("meetings-past-editing") { $0.beginEditing() },
            past("meetings-past-answered", control: answered) { $0.ask.ask(L("O que ficou para mim?", "What do I need to do?")) },
            scene("meetings-past-no-summary", Stage(route: .meetings(meeting: MeetingSamples.silentID))) { model in
                model.receive(nil)
                guard case .past(let past) = model.screen else { return }
                Task {
                    await past.load()
                    past.tab = .summary
                }
            },
            // In no calendar, although there were events that day.
            scene("meetings-past-loose", Stage(route: .meetings(meeting: MeetingSamples.silentID))) { $0.receive(nil) },
            scene("meetings-past-missing", Stage(route: .meetings(meeting: UUID()))),
        ]
    }

    // MARK: Projects

    /// Everything together, one project in use, one with nothing in it, and what one meeting says about its own.
    private static var projects: [SnapshotScene] {
        let control = SampleMeetingControl(places: MeetingSamples.places), launch = DemoData.launchProjectID, client = DemoData.clientProjectID
        let live = MeetingSamples.live()
        return [
            scene("meetings-projects", Stage(control: control, projects: .everything)),
            scene("meetings-project", Stage(control: control, projects: .one(launch))),
            scene("meetings-project-searching", Stage(control: control, projects: .one(launch))) { $0.list.query = "beta" },
            scene("meetings-project-empty", Stage(records: [], events: [], projects: .one(client))),
            scene("meetings-switcher", Stage(control: control, projects: .open)),
            // The meetings before it say another project than the one in use.
            scene("meetings-consent-project", Stage(control: control, projects: .one(client))) { model in
                model.receive(nil)
                Task {
                    await model.projects.reload()
                    model.ask(MeetingStartRequest(call: MeetingSamples.call))
                }
            },
            scene("meetings-live-project", Stage(control: SampleMeetingControl(current: live), route: liveRoute, projects: .one(launch))) { $0.receive(live) },
            scene("meetings-past-project", Stage(route: .meetings(meeting: MeetingSamples.pastID), projects: .everything)) { $0.receive(nil) },
        ]
    }

    // MARK: Closed notch

    private static var compacts: [SnapshotScene] {
        /// While a question is answered, when there is one.
        func compact(_ name: String, _ meeting: LiveMeeting, asking question: String? = nil) -> SnapshotScene {
            var services = AppServices.demo()
            let control = SampleMeetingControl(current: meeting, finishesAnswer: false), desk = MeetingsDesk()
            services.meetingControl = control
            if let question { desk.ask(about: meeting.record.meeting.id, control: control).ask(question) }
            return SnapshotScene(name, size: CGSize(width: 318, height: 32)) { [services] in
                HStack {
                    MeetingCompactLeading(services: services, desk: desk)
                    Spacer()
                    MeetingCompactTrailing(services: services, clock: MeetingSamples.clock)
                }
                .padding(.horizontal, NTheme.Space.m)
                .nocthlyEnvironment()
            }
        }
        return [
            compact("meetings-compact", MeetingSamples.live()),
            compact("meetings-compact-app", MeetingSamples.live { live in
                live.record.meeting.appName = "FaceTime"
                live.app = MeetingSamples.appCall.bundleID
            }),
            compact("meetings-compact-answering", MeetingSamples.live(), asking: L("O que perdi?", "What did I miss?")),
            compact("meetings-compact-warning", MeetingSamples.live { $0.warning = microphoneWarning }),
            compact("meetings-compact-stopped", MeetingSamples.live(status: .failed(message: ""))),
        ]
    }

    private static var microphoneWarning: MeetingWarning {
        MeetingWarning(L("Sem o microfone, só os outros são transcritos", "Without the microphone, only the others are transcribed"), permission: .microphone)
    }

    // MARK: Building

    /// How much of the projects a picture shows.
    private enum Projects: Equatable { case none, everything, one(UUID), open }

    private struct Stage {
        var control = SampleMeetingControl()
        var route = NotchRoute.meetings(meeting: nil)
        var records = MeetingSamples.history
        var events = MeetingSamples.events
        var permissions: [PermissionKind: PermissionStatus] = [:]
        var hasShots = false
        var isUnreadable = false
        var model = DemoModels.standard
        var projects = Projects.none
        var engine = TranscriptionEngineID.apple
        var keepsAudio = false
        var lastLanguage: String? = "pt-BR"
    }

    /// - Parameter extra: what the panel grows by.
    private static func scene(
        _ name: String, _ stage: Stage, view: AgendaView = .upcoming, adding extra: CGFloat = 0, prepare: (MeetingsModel) -> Void = { _ in }
    ) -> SnapshotScene {
        var services = AppServices.demo()
        services.meetingControl = stage.control
        services.meetings = stage.isUnreadable ? UnreadableMeetings() : repository(for: stage)
        services.calendar = DemoCalendar(stage.events)
        services.permissions = SamplePermissions(statuses: stage.permissions)

        let language = AppLanguage.current
        let settings = SettingsStore(fileURL: nil)
        // A new store goes back to the language of the system.
        settings.settings.general.language = language
        settings.settings.general.userName = "Alex"
        settings.settings.ai.models[.assistant] = stage.model
        settings.settings.meetings.engine = stage.engine
        settings.settings.meetings.keepsAudio = stage.keepsAudio
        settings.settings.meetings.lastLocale = stage.lastLanguage
        settings.settings.meetings.agenda = view

        let desk = services.projectDesk
        if case .one(let id) = stage.projects { desk.use(id) }

        let notch = NotchModel()
        notch.send(.open(stage.route))
        let model = MeetingsModel(
            services: services, notch: notch, settings: settings, clock: MeetingSamples.clock, desk: MeetingsDesk(), opensRunningMeeting: false
        )
        prepare(model)
        var size = NotchLayout.size(for: stage.route)
        size.height += extra
        return SnapshotScene(name, size: size) {
            MeetingsRootView(model: model)
                .environment(\.nShowsProjects, stage.projects == .open)
                .nocthlyEnvironment()
                .task { if stage.projects != .none { await desk.reload() } }
        }
    }

    private static func repository(for stage: Stage) -> DemoMeetings {
        var records = stage.records
        guard stage.hasShots, let index = records.firstIndex(where: { $0.meeting.id == MeetingSamples.pastID }) else { return DemoMeetings(records) }
        records[index].shots = MeetingSamples.shots(for: MeetingSamples.pastID)
        return DemoMeetings(records)
    }
}
