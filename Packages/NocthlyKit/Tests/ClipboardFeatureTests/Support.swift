import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import ClipboardFeature

/// Noon in a calendar without surprises.
let noon = Date(timeIntervalSince1970: 1_800_014_400)

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

func clip(
    _ text: String, _ kind: Clip.Kind = .text, title: String? = nil, minutes: Double = 0, isPinned: Bool = false, isFormatted: Bool = false,
    from app: String = "com.example.app"
) -> Clip {
    Clip(
        kind: kind, text: text, title: title, source: Clip.Source(bundleID: app, name: "Example"), copiedAt: noon.addingTimeInterval(-minutes * 60),
        isPinned: isPinned, hasFormatting: isFormatted, byteCount: text.utf8.count
    )
}

func payload(_ text: String) -> ClipPayload { ClipPayload(items: [.init(representations: [.init(type: "public.utf8-plain-text", data: Data(text.utf8))])]) }

/// Clips in memory, with a service that brings what is copied to the top, as the real one does.
@MainActor
final class Desk {
    let clips: DemoClips
    let clipboard: FakeClipboard
    let settings = SettingsStore(fileURL: nil)
    let notch = NotchModel()
    let services: AppServices
    let memory = RefusalMemory()
    let model: ClipboardModel

    init(
        _ clips: [Clip] = [], status: ClipboardStatus = .init(state: .watching), sites: any LinkPreviewing = DemoLinkPreviews(), signTime: Duration = .milliseconds(40)
    ) {
        let store = DemoClips(clips.map { ($0, payload($0.text)) })
        self.clips = store
        clipboard = FakeClipboard(store, status)
        var services = AppServices.demo(isEmpty: true)
        services.clips = store
        services.clipboard = clipboard
        services.linkPreviews = sites
        self.services = services
        notch.send(.open(.clipboard))
        model = ClipboardModel(
            services: services, notch: notch, settings: settings, pictures: ClipPictures(), memory: memory, calendar: utc, signTime: signTime, now: { noon }
        )
    }

    var order: [String] { model.plan.tiles.map(\.clip.text) }
}

final class FakeClipboard: ClipboardService {
    struct Refused: Error {}
    let states: DemoClipboard
    let failing = MutexBox(false)
    let copied = MutexBox<[String]>([])
    private let clips: DemoClips

    init(_ clips: DemoClips, _ status: ClipboardStatus) {
        self.clips = clips
        states = DemoClipboard(status)
    }

    func status() -> AsyncStream<ClipboardStatus> { states.status() }
    func pause(until date: Date?) { states.pause(until: date) }
    func resume() { states.resume() }
    func copy(_ id: UUID, asPlainText: Bool) async throws {
        guard !failing.withLock({ $0 }), var clip = clips.clip(id: id), let payload = clips.payload(of: id) else { throw Refused() }
        copied.withLock { $0.append(clip.text + (asPlainText ? " (plain)" : "")) }
        clip.copiedAt = noon.addingTimeInterval(1)
        _ = clips.save(clip, payload: payload)
    }
    @MainActor func openSettings() {}
}

/// Runs in one language and puts the previous one back. Must not suspend: the language is shared by the process.
@MainActor
func inLanguage<Value>(_ language: AppLanguage, _ body: () -> Value) -> Value {
    AppLanguage.speaking(language, body)
}

@MainActor
func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<5_000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
