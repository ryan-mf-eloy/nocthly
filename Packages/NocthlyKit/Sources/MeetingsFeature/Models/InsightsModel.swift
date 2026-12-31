import Foundation
import NocthlyCore
import NocthlyDesign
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
    @ObservationIgnored private let notify: (NToastItem) -> Void

    init(meetingID: UUID, services: AppServices, desk: MeetingsDesk, notify: @escaping (NToastItem) -> Void) {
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
            let permissions = services.permissions
            if await permissions.status(of: .reminders) == .granted {
                notify(.failure(error.localizedDescription))
            } else {
                notify(.missing(error.localizedDescription, button: L("Abrir Ajustes", "Open Settings")) {
                    await permissions.openSettings(for: .reminders)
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
