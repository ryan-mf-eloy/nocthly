import Foundation
import NocthlyCore
import NocthlyDesign

extension ConnectionsModel {
    // MARK: What is shown

    var hiddenCalendars: Set<String> { Set(settings.settings.calendars.hidden) }

    func toggle(_ calendar: CalendarAccount.Item) {
        var hidden = settings.settings.calendars.hidden
        if hidden.contains(calendar.id) { hidden.removeAll { $0 == calendar.id } } else { hidden.append(calendar.id) }
        settings.settings.calendars.hidden = hidden
    }

    // MARK: Adding

    /// Without the permission the account would arrive and nobody here would see it.
    func addFromMac() {
        guard let desk = services.calendarDesk else { return }
        Task { [services] in
            guard await services.permissionCenter.ask(.calendar) else { return }
            desk.addToMac { services.system.open($0) }
        }
    }

    func copyApprovalPage(for route: CalendarAccount.Route) {
        guard let page = services.calendarDesk?.approvalPage(for: route) else { return }
        services.system.copyToClipboard(page.absoluteString)
        toast = NToastItem(L("Link copiado. Mande a quem cuida das contas da empresa.", "Link copied. Send it to whoever runs the company's accounts."), symbol: "link")
    }

    // MARK: Calendars that somebody shares

    /// Google only lists the calendars the person subscribed to, and reads the others by their address.
    /// - Returns: why it could not be added.
    func add(calendar address: String, to account: CalendarAccount) async -> String? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let desk = services.calendarDesk, !address.isEmpty else { return nil }
        guard !account.calendars.contains(where: { $0.id == "\(account.id)/\(address)" }) else { return L("Ela já está aqui.", "It is already here.") }
        do { try await desk.check(calendar: address, of: account) } catch {
            return Task.isCancelled ? nil : L("O Google não deixou ler esta agenda. Confira o endereço e se ela foi compartilhada com você.",
                "Google did not allow reading this calendar. Check the address and whether it was shared with you.")
        }
        settings.settings.calendars.added[account.id, default: []].append(address)
        await desk.readAgain(account)
        return nil
    }

    func takeAway(_ calendar: CalendarAccount.Item, from account: CalendarAccount) {
        settings.settings.calendars.added[account.id]?.removeAll { "\(account.id)/\($0)" == calendar.id }
        settings.settings.calendars.hidden.removeAll { $0 == calendar.id }
        Task { await services.calendarDesk?.readAgain(account) }
    }

    // MARK: Leaving

    func askToRemove(_ account: CalendarAccount) {
        leavingAccount = account
        isAsking = true
    }

    func remove(_ account: CalendarAccount) {
        guard let desk = services.calendarDesk else { return }
        Task {
            do {
                try await desk.remove(account)
                let ids = Set(account.calendars.map(\.id))
                if !ids.isDisjoint(with: hiddenCalendars) { settings.settings.calendars.hidden.removeAll(where: ids.contains) }
                settings.settings.calendars.added[account.id] = nil
            } catch {
                toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
            }
        }
    }

    /// Again with the person, or only one more try when nothing is asked of them.
    func retry(_ account: CalendarAccount) {
        guard let desk = services.calendarDesk else { return }
        if account.route == .google || CalendarWords.needsSignIn(account) {
            desk.signIn(account.route, again: account.id)
        } else {
            Task { await desk.look() }
        }
    }
}

nonisolated enum CalendarWords {
    static func service(_ id: String?) -> String? {
        switch id {
        case "google-calendar": "Google"
        case "outlook": "Outlook"
        case "icloud": "iCloud"
        default: nil
        }
    }

    /// The name of its service, and who it belongs to when that says something more.
    static func names(of account: CalendarAccount) -> (title: String, detail: String?) {
        guard let service = service(account.serviceID) else { return (account.name, nil) }
        return (service, account.name.lowercased() == service.lowercased() ? nil : account.name)
    }

    static func needsSignIn(_ account: CalendarAccount) -> Bool {
        guard account.route != .mac, let problem = account.problem else { return false }
        return Trouble(problem) == .signIn
    }
}
