import NocthlyCore
import NocthlyDesign
import SwiftUI

/// How another account comes in: the ways, or what is going on with the one that was chosen.
struct CalendarAdding: View {
    let model: ConnectionsModel
    let desk: CalendarDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch desk.phase {
            case .idle: ways
            case .inSettings: inSettings
            case .signingIn(let route): signingIn(route)
            case .arrived(let account): arrived(account)
            case .nothingCame: nothingCame
            case .failed(let route, let failure): failed(route, failure)
            }
        }
        .transition(.opacity)
        .id(step)
    }

    /// One step fades into the next.
    private var step: String {
        switch desk.phase {
        case .idle: "ways"
        case .inSettings: "settings"
        case .signingIn: "browser"
        case .arrived: "arrived"
        case .nothingCame, .failed: "failed"
        }
    }

    // MARK: The ways

    @ViewBuilder
    private var ways: some View {
        if desk.accounts?.isEmpty == false { NSectionHeader(L("Adicionar", "Add")).padding(.bottom, 2) }
        ForEach(desk.routes, id: \.self) { route in
            Way(title: CalendarWords.service(Self.service(of: route)) ?? "", place: L("no navegador", "in the browser")) {
                desk.signIn(route)
            } mark: {
                ServiceIcon(id: Self.service(of: route), name: "", size: 20)
            }
        }
        Way(title: desk.routes.isEmpty ? L("Google ou Outlook", "Google or Outlook") : L("Conta do Mac", "Account of the Mac"),
            place: L("nos Ajustes do Mac", "in Mac settings")) {
            model.addFromMac()
        } mark: {
            if desk.routes.isEmpty {
                HStack(spacing: 6) {
                    ServiceIcon(id: "google-calendar", name: "", size: 20)
                    ServiceIcon(id: "outlook", name: "", size: 20)
                }
            } else {
                Image(systemName: "laptopcomputer").font(NTheme.Fonts.symbol(15)).foregroundStyle(NTheme.textSecondary).frame(width: 20)
            }
        }
    }

    static func service(of route: CalendarAccount.Route) -> String {
        switch route {
        case .google: "google-calendar"
        case .outlook: "outlook"
        case .mac: "calendar"
        }
    }

    // MARK: What is going on

    private var inSettings: some View {
        Step(title: L("Entre na conta nos Ajustes do Mac", "Sign in to the account in Mac settings"), isWorking: true) {
            Self.advice
        } mark: {
            NSpinner(size: 16, color: NTheme.textSecondary)
        } actions: {
            NButton(L("Abrir de novo", "Open again"), kind: .ghost) { model.addFromMac() }
            NButton(L("Cancelar", "Cancel")) { desk.stop() }
        }
    }

    /// The one thing to tick, as it looks there.
    private static var advice: some View {
        HStack(spacing: 5) {
            Text(L("Google ou Microsoft Exchange, com", "Google or Microsoft Exchange, with"))
            Image(systemName: "calendar").font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textPrimary).accessibilityHidden(true)
            Text(L("Calendários", "Calendars")).foregroundStyle(NTheme.textPrimary)
            Text(L("ligado", "on"))
        }
        .accessibilityElement(children: .combine)
    }

    private func signingIn(_ route: CalendarAccount.Route) -> some View {
        Step(title: L("Continue no navegador", "Continue in the browser"), isWorking: true) {
            if desk.approvalPage(for: route) != nil {
                Text(L("A empresa pede aprovação? Mande o link a quem cuida das contas.", "The company asks for approval? Send the link to whoever runs its accounts."))
            }
        } mark: {
            ServiceIcon(id: Self.service(of: route), name: CalendarWords.service(Self.service(of: route)) ?? "", size: 20)
        } actions: {
            approval(route, kind: .ghost)
            NButton(L("Cancelar", "Cancel")) { desk.stop() }
        }
    }

    @ViewBuilder
    private func approval(_ route: CalendarAccount.Route, kind: NButton.Kind) -> some View {
        if desk.approvalPage(for: route) != nil {
            NButton(L("Copiar link", "Copy link"), symbol: "link", kind: kind) { model.copyApprovalPage(for: route) }
                .accessibilityHint(L("A página em que a empresa libera o Nocthly", "The page where the company allows Nocthly"))
        }
    }

    private func arrived(_ account: CalendarAccount) -> some View {
        let (title, detail) = CalendarWords.names(of: account)
        return Step(title: title) {
            Text(detail ?? L("Na sua agenda", "In your agenda"))
        } mark: {
            ServiceIcon(id: account.serviceID ?? "calendar", name: "", size: 20)
        } actions: {
            NCheckmark(size: 18).padding(.trailing, NTheme.Space.xs)
        }
    }

    private var nothingCame: some View {
        Step(title: L("Nenhuma conta nova apareceu", "No new account showed up")) {
            Text(L("Se ela já estava lá, ligue Calendários nela.", "If it was already there, turn on Calendars in it."))
        } mark: {
            warning("calendar.badge.exclamationmark")
        } actions: {
            NButton(L("Abrir de novo", "Open again"), kind: .primary) { model.addFromMac() }
            close
        }
    }

    private func failed(_ route: CalendarAccount.Route, _ failure: CalendarSignInFailure) -> some View {
        Step(title: failure.errorDescription ?? "") {
            EmptyView()
        } mark: {
            warning(failure == .offline ? "wifi.slash" : failure == .needsAdministrator ? "building.2" : "exclamationmark.circle")
        } actions: {
            if failure == .needsAdministrator, desk.approvalPage(for: route) != nil {
                NButton(L("Tentar de novo", "Try again"), kind: .ghost) { desk.signIn(route) }
                approval(route, kind: .primary)
            } else {
                NButton(L("Tentar de novo", "Try again"), kind: .primary) { desk.signIn(route) }
            }
            close
        }
    }

    private func warning(_ symbol: String) -> some View {
        Image(systemName: symbol).font(NTheme.Fonts.symbol(15)).foregroundStyle(NTheme.warning)
    }

    private var close: some View { NIconButton("xmark", label: L("Fechar", "Close")) { desk.stop() }.padding(.trailing, -8) }
}

/// One way to bring an account: whose it is, and where it leads.
private struct Way<Mark: View>: View {
    let title: String
    let place: String
    let action: @MainActor () -> Void
    @ViewBuilder let mark: () -> Mark

    var body: some View {
        PlainRow(action: action) {
            HStack(spacing: NTheme.Space.m) {
                mark().accessibilityHidden(true)
                Text(title).nText(.label, NTheme.textPrimary).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Adicionar \(title), \(place)", "Add \(title), \(place)"))
            .accessibilityAddTraits(.isButton)
        } controls: { isActive in
            HStack(spacing: 5) {
                Text(place)
                Image(systemName: "arrow.up.right").font(NTheme.Fonts.symbol(10))
            }
            .nText(.caption, isActive ? NTheme.textPrimary : NTheme.textSecondary)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct Step<Detail: View, Mark: View, Actions: View>: View {
    let title: String
    var isWorking = false
    @ViewBuilder let detail: () -> Detail
    @ViewBuilder let mark: () -> Mark
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            mark().frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).nText(.label, NTheme.textPrimary).lineLimit(3).fixedSize(horizontal: false, vertical: true).nShimmer(isWorking)
                detail().nText(.caption, NTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: NTheme.Space.s)
            HStack(spacing: NTheme.Space.xs) { actions() }.fixedSize()
        }
        .frame(minHeight: 52)
    }
}
