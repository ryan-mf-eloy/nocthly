import Foundation
import NocthlyCore

/// GitLab answers in pages of nodes, and keeps what a work item has inside its features.
enum GitLabMapper {
    static func plain(_ item: JSONValue) -> JSONValue {
        guard var object = item.objectValue else { return item }
        if let features = item.find("features") {
            object["assignees"] = features.find("assignees")?.find("assignees")
            object["labels"] = features.find("labels")?.find("labels")
            object["dueDate"] = features.find("startAndDueDate")?.find("dueDate")
        }
        // The newest one.
        object["pipeline"] = item.find("pipelines")?.items("nodes")?.first ?? object["pipeline"]
        return .object(object)
    }
}
