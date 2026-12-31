import Foundation
import NocthlyCore

/// Where a new meeting goes without asking: with the ones before it, or else into the project in use.
enum MeetingPlace {
    /// `nil` when it goes into none.
    static func project(for request: MeetingStartRequest, services: AppServices) async -> Project? {
        let desk = services.projectDesk
        guard desk.hasProjects else { return nil }
        let suggested = await services.meetingControl.suggestedProject(for: request.call, event: request.event)
        // An archived one takes nothing new.
        return desk.projects.first { $0.id == suggested } ?? desk.current
    }
}
