import Foundation
import NocthlyCore
import Observation

/// The insights of one meeting and what the person does with them.
@Observable
final class InsightsModel {
    let meetingID: UUID
    /// What the service or the repository says.
    private var stored: [MeetingInsight] = []
    /// Ticks made here that did not come back from there yet.
    private var chosen: [UUID: Bool] = [:]
    private(set) var remindersInProgress: Set<UUID> = []
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let desk: MeetingsDesk
    @ObservationIgnored private let notify: (Notice) -> Void

    init(meetingID: UUID, services: AppServices, desk: MeetingsDesk, notify: @escaping (Notice) -> Void) {
        self.meetingID = meetingID
        self.services = services
        self.desk = desk
        self.notify = notify
    }

    var all: [MeetingInsight] {
        guard !chosen.isEmpty else { return stored }
        return stored.map { insight in
            var insight = insight
            insight.isDone = chosen[insight.id] ?? insight.isDone
            return insight
        }
    }

    /// What is worth a line: everything but the calls to the person, which have a place of their own, and what was put aside.
    func found(_ kinds: Set<MeetingInsight.Kind>) -> [MeetingInsight] {
        all.filter { kinds.contains($0.kind) && !$0.isDismissed && !desk.dismissedInsights.contains($0.id) }
    }

    /// Everybody's questions to the person, the latest first.
    var calls: [MeetingInsight] { all.filter { $0.kind == .mention }.sorted { $0.time > $1.time } }

    func receive(_ insights: [MeetingInsight]) {
        guard insights != stored else { return }
        stored = insights
        for insight in insights where chosen[insight.id] == insight.isDone { chosen[insight.id] = nil }
    }

    func setDone(_ isDone: Bool, for id: UUID) async {
        guard var insight = all.first(where: { $0.id == id }), insight.isDone != isDone else { return }
        chosen[id] = isDone
        insight.isDone = isDone
        do {
            try await services.meetings.save(insight, in: meetingID)
        } catch {
            chosen[id] = nil
            notify(.failure(error.localizedDescription))
        }
    }

    /// Takes a finding away. There is no deleting: it is stored as done, so that nothing counts it as open.
    func dismiss(_ insight: MeetingInsight) async {
        let wasDone = insight.isDone
        desk.dismiss(insight.id)
        await setDone(true, for: insight.id)
        notify(.undoable(L("Removido da lista", "Removed from the list"), symbol: "minus.circle", undo: { [weak self] in
            guard let self else { return }
            desk.bringBack(insight.id)
            Task { await self.setDone(wasDone, for: insight.id) }
        }))
    }

    // MARK: Reminders

    func hasReminder(_ id: UUID) -> Bool { desk.remindedInsights.contains(id) }

    func remind(_ insight: MeetingInsight, meetingTitle: String) async {
        guard !hasReminder(insight.id), remindersInProgress.insert(insight.id).inserted else { return }
        defer { remindersInProgress.remove(insight.id) }
        do {
            try await services.calendar.addReminder(
                title: insight.text, notes: Self.reminderNotes(for: insight, meetingTitle: meetingTitle), due: nil
            )
            desk.didRemind(insight.id)
            notify(.done(L("Tarefa criada nos Lembretes", "Added to Reminders")))
        } catch {
            if await services.permissions.status(of: .reminders) == .granted {
                notify(.failure(error.localizedDescription))
            } else {
                notify(.missing(error.localizedDescription, button: L("Permitir", "Allow")) { [weak self, services] in
                    if await services.permissionCenter.ask(.reminders) { await self?.remind(insight, meetingTitle: meetingTitle) }
                })
            }
        }
    }

    nonisolated static func reminderNotes(for insight: MeetingInsight, meetingTitle: String) -> String {
        let place = L("Da reunião “\(meetingTitle)”, em \(MeetingText.stamp(insight.time)).", "From “\(meetingTitle)”, at \(MeetingText.stamp(insight.time)).")
        guard let owner = insight.owner, !owner.isEmpty else { return place }
        return place + "\n" + L("Responsável: \(owner)", "Owner: \(owner)")
    }
}
