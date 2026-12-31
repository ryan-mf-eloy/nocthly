import Foundation
import NocthlyCore
import NocthlyMCP
import Observation

/// What an app needs from the rest of Nocthly.
struct AppSurroundings {
    var resource: () async throws -> AppResource
    /// The tool that brought the app, when it can be told.
    var tool: () async -> ToolDescriptor?
    /// Asks for approval by itself.
    var callTool: (_ name: String, _ arguments: JSONValue) async throws -> ToolResult
    var open: (URL) -> Void
    var ask: (AssistantDraft) -> Void
    var makePage: () -> any AppPage
    var maximumHeight: CGFloat = 420
    var timing = AppTiming()
}

/// One app on screen: loads it, carries what it says and what it asks for, and notices when it goes wrong.
///
/// The app is code from outside. It reaches the browser and the assistant only through a question that the person
/// answers, and only after touching the app; tools go through the approvals of the connection.
@Observable
final class AppSession {
    enum Stage: Equatable {
        case loading, shown, stuck, closed
        case failed(String?)
    }

    enum Question: Equatable {
        case link(URL)
        case message(String)
    }

    /// One life of the page. What arrives late from an older one is ignored.
    private final class Visit {
        let page: any AppPage
        var bridge: MCPAppBridge
        var tasks: [Task<Void, Never>] = []
        var loading: Task<Void, Never>?
        var answering: Task<Void, Never>?
        var waitingAnswers = 0
        var isAttended = false
        var hasOwnHeight = false
        var modelContext: String?
        var request: JSONValue?
        let whileOpen: AsyncStream<Void>
        let end: AsyncStream<Void>.Continuation

        init(page: any AppPage, bridge: MCPAppBridge) {
            self.page = page
            self.bridge = bridge
            (whileOpen, end) = AsyncStream.makeStream(of: Void.self)
        }

        func stopWaiting() {
            loading?.cancel()
            answering?.cancel()
            for task in tasks { task.cancel() }
            tasks = []
        }
    }

    private(set) var stage = Stage.loading
    private(set) var question: Question?
    private(set) var contentHeight = AppPolicy.initialHeight
    private(set) var floatingHeight: CGFloat = 0
    private var visit: Visit?

    @ObservationIgnored private var dismissed: Question?
    @ObservationIgnored private var width: Double?
    private let input: JSONValue
    private let result: ToolResult
    private let surroundings: AppSurroundings

    init(input: JSONValue, result: ToolResult, surroundings: AppSurroundings) {
        self.input = input
        self.result = result
        self.surroundings = surroundings
    }

    var page: (any AppPage)? { visit?.page }
    var pageHeight: CGFloat { max(contentHeight, floatingHeight) }
    var isAsking: Bool {
        get { question != nil }
        set { if !newValue { dismissQuestion() } }
    }

    // MARK: Life

    /// Runs until the app closes itself or the task is cancelled, which is what happens when it leaves the screen.
    func run() async {
        stage = .loading
        question = nil
        floatingHeight = 0
        do {
            let resource = try await surroundings.resource()
            let tool = await surroundings.tool()
            try Task.checkCancellation()
            let host = MCPAppHost(
                theme: .dark, styles: AppTheme.variables, width: width, maxHeight: Double(surroundings.maximumHeight), tool: tool
            )
            let visit = Visit(page: surroundings.makePage(), bridge: MCPAppBridge(host: host, input: input, result: result))
            self.visit = visit
            await stay(in: visit, resource)
        } catch {
            if !Task.isCancelled { stage = .failed(error.localizedDescription) }
        }
    }

    private func stay(in visit: Visit, _ resource: AppResource) async {
        visit.page.onEvent = { [weak self, weak visit] event in
            guard let self, let visit, self.visit === visit else { return }
            handle(event, in: visit)
        }
        visit.loading = later(surroundings.timing.load) { [weak self] in self?.stage = .stuck }
        visit.page.load(resource)
        for await _ in visit.whileOpen {}
        leave(visit)
    }

    private func leave(_ visit: Visit) {
        visit.stopWaiting()
        if self.visit === visit {
            self.visit = nil
            question = nil
        }
        // Lets the app save what it has to. It is off the screen by now, and has one second.
        visit.page.onEvent = { event in
            guard case .message(let text) = event else { return }
            if visit.bridge.receive(text).contains(.close) { visit.page.unload() }
        }
        for case .send(let message) in visit.bridge.close(reason: "closed") {
            visit.page.run(MCPAppPage.deliveryScript(for: message)) {}
        }
        guard visit.bridge.phase == .closing else { return visit.page.unload() }
        _ = later(surroundings.timing.farewell) { visit.page.unload() }
    }

    private func end(_ visit: Visit, _ stage: Stage) {
        self.stage = stage
        visit.end.finish()
    }

    // MARK: From the page

    private func handle(_ event: AppPageEvent, in visit: Visit) {
        switch event {
        case .message(let text):
            perform(visit.bridge.receive(text), in: visit)
            if visit.bridge.phase == .ready { reveal(visit) }
        case .notice(let notice):
            handle(notice, in: visit)
        case .link(let url):
            put(.link(url), request: nil, in: visit)
        case .touched:
            visit.isAttended = true
            if visit.waitingAnswers == 0 { run("0", in: visit) }
        case .loaded:
            guard stage == .loading || stage == .stuck else { return }
            visit.tasks.append(later(surroundings.timing.introduction) { [weak self] in self?.reveal(visit) })
        case .failed(let message):
            if stage == .loading { end(visit, .failed(message)) }
        case .stopped:
            end(visit, .failed(nil))
        }
    }

    private func handle(_ notice: AppNotice, in visit: Visit) {
        switch notice {
        case .attended: visit.isAttended = true
        case .link(let url): put(.link(url), request: nil, in: visit)
        case .floating(let height):
            floatingHeight = height > 0 ? AppPolicy.height(height, maximum: surroundings.maximumHeight) : 0
        case .content(let height):
            if !visit.hasOwnHeight { contentHeight = AppPolicy.height(height, maximum: surroundings.maximumHeight) }
        case .scrolls: break
        }
    }

    private func reveal(_ visit: Visit) {
        guard self.visit === visit, stage == .loading || stage == .stuck else { return }
        visit.loading?.cancel()
        stage = .shown
    }

    private func perform(_ effects: [MCPAppBridge.Effect], in visit: Visit) {
        for effect in effects {
            switch effect {
            case .send(let message): run(MCPAppPage.deliveryScript(for: message), in: visit)
            case .openLink(let url, let request): put(.link(url), request: request, in: visit)
            case .sendMessage(let text, let request):
                let message = Question.message(AppPolicy.visible(text))
                if message == .message("") { answer(message, request: request, false, in: visit) } else { put(message, request: request, in: visit) }
            case .callTool(let name, let arguments, let request): call(name, arguments, request, in: visit)
            case .updateModelContext(let text): visit.modelContext = text
            case .resize(_, let height):
                guard let height else { continue }
                visit.hasOwnHeight = true
                contentHeight = AppPolicy.height(height, maximum: surroundings.maximumHeight)
            case .changeDisplayMode, .log: break
            case .close: end(visit, .closed)
            }
        }
    }

    private func call(_ name: String, _ arguments: JSONValue, _ request: JSONValue, in visit: Visit) {
        visit.tasks.append(Task { [weak self, weak visit, callTool = surroundings.callTool] in
            let outcome: Result<ToolResult, any Error>
            do { outcome = .success(try await callTool(name, arguments)) } catch { outcome = .failure(error) }
            guard let self, let visit, !Task.isCancelled else { return }
            perform(visit.bridge.answerTool(request, outcome), in: visit)
        })
    }

    // MARK: To the page

    private func run(_ script: String, in visit: Visit) {
        visit.waitingAnswers += 1
        if visit.answering == nil { waitForAnswer(in: visit) }
        visit.page.run(script) { [weak self, weak visit] in
            guard let self, let visit else { return }
            visit.waitingAnswers -= 1
            visit.answering?.cancel()
            visit.answering = nil
            if visit.waitingAnswers > 0 { waitForAnswer(in: visit) }
            if stage == .stuck, visit.bridge.phase == .ready { reveal(visit) }
        }
    }

    private func waitForAnswer(in visit: Visit) {
        visit.answering = later(surroundings.timing.answer) { [weak self] in
            guard let self, self.visit === visit, stage == .shown else { return }
            stage = .stuck
        }
    }

    /// The width the app gets. It hears of every change.
    func setWidth(_ width: CGFloat) {
        guard width > 0, self.width != Double(width) else { return }
        self.width = Double(width)
        guard let visit else { return }
        var host = visit.bridge.host
        host.width = Double(width)
        perform(visit.bridge.update(host), in: visit)
    }

    // MARK: Questions

    /// One at a time, and never out of nowhere: an app that nobody touched has nothing to ask.
    private func put(_ question: Question, request: JSONValue?, in visit: Visit) {
        guard self.question == nil, dismissed == nil, visit.isAttended, stage == .shown else {
            return answer(question, request: request, false, in: visit)
        }
        visit.isAttended = false
        visit.request = request
        self.question = question
    }

    /// The question left the screen. The confirmation closes before it says yes, so the no waits for a moment.
    private func dismissQuestion() {
        guard let question, let visit else { return }
        self.question = nil
        dismissed = question
        Task {
            guard dismissed == question else { return }
            dismissed = nil
            answer(question, request: visit.request, false, in: visit)
        }
    }

    /// - Parameter project: of the conversation the app is in.
    func acceptQuestion(in project: UUID? = nil) {
        guard let accepted = dismissed ?? question, let visit else { return }
        question = nil
        dismissed = nil
        switch accepted {
        case .link(let url): surroundings.open(url)
        case .message(let text):
            let context = AssistantContext(notes: visit.modelContext.map { [$0] } ?? [], projectID: project)
            surroundings.ask(AssistantDraft(text: text, context: context, sendsNow: AppPolicy.isReadable(text)))
        }
        answer(accepted, request: visit.request, true, in: visit)
    }

    private func answer(_ question: Question, request: JSONValue?, _ isAccepted: Bool, in visit: Visit) {
        guard let request else { return }
        switch question {
        case .link: perform(visit.bridge.answerLink(request, isOpened: isAccepted), in: visit)
        case .message: perform(visit.bridge.answerMessage(request, isSent: isAccepted), in: visit)
        }
    }

    private func later(_ delay: Duration, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { action() }
        }
    }
}
