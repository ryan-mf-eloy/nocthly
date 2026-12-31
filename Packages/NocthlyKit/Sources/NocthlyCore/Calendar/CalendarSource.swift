import Foundation

/// One place that events come from: an account that was signed in to here, or the whole Mac.
public protocol CalendarSource: Sendable {
    /// The `id` of its account, or a name of its own when it has many.
    var id: String { get }
    /// How long an answer is as good as a new one. Zero when asking again costs nothing.
    var freshness: Duration { get }
    func accounts() async -> [CalendarAccount]
    /// Every event that touches the period, also the ones the person declined.
    /// - Parameter hidden: calendars that need not be asked for.
    func events(from start: Date, to end: Date, hidden: Set<String>) async throws -> [CalendarEvent]
    func reply(_ reply: EventReply, to event: CalendarEvent) async throws
    /// - Parameter calendarID: `CalendarAccount.Item.id`. `nil` is the main one.
    func create(_ draft: CalendarDraft, in calendarID: String?) async throws -> CalendarEvent
}

extension CalendarSource {
    public func create(_ draft: CalendarDraft, in calendarID: String?) async throws -> CalendarEvent { throw CocoaError(.featureUnsupported) }
}

/// Sources that come and go, as accounts do.
public protocol CalendarSources: Sendable {
    func sources() async -> [any CalendarSource]
    /// Asks for what is new now. `changes()` tells what came.
    func refresh() async
    /// The list is another one, or the events of one of them.
    func changes() -> AsyncStream<Void>
}

extension CalendarSources {
    public func refresh() async {}
}

public enum CalendarFailure: LocalizedError, Hashable, Sendable {
    /// The account of the event is not connected any more.
    case accountGone
    case tooSlow
    /// The answer to a new event did not come. It may be there, with its invitations sent.
    case unconfirmed
    /// No account can take a new event.
    case nowhereToCreate
    /// The accounts of the Mac cannot invite anybody.
    case cannotInvite
    case noSuchCalendar(String)

    public var errorDescription: String? {
        switch self {
        case .accountGone: L("A conta deste evento não está mais conectada.", "The account of this event is no longer connected.")
        case .tooSlow: L("A agenda demorou demais para responder.", "The calendar took too long to answer.")
        case .unconfirmed:
            L("A agenda não confirmou. O evento pode ter sido criado: confira antes de tentar de novo.",
              "The calendar did not confirm. The event may have been created: check before trying again.")
        case .nowhereToCreate:
            L("Nenhuma agenda conectada. Conecte uma em Conexões.", "No calendar is connected. Connect one in Connections.")
        case .cannotInvite:
            L("As contas do Mac não deixam um app convidar pessoas. Entre com o Google ou o Outlook em Conexões, ou crie o evento sem convidados.",
              "The accounts of the Mac do not let an app invite people. Sign in to Google or Outlook in Connections, or create it without guests.")
        case .noSuchCalendar(let name): L("Não há uma agenda chamada “\(name)”.", "There is no calendar called “\(name)”.")
        }
    }
}
