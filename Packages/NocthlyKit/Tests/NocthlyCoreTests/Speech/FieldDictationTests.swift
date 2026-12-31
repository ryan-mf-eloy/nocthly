import Foundation
import NocthlyCore
import Testing

@MainActor
struct FieldDictationTests {
    /// A line somebody types in, and the view that shows it.
    @MainActor private final class Line {
        var text: String
        var caret: Int?
        let id = UUID()
        init(_ text: String = "", caret: Int? = nil) {
            self.text = text
            self.caret = caret
        }
        var field: FieldDictation.Field {
            .init(id: id, read: { self.text }, write: { self.text = $0 }, caret: { self.caret })
        }
    }

    private let service = FakeDictation()

    private func dictation(_ permissions: FakeMicrophone = FakeMicrophone(), keepsText: Bool = false) -> FieldDictation {
        FieldDictation(service: service, permissions: PermissionCenter(permissions, heartbeat: .milliseconds(5)), keepsText: keepsText)
    }

    private func listening(in line: Line, keepsText: Bool = false) async -> FieldDictation {
        let voice = dictation(keepsText: keepsText)
        voice.enter(line.field)
        voice.press()
        await eventually("a dictation") { service.count == 1 }
        service.send(.listening)
        await eventually("the microphone") { voice.phase == .listening }
        return voice
    }

    @Test func whatIsSaidAppearsWhereTheCaretWas() async {
        let line = Line("Avise o time. Obrigado", caret: 13)
        let voice = await listening(in: line)
        service.send(.text(settled: "", volatile: "gravo o"))
        await eventually("the guess") { line.text == "Avise o time. gravo o Obrigado" }
        #expect(voice.unsettled == NSRange(location: 14, length: 7) && voice.caret(in: line.text) == 21)

        service.send(.level(0.4))
        await eventually("the level") { voice.level == 0.4 }
        voice.press()
        #expect(voice.phase == .settling && voice.level == 0)
        await eventually("the microphone to close") { service.finishes == 1 }
        service.send(.text(settled: "Gravo o vídeo hoje.", volatile: ""))
        service.end()
        await eventually("the end") { !voice.isOn }
        #expect(line.text == "Avise o time. Gravo o vídeo hoje. Obrigado")
        #expect(voice.unsettled == nil && voice.problem == nil)
    }

    @Test func givingUpPutsTheFieldBack() async {
        let line = Line("Lembrar:")
        let voice = await listening(in: line)
        service.send(.text(settled: "comprar", volatile: "pão"))
        await eventually("the words") { line.text == "Lembrar: comprar pão" }
        voice.giveUp()
        #expect(line.text == "Lembrar:" && !voice.isOn)
        await eventually("the microphone to close") { service.cancelled == 1 }
    }

    @Test(arguments: ["", "Bom dia a todos!"])
    func whatThePersonDoesInTheFieldEndsIt(new: String) async {
        let line = Line()
        let voice = await listening(in: line)
        service.send(.text(settled: "", volatile: "bom dia"))
        await eventually("the words") { line.text == "bom dia" }
        line.text = new
        voice.fieldChanged(to: new)
        #expect(!voice.isOn)
        await eventually("the microphone to close") { service.cancelled == 1 }
        service.send(.text(settled: "Bom dia.", volatile: ""))
        #expect(line.text == new)
    }

    /// Nobody has to tell: a word that comes after the text was sent does not bring it back.
    @Test func aLateWordDoesNotTouchWhatWasSent() async {
        let line = Line()
        let voice = await listening(in: line)
        service.send(.text(settled: "Bom dia.", volatile: ""))
        await eventually("the words") { line.text == "Bom dia." }
        line.text = ""
        service.send(.text(settled: "Bom dia.", volatile: "a"))
        await eventually("the end") { !voice.isOn }
        #expect(line.text.isEmpty)
    }

    @Test func leavingKeepsWhatWasSaid() async {
        let line = Line()
        let voice = await listening(in: line, keepsText: true)
        service.send(.text(settled: "", volatile: "falar com a Marina"))
        await eventually("the words") { !line.text.isEmpty }
        voice.leave(line.id)
        await eventually("the microphone to close") { service.finishes == 1 }
        service.send(.text(settled: "Falar com a Marina.", volatile: ""))
        service.end()
        await eventually("the end") { !voice.isOn }

        // The panel opens again, with a line that knows nothing.
        let next = Line()
        voice.enter(next.field)
        #expect(next.text == "Falar com a Marina.")
        // Sent. The next one starts empty.
        next.text = ""
        voice.leave(next.id)
        let last = Line()
        voice.enter(last.field)
        #expect(last.text.isEmpty)
    }

    /// Such as a search, once one of its results was opened.
    @Test func wordsThatServedDoNotComeBack() async {
        let line = Line(), next = Line()
        let voice = await listening(in: line, keepsText: true)
        service.send(.text(settled: "", volatile: "contrato"))
        await eventually("the words") { !line.text.isEmpty }
        voice.forget()
        voice.leave(line.id)
        voice.enter(next.field)
        #expect(!voice.isOn && next.text.isEmpty)
    }

    @Test func anotherConversationDoesNotGetTheWords() async {
        let line = Line(), other = Line()
        let voice = await listening(in: line)
        service.send(.text(settled: "", volatile: "só aqui"))
        await eventually("the words") { line.text == "só aqui" }
        voice.enter(other.field)
        voice.leave(line.id)
        #expect(!voice.isOn && line.text == "só aqui" && other.text.isEmpty)
        voice.press()
        await eventually("another dictation") { service.count == 2 }
    }

    /// The panel folds away from the question of macOS, takes the field along and comes back after the answer.
    @Test func itGoesOnAfterThePermission() async {
        let permissions = FakeMicrophone(.notDetermined), voice = dictation(permissions, keepsText: true), line = Line("Ideia:")
        voice.enter(line.field)
        voice.press()
        await eventually("the question") { permissions.isAsking }
        voice.leave(line.id)
        #expect(voice.phase == .preparing(progress: nil) && service.count == 0)
        permissions.answer(.granted)
        await eventually("the answer") { !voice.isOn }
        #expect(service.count == 0)

        let next = Line()
        voice.enter(next.field)
        #expect(next.text == "Ideia:")
        await eventually("a dictation") { service.count == 1 }
    }

    @Test func withoutThePermissionItSaysSo() async {
        let permissions = FakeMicrophone(.notDetermined), voice = dictation(permissions), line = Line()
        voice.enter(line.field)
        voice.press()
        await eventually("the question") { permissions.isAsking }
        permissions.answer(.denied)
        await eventually("the problem") { voice.problem == .notAllowed }
        #expect(!voice.isOn && service.count == 0)
        voice.dismissProblem()
        #expect(voice.problem == nil)
    }

    @Test func aProblemIsSaidAndTheWordsStay() async {
        let line = Line()
        let voice = await listening(in: line)
        service.send(.text(settled: "Até aqui", volatile: ""))
        service.end(throwing: DictationProblem.noMicrophone)
        await eventually("the problem") { voice.problem == .noMicrophone }
        #expect(line.text == "Até aqui" && !voice.isOn)
        voice.press()
        #expect(voice.problem == nil)
    }

    @Test func theDownloadIsShownAndCanBeStopped() async {
        let voice = dictation(), line = Line("oi")
        voice.enter(line.field)
        voice.press()
        await eventually("a dictation") { service.count == 1 }
        service.send(.preparing(progress: 0.3))
        await eventually("the progress") { voice.phase == .preparing(progress: 0.3) }
        voice.press()
        #expect(!voice.isOn && line.text == "oi" && voice.problem == nil)
        await eventually("the end of it") { service.cancelled == 1 }
    }
}

private final class FakeDictation: DictationService {
    private struct State {
        var count = 0, finishes = 0, cancelled = 0
        var continuation: AsyncThrowingStream<DictationUpdate, any Error>.Continuation?
    }
    private let state = MutexBox(State())

    var count: Int { state.withLock { $0.count } }
    var finishes: Int { state.withLock { $0.finishes } }
    var cancelled: Int { state.withLock { $0.cancelled } }

    func listen(locale: String?, vocabulary: [String]) -> AsyncThrowingStream<DictationUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream<DictationUpdate, any Error>.makeStream()
        continuation.onTermination = { [weak self] reason in
            if case .cancelled = reason { self?.state.withLock { $0.cancelled += 1 } }
        }
        state.withLock {
            $0.count += 1
            $0.continuation = continuation
        }
        return stream
    }

    func finish() async { state.withLock { $0.finishes += 1 } }
    func send(_ update: DictationUpdate) { _ = state.withLock { $0.continuation }?.yield(update) }
    func end(throwing error: (any Error)? = nil) { state.withLock { $0.continuation }?.finish(throwing: error) }
}

private final class FakeMicrophone: PermissionsService {
    private struct State {
        var status: PermissionStatus
        var waiting: CheckedContinuation<PermissionStatus, Never>?
    }
    private let state: MutexBox<State>

    init(_ status: PermissionStatus = .granted) { state = MutexBox(State(status: status)) }

    var isAsking: Bool { state.withLock { $0.waiting != nil } }

    func answer(_ status: PermissionStatus) {
        let waiting = state.withLock { state in
            defer { state = State(status: status) }
            return state.waiting
        }
        waiting?.resume(returning: status)
    }

    func status(of kind: PermissionKind) async -> PermissionStatus { state.withLock { $0.status } }
    func request(_ kind: PermissionKind) async -> PermissionStatus {
        await withCheckedContinuation { waiting in state.withLock { $0.waiting = waiting } }
    }
    func openSettings(for kind: PermissionKind) async {}
}

/// Polls until the condition holds. Fails after twenty seconds, which only a broken test reaches.
@MainActor
private func eventually(_ what: String, _ location: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
    let start = ContinuousClock.now
    while ContinuousClock.now - start < .seconds(20) {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(2))
    }
    Issue.record("Timed out waiting for \(what)", sourceLocation: location)
}
