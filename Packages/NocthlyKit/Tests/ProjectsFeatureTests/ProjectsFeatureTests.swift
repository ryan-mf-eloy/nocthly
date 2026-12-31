import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import Testing
@testable import ProjectsFeature

private let now = DemoData.now

@MainActor
private func until(_ isDone: () -> Bool) async {
    for _ in 0..<5_000 where !isDone() { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
struct ProjectListTests {
    private let services = ProjectSamples.services()
    private let notch = NotchModel()

    private func list() async -> ProjectListModel {
        notch.write(in: .projects(project: nil))
        let model = ProjectListModel(services: services, notch: notch, now: { now })
        await model.load()
        return model
    }

    @Test func eachProjectSaysWhatIsInIt() async throws {
        let model = await list()
        let glance = try #require(model.glances[ProjectSamples.auroraID])
        #expect(glance[.meeting] == 4 && glance[.note] == 4 && glance[.conversation] == 2)
        #expect(model.glances[ProjectSamples.homeID]?.kinds == [])
        #expect(model.desk.archived.map(\.id) == [ProjectSamples.oldID])
        #expect(!model.isFirst)
    }

    @Test func returnCreatesUsesAndOpensIt() async throws {
        let model = await list()
        model.name = "  Mostra de outono "
        try await model.create()
        let project = try #require(model.desk.current)
        #expect(project.name == "Mostra de outono")
        #expect(notch.state.route == .projects(project: project.id))
        #expect(model.name.isEmpty && !notch.hasKeyboard)
    }

    @Test func thePreviewIsTheSignItGets() async throws {
        let model = await list()
        model.name = "Outono"
        let next = model.next
        try await model.create()
        #expect(model.desk.current?.colorHex == next.colorHex && model.desk.current?.symbol == next.symbol)
    }

    @Test func aNameWithNothingInItCreatesNothing() async throws {
        let model = await list()
        let before = try await services.projects.projects().count
        model.name = "   "
        #expect(!model.canCreate)
        try await model.create()
        #expect(try await services.projects.projects().count == before)
    }

    @Test func theNameOfAnArchivedOneBringsItBack() async throws {
        let model = await list()
        let before = try await services.projects.projects().count
        let old = try #require(model.desk.archived.first)
        model.name = old.name.uppercased()
        try await model.create()
        #expect(try await services.projects.projects().count == before)
        #expect(model.desk.current?.id == old.id && model.desk.archived.isEmpty)
    }

    @Test func anIdeaOfTheFirstRunTakesOneClick() async throws {
        let empty = AppServices.demo(isEmpty: true), notch = NotchModel()
        let model = ProjectListModel(services: empty, notch: notch)
        await model.load()
        #expect(model.isFirst)
        try await model.create(named: "Estudos", symbol: "graduationcap")
        #expect(model.desk.current?.symbol == "graduationcap")
        #expect(!model.isFirst)
    }

    @Test func aFailureOfTheFirstReadingSaysSo() async {
        let model = ProjectListModel(services: ProjectSamples.broken(), notch: notch)
        await model.load()
        #expect(model.phase == .failed)
    }
}

@MainActor
struct ProjectPageTests {
    private let services = ProjectSamples.services()
    private let notch = NotchModel()

    private func page(_ id: UUID = ProjectSamples.auroraID, patience: Duration = .milliseconds(5)) async -> ProjectModel {
        notch.send(.open(.projects(project: id)))
        await services.projectDesk.reload()
        let model = ProjectModel(id, services: services, notch: notch, patience: patience, now: { now })
        await model.load()
        return model
    }

    @Test func everythingIsTogetherByDay() async {
        let model = await page()
        #expect(model.shown.first?.items.map { ProjectKind($0.id) } == [.conversation, .note, .meeting])
        #expect(model.shown.flatMap(\.items).count == 10)
        model.kind = .note
        #expect(model.shown.flatMap(\.items).allSatisfy { ProjectKind($0.id) == .note })
        #expect(model.shown.flatMap(\.items).count == 4)
    }

    @Test func theFilterGoesAwayWithTheLastOfItsKind() async throws {
        let model = await page()
        model.kind = .conversation
        for item in model.items where ProjectKind(item.id) == .conversation { _ = try await model.move(item, to: nil) }
        await model.load()
        #expect(model.kind == nil && model.items.count == 8)
    }

    @Test func movingCanBeUndone() async throws {
        let model = await page(), item = try #require(model.items.first)
        let undo = try await model.move(item, to: DemoData.launchProjectID)
        await model.load()
        #expect(!model.items.contains { $0.id == item.id })
        #expect(try await services.projects.items(in: DemoData.launchProjectID, limit: 99).contains { $0.id == item.id })
        try await undo()
        await model.load()
        #expect(model.items.contains { $0.id == item.id })
    }

    @Test func theContextSavesItself() async throws {
        let model = await page()
        model.context = "Prazo: março"
        await until { services.projectDesk.project(model.id)?.context == "Prazo: março" }
        #expect(try await services.projects.project(id: model.id)?.context == "Prazo: março")
    }

    @Test func whatIsBeingWrittenIsNotReplacedByWhatIsRead() async throws {
        let model = await page(patience: .seconds(60))
        model.context = "Escrevendo"
        await model.load()
        #expect(model.context == "Escrevendo")
        // Leaving the page does not wait.
        await model.saveContext()
        #expect(try await services.projects.project(id: model.id)?.context == "Escrevendo")
    }

    @Test func contextThatWasNotWrittenStaysAndSaysSo() async {
        let services = ProjectSamples.broken()
        let model = ProjectModel(UUID(), services: services, notch: notch, patience: .seconds(60))
        model.context = "Não perca isto"
        await model.saveContext()
        #expect(model.isUnsaved && model.context == "Não perca isto")
    }

    @Test func switchingOneConnectionOffChoosesTheOthers() async throws {
        let model = await page(ProjectSamples.homeID)
        let following = Task { await model.follow() }
        defer { following.cancel() }
        await until { !model.connections.isEmpty }
        #expect(model.usesEveryConnection && model.allowed.count == 3)
        try await model.setAllowed(false, DemoData.slackID)
        #expect(!model.usesEveryConnection && model.allowed.map(\.id) == [DemoData.notionID, DemoData.linearID])
        try await model.setUsesEveryConnection(true)
        #expect(try await services.projects.project(id: model.id)?.connections == nil)
        #expect(model.isAllowed(DemoData.slackID))
    }

    @Test func changesMadeTogetherAllStay() async throws {
        let model = await page()
        async let color: Void = model.setColor(Project.colors[7])
        async let symbol: Void = model.setSymbol("🎨")
        async let name: Void = model.rename("  Aurora   cafés ")
        _ = try await (color, symbol, name)
        let project = try #require(try await services.projects.project(id: model.id))
        #expect(project.colorHex == Project.colors[7] && project.symbol == "🎨" && project.name == "Aurora cafés")
    }

    @Test func anEmptyNameLeavesTheOneItHas() async throws {
        let model = await page()
        try await model.rename("  ")
        #expect(model.project?.name == "Aurora")
    }

    @Test func archivingLeavesTheProjectInUseAndKeepsWhatIsInIt() async throws {
        let model = await page()
        model.desk.use(model.id)
        try await model.setArchived(true)
        #expect(!model.isInUse && model.desk.current == nil && model.project?.isArchived == true)
        try await model.setArchived(false)
        await model.load()
        #expect(model.items.count == 10 && model.project?.isArchived == false)
    }

    @Test func deletingKeepsItsNotes() async throws {
        let model = await page()
        let notes = try await services.notes.notes().count
        try await model.delete()
        #expect(try await services.notes.notes().count == notes)
        #expect(notch.state.route == .projects(project: nil))
        await model.load()
        #expect(model.phase == .missing)
    }

    @Test func deletingSaysThatWhatTheAssistantKnowsGoesToo() async {
        var services = services
        (services.glossary, services.memories, services.knowledge) = (DemoGlossary([GlossaryTerm(term: "OKR")]), DemoMemories([]), DemoKnowledge([]))
        let some = ProjectModel(ProjectSamples.auroraID, services: services, notch: notch)
        await some.load()
        #expect(some.farewell == some.glance.farewell, "what counts everywhere stays")
        services.memories = DemoMemories([Memory(text: "Prefere e-mail", projectID: ProjectSamples.auroraID)])
        let known = ProjectModel(ProjectSamples.auroraID, services: services, notch: notch)
        await known.load()
        #expect(known.farewell.hasPrefix(known.glance.farewell) && known.farewell != known.glance.farewell)
    }

    @Test func askingOpensAConversationThatBelongsToIt() async {
        let model = await page()
        model.ask()
        #expect(services.handoff.take()?.context.projectID == model.id)
        #expect(notch.state.route == .assistant(conversation: nil) && notch.hasKeyboard)
        // What is in use is a choice of the person.
        #expect(services.projectDesk.current == nil)
    }

    @Test func aNoteFromHereIsBornInIt() async throws {
        let model = await page(ProjectSamples.homeID)
        try await model.createNote()
        guard case .notes(let id?) = notch.state.route else { Issue.record("No note was opened"); return }
        #expect(try await services.notes.note(id: id)?.projectID == ProjectSamples.homeID)
    }
}

@MainActor
struct ProjectSessionTests {
    @Test func thePageStaysWhileAnotherScreenComes() {
        let notch = NotchModel(), session = ProjectsSession(services: ProjectSamples.services(), notch: notch)
        notch.send(.open(.projects(project: ProjectSamples.auroraID)))
        #expect(session.page == .project(ProjectSamples.auroraID))
        notch.send(.open(.home))
        #expect(session.page == .project(ProjectSamples.auroraID))
        notch.send(.open(.projects(project: nil)))
        #expect(session.page == .all)
    }
}

struct ProjectDaysTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        return calendar
    }()

    private func titles(_ ages: [TimeInterval]) -> [String] {
        let items = ages.map { ProjectItem(id: .note(UUID()), title: "", date: now.addingTimeInterval(-$0 * 86_400)) }
        return ProjectDays.groups(items, now: now, calendar: calendar, locale: Locale(identifier: "en_US")).map(\.title)
    }

    @Test func daysAreNamedAsPeopleDo() {
        let titles = titles([0, 1, 3, 6, 12, 40])
        #expect(titles.count == 5)
        #expect(titles[3] == "January" && titles[4].hasSuffix("2026"))
    }

    @Test func countsReadAsASentence() {
        let items = [ProjectItem(id: .note(UUID()), title: "", date: now), ProjectItem(id: .meeting(UUID()), title: "", date: now), ProjectItem(id: .note(UUID()), title: "", date: now)]
        let words = ProjectGlance(items).words
        #expect(words == L("1 reunião e 2 notas", "1 meeting and 2 notes"))
        #expect(ProjectGlance([]).words.isEmpty)
    }

    @Test func deletingAProjectWithASingleThingReadsWell() {
        let one = ProjectGlance([ProjectItem(id: .note(UUID()), title: "", date: now)])
        #expect(one.farewell.hasSuffix(L("1 nota fica sem projeto.", "1 note stays, without a project.")))
    }
}
