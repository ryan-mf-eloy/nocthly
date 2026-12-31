import Foundation
import NocthlyCore
import NocthlyDemo
import Testing

@testable import ConnectionsFeature

private final class Settings: SystemActions {
    var opened: [URL] = []
    var copied: [String] = []
    func open(_ url: URL) { opened.append(url) }
    func copyToClipboard(_ text: String) { copied.append(text) }
    func copyImageToClipboard(_ png: Data) {}
    func pickFolder(prompt: String) async -> URL? { nil }
    func pickImage() async -> URL? { nil }
    func revealInFinder(_ url: URL) {}
    func beginScreenshot() {}
    func beginRecording() {}
    func setLaunchAtLogin(_ enabled: Bool) throws {}
    func runStealthProbe() async -> StealthStatus { .hidden }
    var stealthStatus: StealthStatus { .hidden }
    func quit() {}
}

private struct Refusing: PermissionsService {
    func status(of kind: PermissionKind) -> PermissionStatus { .notDetermined }
    func request(_ kind: PermissionKind) -> PermissionStatus { .denied }
    func openSettings(for kind: PermissionKind) {}
}

@Suite @MainActor struct CalendarsTests {
    private let system = Settings()

    private func model(_ sample: SampleCalendars = SampleCalendars(), permissions: any PermissionsService = SamplePermissions()) -> ConnectionsModel {
        var services = AppServices.demo()
        services.connections = SampleConnections()
        services.system = system
        services.permissions = permissions
        services.calendarDesk = CalendarDesk(sample.calendar, own: sample, permissions: permissions, celebration: .zero)
        return ConnectionsModel(services: services, notch: NotchModel(), settings: SettingsStore(fileURL: nil), clipboard: SampleClipboard())
    }

    private func wait(until done: () -> Bool) async throws {
        for _ in 0..<5_000 where !done() { try await Task.sleep(for: .milliseconds(2)) }
        #expect(done())
    }

    @Test func aTapHidesACalendarAndAnotherShowsItAgain() {
        let model = model(), calendar = DemoData.calendars[0].calendars[1]
        model.toggle(calendar)
        #expect(model.hiddenCalendars == ["g2"])
        model.toggle(calendar)
        #expect(model.hiddenCalendars.isEmpty)
    }

    @Test func theLineIsWhereTheAccountsAreOrWhereTheyCanBeAdded() async {
        let empty = model(SampleCalendars(accounts: []))
        await empty.services.calendarDesk?.reload()
        empty.apply([SampleStates.notion])
        #expect(empty.tab == .connected && !empty.showsCalendars)
        empty.tab = .add
        #expect(empty.showsCalendars)

        let model = model()
        await model.services.calendarDesk?.reload()
        model.apply([SampleStates.notion])
        #expect(model.tab == .connected && model.showsCalendars)
        model.move(.down)
        #expect(model.cursor == .calendars)
        model.move(.down)
        #expect(model.cursor == .service("notion"))
        model.search = "outlook"
        #expect(model.showsCalendars)
        #expect(model.activate() && model.page == .calendars)
        model.goBack()
        model.search = "slack"
        #expect(!model.showsCalendars)
    }

    @Test func addingFromTheMacNeedsThePermissionFirst() async throws {
        let refused = model(permissions: Refusing())
        refused.addFromMac()
        try await wait { refused.services.permissionCenter.isKnown(.calendar) }
        #expect(system.opened.isEmpty && refused.services.calendarDesk?.phase == .idle)

        let model = model()
        model.addFromMac()
        try await wait { !self.system.opened.isEmpty }
        #expect(system.opened == [CalendarDesk.internetAccounts])
        #expect(model.services.calendarDesk?.phase == .inSettings)
        model.services.calendarDesk?.stop()
    }

    /// The panel may have closed while the person was in the browser.
    @Test func theScreenOpensWhereAnAccountIsBeingAdded() {
        let first = model(SampleCalendars { try await Task.sleep(for: .seconds(3600)) })
        #expect(first.page == .list)
        first.services.calendarDesk?.signIn(.outlook)
        let again = ConnectionsModel(services: first.services, notch: first.notch, settings: first.settings, clipboard: SampleClipboard())
        #expect(again.page == .calendars && again.back == L("Conexões", "Connections"))
        #expect(again.goBack() && again.page == .list)
        first.services.calendarDesk?.stop()
    }

    @Test func theLinkForTheCompanyIsCopied() {
        let model = model()
        model.copyApprovalPage(for: .google)
        #expect(system.copied.isEmpty)
        model.copyApprovalPage(for: .outlook)
        #expect(system.copied == ["https://example.com/approve"] && model.toast != nil)
    }

    @Test func anAccountThatLeavesTakesItsChoicesAlong() async throws {
        let model = model(), account = DemoData.calendars[1]
        model.toggle(account.calendars[0])
        model.toggle(DemoData.calendars[0].calendars[0])
        model.askToRemove(account)
        #expect(model.isAsking)
        model.remove(account)
        try await wait { model.hiddenCalendars == ["g1"] }
    }

    @Test func onlyAnExpiredSignInAsksForThePerson() {
        #expect(CalendarWords.needsSignIn(SampleCalendars.expired[1]))
        var account = SampleCalendars.expired[1]
        account.problem = CalendarFailure.tooSlow.errorDescription
        #expect(!CalendarWords.needsSignIn(account))
        // What belongs to the Mac is solved there.
        account = SampleCalendars.expired[1]
        account.route = .mac
        #expect(!CalendarWords.needsSignIn(account))
    }

    @Test func theServiceComesBeforeTheAddress() {
        #expect(CalendarWords.names(of: DemoData.calendars[1]) == ("Outlook", "luiza@northwind.example"))
        #expect(CalendarWords.names(of: CalendarAccount(id: "i", route: .mac, serviceID: "icloud", name: "iCloud")) == ("iCloud", nil))
        #expect(CalendarWords.names(of: CalendarAccount(id: "x", route: .mac, name: "Fastmail")) == ("Fastmail", nil))
    }
}
