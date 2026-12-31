import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

/// Every state of the meetings area at its real size, with a fixed clock.
public enum MeetingsScenes {
    public static func all() -> [SnapshotScene] { lists + consents + lives + pasts + compacts }

    // MARK: List

    private static var lists: [SnapshotScene] {
        [
            scene("meetings-list", Stage()),
            scene("meetings-list-detected", Stage(control: SampleMeetingControl(call: MeetingSamples.call))),
            scene("meetings-list-live", Stage(control: SampleMeetingControl(current: MeetingSamples.live()))),
            scene("meetings-search", Stage()) { $0.list.query = "beta" },
            scene("meetings-search-empty", Stage()) { $0.list.query = L("orçamento", "budget") },
            scene("meetings-empty", Stage(records: [], hasAgenda: false)),
            scene("meetings-error", Stage(isUnreadable: true)),
        ]
    }

    // MARK: Consent

    private static var consents: [SnapshotScene] {
        func ask(_ model: MeetingsModel, isTold: Bool) {
            model.receive(nil)
            model.ask(MeetingStartRequest(call: MeetingSamples.call))
            if case .consent(let consent) = model.screen { consent.hasToldParticipants = isTold }
        }
        return [
            scene("meetings-consent", Stage()) { ask($0, isTold: false) },
            scene("meetings-consent-ready", Stage()) { ask($0, isTold: true) },
        ]
    }

    // MARK: Live

    private static var lives: [SnapshotScene] {
        let id = DemoData.meetingID
        let route = NotchRoute.meetings(meeting: id)
        func live(_ name: String, _ meeting: LiveMeeting, userName: String = "Alex") -> SnapshotScene {
            scene(name, Stage(control: SampleMeetingControl(current: meeting), route: route, userName: userName))
        }
        func empty(_ status: LiveMeeting.Status) -> LiveMeeting {
            MeetingSamples.live(status: status) {
                $0.record.segments = []
                $0.record.insights = []
                $0.volatile = [:]
            }
        }
        let answering = SampleMeetingControl(
            current: MeetingSamples.live { $0.record.insights.removeAll { $0.kind == .mention } },
            answer: L("Vocês mantiveram o lançamento na quinta [20:36] e deixaram o painel para a próxima versão. Falta decidir quem", "You kept the launch on Thursday [20:36] and moved the dashboard to the next version. Still open: who"),
            finishesAnswer: false
        )
        return [
            live("meetings-live", MeetingSamples.live()),
            live("meetings-live-called", MeetingSamples.live { live in
                for index in live.record.insights.indices where live.record.insights[index].kind == .mention { live.record.insights[index].detail = nil }
            }),
            scene("meetings-live-asking", Stage(control: answering, route: route)) {
                $0.desk.ask(about: id, control: answering).ask(L("O que perdi?", "What did I miss?"))
            },
            live("meetings-live-downloading", empty(.preparing(progress: 0.42))),
            live("meetings-live-starting", empty(.preparing(progress: nil))),
            live("meetings-live-silent", empty(.listening)),
            live("meetings-live-unanswered", MeetingSamples.live { live in
                for index in live.record.insights.indices where live.record.insights[index].kind == .mention {
                    live.record.insights[index].detail = nil
                    live.unanswered.insert(live.record.insights[index].id)
                }
            }),
            live("meetings-live-warning", MeetingSamples.live { $0.warning = microphoneWarning }),
            live("meetings-live-failed", MeetingSamples.live(status: .failed(message: L("O som do sistema parou de chegar.", "The system sound stopped coming in.")))),
            live("meetings-live-finishing", MeetingSamples.live(status: .finishing) { $0.record.meeting.endedAt = DemoData.now }),
            live("meetings-live-no-name", MeetingSamples.live(), userName: ""),
        ]
    }

    // MARK: Past

    private static var pasts: [SnapshotScene] {
        let id = MeetingSamples.pastID
        let route = NotchRoute.meetings(meeting: id)
        func past(_ name: String, _ prepare: @escaping (PastMeetingModel) -> Void) -> SnapshotScene {
            scene(name, Stage(route: route, hasShots: true)) { model in
                model.receive(nil)
                if case .past(let past) = model.screen { prepare(past) }
            }
        }
        let answered = SampleMeetingControl(answer: L("Gravar o vídeo de demonstração hoje à tarde [23:21].", "Record the demo video this afternoon [23:21]."))
        return [
            past("meetings-past") { _ in },
            past("meetings-past-images") { $0.tab = .images },
            past("meetings-past-editing") { past in
                Task {
                    await past.load()
                    past.beginEditing()
                }
            },
            scene("meetings-past-transcript", Stage(route: route, hasShots: true)) {
                $0.receive(nil)
                $0.open(id, at: 1410, query: "beta")
            },
            scene("meetings-past-answered", Stage(control: answered, route: route)) {
                $0.desk.ask(about: id, control: answered).ask(L("O que ficou para mim?", "What do I need to do?"))
            },
            scene("meetings-past-no-summary", Stage(route: .meetings(meeting: MeetingSamples.silentID))) { model in
                model.receive(nil)
                guard case .past(let past) = model.screen else { return }
                Task {
                    await past.load()
                    past.tab = .summary
                }
            },
            scene("meetings-past-missing", Stage(route: .meetings(meeting: UUID()))),
        ]
    }

    // MARK: Closed notch

    private static var compacts: [SnapshotScene] {
        func compact(_ name: String, _ meeting: LiveMeeting) -> SnapshotScene {
            var services = AppServices.demo()
            services.meetingControl = SampleMeetingControl(current: meeting)
            return SnapshotScene(name, size: CGSize(width: 318, height: 32)) { [services] in
                HStack {
                    MeetingCompactLeading(services: services)
                    Spacer()
                    MeetingCompactTrailing(services: services, clock: MeetingSamples.clock)
                }
                .padding(.horizontal, NTheme.Space.m)
                .nocthlyEnvironment()
            }
        }
        return [
            compact("meetings-compact", MeetingSamples.live()),
            compact("meetings-compact-warning", MeetingSamples.live { $0.warning = microphoneWarning }),
            compact("meetings-compact-stopped", MeetingSamples.live(status: .failed(message: ""))),
        ]
    }

    private static var microphoneWarning: MeetingWarning {
        MeetingWarning(L("O microfone não está liberado. Só os outros estão sendo transcritos.", "The microphone is not allowed. Only the others are being transcribed."), permission: .microphone)
    }

    // MARK: Building

    private struct Stage {
        var control = SampleMeetingControl()
        var route = NotchRoute.meetings(meeting: nil)
        var records = MeetingSamples.history
        var hasAgenda = true
        var hasShots = false
        var isUnreadable = false
        var userName = "Alex"
    }

    private static func scene(_ name: String, _ stage: Stage, prepare: (MeetingsModel) -> Void = { _ in }) -> SnapshotScene {
        var services = AppServices.demo(isEmpty: !stage.hasAgenda)
        services.meetingControl = stage.control
        services.meetings = stage.isUnreadable ? UnreadableMeetings() : repository(for: stage)

        let language = AppLanguage.current
        let settings = SettingsStore(fileURL: nil)
        // A new store goes back to the language of the system.
        settings.settings.general.language = language
        settings.settings.general.userName = stage.userName
        settings.settings.ai.models[.assistant] = ModelRef(backend: .anthropicAPI, model: "smart")

        let notch = NotchModel()
        notch.send(.open(stage.route))
        let model = MeetingsModel(
            services: services, notch: notch, settings: settings, clock: MeetingSamples.clock, desk: MeetingsDesk(), opensRunningMeeting: false
        )
        prepare(model)
        return SnapshotScene(name, size: NotchLayout.size(for: stage.route)) {
            MeetingsRootView(model: model).nocthlyEnvironment()
        }
    }

    private static func repository(for stage: Stage) -> DemoMeetings {
        var records = stage.records
        let repository = DemoMeetings(records)
        guard stage.hasShots, let index = records.firstIndex(where: { $0.meeting.id == MeetingSamples.pastID }) else { return repository }
        records[index].shots = MeetingSamples.shots(for: MeetingSamples.pastID, in: repository)
        return DemoMeetings(records)
    }
}
