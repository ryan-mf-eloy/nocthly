import Foundation
import NocthlyCore

/// The words of what can be done on a widget.
nonisolated enum WidgetActionText {
    typealias Kind = WidgetAction.Kind

    /// A task gets done, an issue or a pull request of a repository is closed.
    private static func closes(_ serviceID: String?) -> Bool { serviceID == "github" || serviceID == "gitlab" }
    private static func isMail(_ action: WidgetAction) -> Bool { action.arguments["to"] != nil || action.arguments["replyToMessageId"] != nil }

    static func symbol(_ kind: Kind) -> String {
        switch kind {
        case .approve, .accept: "checkmark"
        case .requestChanges: "arrow.uturn.backward"
        case .comment: "text.bubble"
        case .merge: "arrow.triangle.merge"
        case .close: "checkmark.circle"
        case .reopen: "arrow.counterclockwise"
        case .rerun: "arrow.clockwise"
        case .assignToMe: "person.badge.plus"
        case .setStatus: "circle.lefthalf.filled"
        case .reply: "arrowshape.turn.up.left"
        case .archive: "archivebox"
        case .trash: "trash"
        case .maybe: "questionmark"
        case .decline: "xmark"
        }
    }

    /// On its button.
    static func label(_ kind: Kind, serviceID: String?) -> String {
        switch kind {
        case .approve: L("Aprovar", "Approve")
        case .requestChanges: L("Pedir mudanças", "Request changes")
        case .comment: L("Comentar", "Comment")
        case .merge: L("Mesclar", "Merge")
        case .close: closes(serviceID) ? L("Fechar", "Close") : L("Concluir", "Complete")
        case .reopen: L("Reabrir", "Reopen")
        case .rerun: L("Rodar CI de novo", "Run CI again")
        case .assignToMe: L("Atribuir a mim", "Assign to me")
        case .setStatus: L("Mudar status", "Change status")
        case .reply: L("Responder", "Reply")
        case .archive: L("Arquivar", "Archive")
        case .trash: L("Excluir", "Delete")
        case .accept: L("Sim", "Yes")
        case .maybe: L("Talvez", "Maybe")
        case .decline: L("Não", "No")
        }
    }

    /// What is about to happen, and to what.
    /// - Parameter title: what the widget calls the thing. Only used for what has no name of its own there.
    static func sentence(_ action: WidgetAction, title: String, serviceID: String?) -> String {
        let thing = action.name ?? "“\(title)”"
        return switch action.kind {
        case .approve: L("Aprovar \(thing)", "Approve \(thing)")
        case .requestChanges: L("Pedir mudanças em \(thing)", "Request changes on \(thing)")
        case .comment: L("Comentar em \(thing)", "Comment on \(thing)")
        case .merge: L("Mesclar \(thing)", "Merge \(thing)")
        case .close: closes(serviceID) ? L("Fechar \(thing)", "Close \(thing)") : L("Concluir \(thing)", "Complete \(thing)")
        case .reopen: L("Reabrir \(thing)", "Reopen \(thing)")
        case .rerun: L("Rodar de novo o que falhou em \(thing)", "Run again what failed in \(thing)")
        case .assignToMe: L("Atribuir \(thing) a você", "Assign \(thing) to you")
        case .setStatus: L("Mudar o status de \(thing)", "Change the status of \(thing)")
        case .reply: isMail(action) ? L("Rascunho de resposta", "Draft a reply") : L("Responder nesta conversa", "Reply in this thread")
        case .archive: L("Arquivar \(thing)", "Archive \(thing)")
        case .trash: L("Mover \(thing) para a lixeira", "Move \(thing) to the trash")
        case .accept: L("Responder “sim” a \(thing)", "Say yes to \(thing)")
        case .maybe: L("Responder “talvez” a \(thing)", "Say maybe to \(thing)")
        case .decline: L("Responder “não” a \(thing)", "Say no to \(thing)")
        }
    }

    /// What else goes, as it goes. The account is told beside it.
    static func facts(_ action: WidgetAction) -> [String] {
        let arguments = action.arguments
        switch action.kind {
        case .merge, .approve, .requestChanges:
            return (arguments["expectedHeadSha"] ?? arguments["commitID"])?.stringValue.map { ["commit \($0.prefix(7))"] } ?? []
        case .rerun:
            return arguments["run_id"].flatMap { $0.intValue.map(String.init) ?? $0.stringValue }.map { [L("execução \($0)", "run \($0)")] } ?? []
        case .reply:
            let people = arguments["to"]?.arrayValue?.compactMap(\.stringValue) ?? []
            let subject = arguments["subject"]?.stringValue ?? ""
            return (people.isEmpty ? [] : [L("para \(people.joined(separator: ", "))", "to \(people.joined(separator: ", "))")]) + (subject.isEmpty ? [] : [subject])
        case .accept, .maybe, .decline:
            guard let calendar = arguments["calendarId"]?.stringValue, calendar != "primary" else { return [] }
            return [calendar]
        case .assignToMe:
            // The list replaces the one that is there. Some services only have numbers for people.
            let people = (arguments["assignees"]?.arrayValue ?? []).compactMap(\.stringValue).filter { $0.contains(where: \.isLetter) }
            return people.count > 1 ? [L("responsáveis: \(people.joined(separator: ", "))", "assignees: \(people.joined(separator: ", "))")] : []
        case .comment, .close, .reopen, .setStatus, .archive, .trash: return []
        }
    }

    /// On the button that makes it happen.
    static func confirmation(_ action: WidgetAction, serviceID: String?) -> String {
        switch action.kind {
        case .reply: isMail(action) ? L("Salvar rascunho", "Save draft") : L("Enviar", "Send")
        case .setStatus: L("Mudar", "Change")
        case .assignToMe: L("Atribuir", "Assign")
        case .rerun: L("Rodar", "Run")
        case .accept: L("Responder sim", "Say yes")
        case .maybe: L("Responder talvez", "Say maybe")
        case .decline: L("Responder não", "Say no")
        case .approve, .requestChanges, .comment, .merge, .close, .reopen, .archive, .trash: label(action.kind, serviceID: serviceID)
        }
    }

    static func placeholder(_ kind: Kind) -> String {
        switch kind {
        case .approve: L("Comentário, se quiser", "A comment, if you like")
        case .requestChanges: L("O que precisa mudar", "What needs to change")
        case .reply: L("Escreva a resposta", "Write your reply")
        default: L("Escreva o comentário", "Write your comment")
        }
    }

    static func choice(_ option: WidgetAction.Option, for kind: Kind) -> String {
        guard kind == .merge else { return option.title }
        return switch option.id {
        case "squash": L("Squash", "Squash")
        case "rebase": L("Rebase", "Rebase")
        case "merge": L("Merge commit", "Merge commit")
        default: option.title
        }
    }

    /// What came of it.
    static func result(_ deed: WidgetDeed, serviceID: String?) -> String {
        switch deed.action.kind {
        case .approve: L("Aprovado", "Approved")
        case .requestChanges: L("Mudanças pedidas", "Changes requested")
        case .comment: L("Comentado", "Commented")
        case .merge: L("Mesclado", "Merged")
        case .close: closes(serviceID) ? L("Fechado", "Closed") : L("Concluído", "Completed")
        case .reopen: L("Reaberto", "Reopened")
        case .rerun: L("CI rodando de novo", "CI is running again")
        case .assignToMe: L("Atribuído a você", "Assigned to you")
        case .setStatus: deed.said.map { L("Agora em \($0)", "Now \($0)") } ?? L("Status mudado", "Status changed")
        case .reply: isMail(deed.action) ? L("Rascunho salvo", "Draft saved") : L("Enviado", "Sent")
        case .archive: L("Arquivado", "Archived")
        case .trash: L("Na lixeira", "In the trash")
        case .accept: L("Você vai", "You are going")
        case .maybe: L("Talvez você vá", "You may go")
        case .decline: L("Você não vai", "You are not going")
        }
    }

    static func reply(_ reply: EventReply) -> String {
        switch reply {
        case .pending: L("Convite", "Invitation")
        case .accepted: L("Você vai", "You are going")
        case .tentative: L("Talvez você vá", "You may go")
        case .declined: L("Você não vai", "You are not going")
        }
    }

    /// Two or three at hand and the others in a menu, which is never there for a single one.
    static func split(_ actions: [WidgetAction]) -> (atHand: [WidgetAction], more: [WidgetAction]) {
        let count = actions.count <= 3 ? actions.count : actions.count == 4 ? 2 : 3
        return (Array(actions.prefix(count)), Array(actions.dropFirst(count)))
    }
}
