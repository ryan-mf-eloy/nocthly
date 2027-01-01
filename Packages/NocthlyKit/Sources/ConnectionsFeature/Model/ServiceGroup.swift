import Foundation
import NocthlyCore

/// One line of what is connected: a service with every account of it, or a server that is not in the catalogue.
struct ServiceGroup: Identifiable, Equatable {
    let id: String
    let entry: CatalogEntry?
    var accounts: [ConnectionState]

    /// The connection, when there is nothing to tell apart.
    var only: ConnectionState? { accounts.count == 1 ? accounts.first : nil }
    var name: String { entry?.title ?? accounts.first?.config.name ?? "" }
}

/// What the arrow keys go through in the list.
enum ListItem: Hashable {
    case calendars
    case service(String)
    case account(UUID)
    /// Adding an account to a service, from its line.
    case another(String)
    case offer(String)
}

/// The list: what is in each tab, what is open and what the arrow keys are on.
extension ConnectionsModel {
    enum Tab: Hashable { case connected, add }

    /// Whoever has nothing connected starts where there is something to do.
    var tab: Tab {
        get { chosenTab ?? (states?.isEmpty == true ? .add : .connected) }
        set {
            chosenTab = newValue
            cursor = nil
        }
    }

    var isSearching: Bool { !words.isEmpty }
    private var words: [Substring] { search.split(whereSeparator: \.isWhitespace) }

    private func matches(_ texts: [String?]) -> Bool {
        words.allSatisfy { word in texts.contains { $0?.localizedStandardContains(word) == true } }
    }

    /// What is connected, by service. What waits for the person comes first.
    var groups: [ServiceGroup] {
        var groups: [ServiceGroup] = []
        for state in states ?? [] {
            let entry = service(of: state.config)
            if let entry, let index = groups.firstIndex(where: { $0.id == entry.id }) {
                groups[index].accounts.append(state)
            } else {
                groups.append(ServiceGroup(id: entry?.id ?? state.id.uuidString, entry: entry, accounts: [state]))
            }
        }
        let needsPerson = { (group: ServiceGroup) in group.accounts.contains { self.needing.contains($0.id) } }
        return groups.filter(needsPerson) + groups.filter { !needsPerson($0) }
    }

    /// The groups in sight. A search looks at both tabs at once.
    var shownGroups: [ServiceGroup] {
        guard isSearching else { return tab == .connected ? groups : [] }
        return groups.filter { group in
            matches([group.name, group.entry?.name, group.entry.map(ConnectionWords.shortName), group.entry?.summary.text]
                + group.accounts.flatMap { [$0.config.name, $0.config.account] })
        }
    }

    /// The services in sight that can be added. One that is connected is there for another account of it, except in a search,
    /// where its line is right above.
    var shownOffers: [CatalogEntry] {
        // Where the calendars have a sign-in of their own, their line is the one way to it.
        let offers = catalog.filter { $0.id != "google-calendar" || services.calendarDesk?.routes.contains(.google) != true }
        guard isSearching else { return tab == .add ? offers : [] }
        return offers.filter { accounts(of: $0).isEmpty && matches([$0.name, ConnectionWords.shortName($0), $0.summary.text]) }
    }

    /// Some row of the list has an arrow, and the others keep a place for it.
    var hasArrows: Bool { shownGroups.contains(where: canOpen) }

    // MARK: The calendars

    /// Some account has one, or is on its way.
    var hasCalendars: Bool {
        guard let desk = services.calendarDesk else { return false }
        return desk.accounts?.isEmpty == false || desk.isAdding
    }

    /// The line that leads to them. With none it is one more thing to add.
    var showsCalendars: Bool {
        guard let desk = services.calendarDesk else { return false }
        if isSearching {
            return matches([L("Agendas", "Calendars"), L("Agenda", "Calendar"), "Google", "Outlook"] + (desk.accounts ?? []).map(\.name))
        }
        return tab == .add || hasCalendars
    }

    /// Who is connected to a service of the catalogue.
    func accounts(of entry: CatalogEntry) -> [ConnectionState] { (states ?? []).filter { service(of: $0.config) == entry } }

    /// What runs on this Mac is one: another account of it would be the same thing again. Except one for each vault.
    func takesAnother(_ entry: CatalogEntry) -> Bool {
        guard !entry.isPerVault, case .http(let url) = entry.transport else { return true }
        return !PasteReader.isLocal(url.host?.lowercased() ?? "")
    }

    // MARK: Opening in place

    func canOpen(_ group: ServiceGroup) -> Bool { group.accounts.count > 1 || group.entry.map(takesAnother) == true }

    func isOpen(_ group: ServiceGroup) -> Bool {
        canOpen(group) && (opened.contains(group.id) || isSearching && group.accounts.count > 1)
    }

    func toggle(_ group: ServiceGroup) {
        // A search keeps the services with many accounts open.
        guard !(isSearching && group.accounts.count > 1) else { return }
        if opened.remove(group.id) == nil { opened.insert(group.id) }
    }

    /// A click on the line of a service. With one account there is nothing to choose.
    func press(_ group: ServiceGroup) {
        if let only = group.only { go(to: .detail(only.id)) } else { toggle(group) }
    }

    // MARK: The arrow keys

    private var map: CursorMap<ListItem> {
        let calendars = showsCalendars ? [ListItem.calendars] : []
        return CursorMap([
            .init(items: hasCalendars ? calendars : []),
            .init(items: shownGroups.flatMap { group -> [ListItem] in
                guard isOpen(group) else { return [.service(group.id)] }
                return [.service(group.id)] + group.accounts.map { .account($0.id) }
                    + (group.entry.map(takesAnother) == true ? [.another(group.id)] : [])
            }),
            .init(items: hasCalendars ? [] : calendars),
            .init(items: shownOffers.map { .offer($0.id) }, columns: CatalogGrid.columns(shownOffers.count)),
        ])
    }

    /// Sideways opens and closes a service, as in any list that does.
    func move(_ direction: CursorMap<ListItem>.Direction) {
        switch (cursor, direction) {
        case (.service(let id), .left), (.service(let id), .right):
            guard let group = shownGroups.first(where: { $0.id == id }), canOpen(group), isOpen(group) == (direction == .left) else { return }
            toggle(group)
        case (.account(let id), .left):
            if let group = shownGroups.first(where: { $0.accounts.contains { $0.id == id } }) { cursor = .service(group.id) }
        case (.another(let id), .left):
            cursor = .service(id)
        default:
            cursor = map.next(from: cursor, direction)
        }
    }

    /// Return. In a search the first thing found is as good as chosen.
    /// - Returns: whether there was something to do.
    @discardableResult
    func activate() -> Bool {
        guard let item = cursor ?? (isSearching ? firstFound : nil) else { return false }
        let wasFinding = isFinding
        switch item {
        case .calendars: go(to: .calendars)
        case .service(let id): if let group = shownGroups.first(where: { $0.id == id }) { press(group) }
        case .account(let id): go(to: .detail(id))
        case .another(let id), .offer(let id): if let entry = entry(id) { open(entry) }
        }
        // The arrow keys go on from here. Only the field of the search is done with the keyboard.
        if wasFinding { notch.returnKeyboard() }
        return true
    }

    /// A service that is open already has nothing to do by itself: its first account does.
    private var firstFound: ListItem? {
        map.sections.lazy.flatMap(\.items).first { item in
            guard case .service(let id) = item, let group = shownGroups.first(where: { $0.id == id }) else { return true }
            return group.only != nil || !isOpen(group)
        }
    }
}
