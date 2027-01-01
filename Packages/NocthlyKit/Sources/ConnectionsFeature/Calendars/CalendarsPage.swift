import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The calendars of every account, which of them are shown, and the ways to bring another account.
struct CalendarsPage: View {
    @Bindable var model: ConnectionsModel
    let desk: CalendarDesk

    private var center: PermissionCenter { model.services.permissionCenter }
    private var isAllowed: Bool { center.phase(of: .calendar).isGranted }

    var body: some View {
        NScroll {
            VStack(alignment: .leading, spacing: 0) {
                if center.isKnown(.calendar), !isAllowed {
                    NPermissionPrompt([.calendar], text: L("Ver as agendas deste Mac", "See the calendars of this Mac"), in: model.services)
                        .padding(.vertical, NTheme.Space.xs)
                        .transition(.opacity)
                }
                ForEach(desk.accounts ?? []) { account in
                    AccountBlock(model: model, account: account)
                        .transition(.opacity.combined(with: .offset(y: -6)))
                }
                CalendarAdding(model: model, desk: desk).padding(.top, desk.accounts?.isEmpty == false ? NTheme.Space.m : NTheme.Space.xs)
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.top, NTheme.Space.xs)
            .padding(.bottom, NTheme.Space.xl)
            .fitsPanel(model.notch)
        }
        .nAnimation(.page, value: desk.accounts)
        .nAnimation(.control, value: desk.phase)
        .nAnimation(.control, value: isAllowed)
        .task { await desk.watch() }
        .task { await center.watch([.calendar]) }
        // macOS tells nobody that the calendars can be read now.
        .onChange(of: isAllowed) { Task { await desk.reload() } }
        .nConfirm(
            isPresented: $model.isAsking, title: L("Remover \(model.leavingAccount?.name ?? "")?", "Remove \(model.leavingAccount?.name ?? "")?"), message: consequence,
            confirmTitle: L("Remover", "Remove"), isDestructive: true
        ) { if let account = model.leavingAccount { model.remove(account) } }
    }

    private var consequence: String {
        model.leavingAccount?.route == .google
            ? L("Ela também sai das Conexões, e o assistente deixa de usá-la.", "It also leaves Connections, and the assistant no longer uses it.")
            : L("O Nocthly esquece o login. Na sua conta nada muda.", "Nocthly forgets the sign-in. Nothing changes in your account.")
    }
}

// MARK: - An account

private struct AccountBlock: View {
    let model: ConnectionsModel
    let account: CalendarAccount
    /// Under the name, past the mark.
    private static let indent = 20 + NTheme.Space.m

    var body: some View {
        let (title, detail) = CalendarWords.names(of: account)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NTheme.Space.m) {
                ServiceIcon(id: account.serviceID ?? "calendar", name: title, size: 20).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                    Text(title).nText(.label, NTheme.textPrimary).lineLimit(1).layoutPriority(1)
                    if let detail { Text(detail).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: NTheme.Space.s)
                // What belongs to the Mac is removed there.
                if account.route != .mac {
                    NIconButton("xmark", label: L("Remover \(account.name)", "Remove \(account.name)")) { model.askToRemove(account) }.padding(.trailing, -8)
                }
            }
            .frame(minHeight: NTheme.Space.row)
            if let problem = account.problem {
                // The button beside it says the rest.
                trouble(CalendarWords.needsSignIn(account) ? L("O login expirou", "The sign-in expired") : problem)
            }
            if !account.calendars.isEmpty {
                NCalendarPicker(account.calendars, hidden: model.hiddenCalendars) { model.toggle($0) } onRemove: { model.takeAway($0, from: account) }
                    .padding(.leading, Self.indent)
            }
            if account.serviceID == "google-calendar", account.problem == nil {
                SharedCalendarLine(model: model, account: account, isOpen: model.sharingAccount == account.id).padding(.leading, Self.indent)
            }
        }
        .padding(.bottom, NTheme.Space.s)
    }

    private func trouble(_ problem: String) -> some View {
        HStack(spacing: NTheme.Space.m) {
            Text(problem).nText(.caption, NTheme.warning).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: NTheme.Space.s)
            if account.route != .mac {
                NButton(CalendarWords.needsSignIn(account) ? L("Entrar de novo", "Sign in again") : L("Tentar de novo", "Try again"), size: .small) {
                    model.retry(account)
                }
            }
        }
        .padding(.leading, Self.indent)
        .padding(.bottom, NTheme.Space.xs)
    }
}

/// Google keeps some of the calendars that people share to itself: the Mac only gets those ticked on a page of its, and its own
/// list only has those the person subscribed to.
private struct SharedCalendarLine: View {
    let model: ConnectionsModel
    let account: CalendarAccount
    let isOpen: Bool
    @State private var address = ""
    @State private var problem: String?
    @State private var isChecking = false

    /// "Sync settings": which calendars Google gives to Apple's.
    private static let syncPage = URL(string: "https://calendar.google.com/calendar/syncselect")

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            if isOpen {
                HStack(spacing: NTheme.Space.s) {
                    NTextField(
                        L("nome@empresa.com", "name@company.com"), text: $address, error: problem, autofocus: true, onSubmit: add
                    )
                    .frame(maxWidth: 300)
                    .accessibilityLabel(L("Endereço da agenda compartilhada", "Address of the shared calendar"))
                    if isChecking { NSpinner(size: 13, color: NTheme.textSecondary) } else {
                        NButton(L("Adicionar", "Add"), size: .small, action: add).disabled(!address.contains("@"))
                        NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) { model.sharingAccount = nil }
                    }
                }
                .transition(.opacity)
            } else {
                NButton(L("Falta uma agenda compartilhada?", "Is a shared calendar missing?"), kind: .ghost, size: .small) {
                    guard account.route == .mac else { return model.sharingAccount = account.id }
                    if let page = Self.syncPage { model.services.system.open(page) }
                }
                .nTooltip(account.route == .mac
                    ? L("Marque no Google quais agendas ele entrega ao Mac", "Tick in Google which calendars it gives to the Mac")
                    : L("Adicione pelo endereço de quem compartilha", "Add it by the address of whoever shares it"))
                .padding(.leading, -10)
                .transition(.opacity)
            }
        }
        .nAnimation(.control, value: isOpen)
        .nAnimation(.control, value: problem)
        .onChange(of: address) { problem = nil }
    }

    private func add() {
        guard address.contains("@"), !isChecking else { return }
        isChecking = true
        Task {
            problem = await model.add(calendar: address, to: account)
            isChecking = false
            if problem == nil { model.sharingAccount = nil }
        }
    }
}

// MARK: - In the list of connections

/// The way to the calendars, with the marks of whoever they come from.
struct CalendarsRow: View {
    let model: ConnectionsModel

    var body: some View {
        if let desk = model.services.calendarDesk {
            PlainRow(isSelected: model.cursor == .calendars) {
                model.go(to: .calendars)
            } label: {
                HStack(spacing: NTheme.Space.m) {
                    ServiceIcon(id: "calendar", name: "", size: 20).accessibilityHidden(true)
                    Text(L("Agendas", "Calendars")).nText(.label, NTheme.textPrimary)
                }
            } controls: { _ in
                // In line with the marks of the services, which may have an arrow after them.
                sign(desk).padding(.trailing, model.hasArrows ? NExpandableRowMetrics.arrow : 0)
            }
            .nAnimation(.control, value: desk.accounts)
            .nAnimation(.control, value: desk.phase)
        }
    }

    @ViewBuilder
    private func sign(_ desk: CalendarDesk) -> some View {
        let accounts = desk.accounts ?? []
        let services = accounts.compactMap(\.serviceID).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        HStack(spacing: NTheme.Space.s) {
            if case .arrived = desk.phase {
                NCheckmark(size: 13)
            } else if desk.isAdding {
                Text(L("adicionando", "adding")).nText(.caption, NTheme.textSecondary)
                NSpinner(size: 12, color: NTheme.textSecondary)
            } else if services.isEmpty {
                Text(L("Google ou Outlook", "Google or Outlook")).nText(.caption, NTheme.textSecondary)
            } else {
                ForEach(services, id: \.self) { ServiceIcon(id: $0, name: CalendarWords.service($0) ?? $0, size: 14) }
                if accounts.contains(where: { $0.problem != nil }) {
                    NStatusDot(NTheme.warning, label: L("Uma conta precisa de você", "An account needs you"))
                } else {
                    NStatusDot(label: L("Conectadas", "Connected"))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
