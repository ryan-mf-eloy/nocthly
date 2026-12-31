import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

/// Every state of the clipboard history.
public enum ClipboardScenes {
    public static func all() -> [SnapshotScene] { grid + large + states }

    // MARK: The grid

    private static var grid: [SnapshotScene] {
        [
            scene("clipboard") { _ in },
            scene("clipboard-hover") { $0.hoveredID = ClipSamples.mailText },
            scene("clipboard-hover-image") { $0.hoveredID = ClipSamples.picture },
            scene("clipboard-copied") { model in
                guard let clip = model.plan[ClipSamples.link]?.clip else { return }
                await model.copy(clip)
            },
            scene("clipboard-keyboard", isWriting: true) { model in (0..<5).forEach { _ in model.move(.right) } },
            scene("clipboard-search", height: 316, isWriting: true) { $0.query = L("marina", "marina") },
            scene("clipboard-no-results", height: 250, isWriting: true) { $0.query = L("passaporte", "passport") },
            scene("clipboard-links") { $0.kind = .link },
            scene("clipboard-sites", ClipSamples.links) { _ in },
            scene("clipboard-hover-site", ClipSamples.links) { $0.hoveredID = ClipSamples.bread },
            scene("clipboard-few", ClipSamples.some([ClipSamples.link, ClipSamples.color, ClipSamples.picture, ClipSamples.mailText]), height: 280) { _ in },
            scene("clipboard-undo") { model in
                guard let clip = model.plan[ClipSamples.color]?.clip else { return }
                await model.delete(clip)
            },
        ]
    }

    // MARK: One of them, large

    private static var large: [SnapshotScene] {
        [
            ("clipboard-large-text", ClipSamples.article, panel.height), ("clipboard-large-image", ClipSamples.picture, panel.height),
            ("clipboard-large-code", ClipSamples.code, 280), ("clipboard-large-color", ClipSamples.color, 280),
            ("clipboard-large-link", ClipSamples.link, 306), ("clipboard-large-files", ClipSamples.files, 296),
        ].map { name, id, height in
            scene(name, height: height) { model in if let clip = model.plan[id]?.clip { model.look(at: clip) } }
        } + [
            ("clipboard-large-site", ClipSamples.bread), ("clipboard-large-site-tall", ClipSamples.museum), ("clipboard-large-site-logo", ClipSamples.climb),
            ("clipboard-large-site-icon", ClipSamples.sun), ("clipboard-large-site-text", ClipSamples.story),
        ].map { name, id in
            scene(name, ClipSamples.links, height: 306) { model in if let clip = model.plan[id]?.clip { model.look(at: clip) } }
        } + [
            scene("clipboard-large-site-loading", ClipSamples.links, sites: DemoLinkPreviews(isSlow: true), height: 306) { model in
                if let clip = model.plan[ClipSamples.bread]?.clip { model.look(at: clip) }
            },
        ]
    }

    // MARK: When things are not as usual

    private static var states: [SnapshotScene] {
        let now = DemoData.now
        func refused(_ reason: ClipRefusal.Reason, _ app: String? = nil) -> ClipboardStatus {
            ClipboardStatus(state: .watching, refusal: ClipRefusal(reason: reason, date: now.addingTimeInterval(-20), appName: app))
        }
        return [
            scene("clipboard-first-use", [], status: .init(state: .off), height: 268) { _ in },
            scene("clipboard-empty", [], height: 250) { _ in },
            scene("clipboard-refused", status: refused(.concealed, "1Password")) { _ in },
            scene("clipboard-refused-guess", status: refused(.looksLikePassword)) { _ in },
            scene("clipboard-refused-field", status: refused(.passwordField)) { _ in },
            scene("clipboard-refused-disk", status: refused(.notWritten)) { _ in },
            scene("clipboard-paused", status: .init(state: .paused(until: now.addingTimeInterval(3_600)))) { _ in },
            scene("clipboard-paused-empty", [], status: .init(state: .paused(until: nil)), height: 250) { _ in },
            scene("clipboard-blocked", status: .init(state: .blocked)) { _ in },
            scene("clipboard-blocked-empty", [], status: .init(state: .blocked), height: 268) { _ in },
            scene("clipboard-off", status: .init(state: .off)) { _ in },
            scene("clipboard-error", clips: BrokenClips(), height: 250) { _ in },
        ]
    }

    // MARK: -

    private static let panel = NotchLayout.size(for: .clipboard)

    private static func scene(
        _ name: String, _ samples: [ClipSamples.Sample]? = nil, clips: (any ClipsRepository)? = nil, status: ClipboardStatus = .init(state: .watching),
        sites: DemoLinkPreviews = DemoLinkPreviews(ClipSamples.sites), height: CGFloat = panel.height, isWriting: Bool = false,
        prepare: @escaping @MainActor (ClipboardModel) async -> Void
    ) -> SnapshotScene {
        var services = AppServices.demo()
        services.clips = clips ?? DemoClips(samples ?? ClipSamples.all)
        services.clipboard = DemoClipboard(status)
        services.linkPreviews = sites
        let notch = NotchModel()
        if isWriting { notch.write(in: .clipboard) } else { notch.send(.open(.clipboard)) }
        let model = ClipboardModel(
            services: services, notch: notch, settings: SettingsStore(fileURL: nil), pictures: ClipPictures(), memory: RefusalMemory(),
            signTime: .seconds(3_600), now: { DemoData.now }
        )
        Task {
            await model.load()
            await prepare(model)
        }
        let looks = FileLooks { await ClipSamples.look(at: $0) }
        return SnapshotScene(name, size: CGSize(width: panel.width, height: height)) {
            ClipboardRootView(model: model)
                .environment(\.fileLooks, looks)
                .environment(\.nHasKeyboard, isWriting)
                .nocthlyEnvironment()
        }
    }
}

/// A database that does not open.
private struct BrokenClips: ClipsRepository {
    private struct Broken: Error {}
    func clips(matching query: String, kind: Clip.Kind?, limit: Int) throws -> [Clip] { throw Broken() }
    func clip(id: UUID) throws -> Clip? { throw Broken() }
    func kinds() throws -> Set<Clip.Kind> { throw Broken() }
    func save(_ clip: Clip, payload: ClipPayload) throws -> Clip { throw Broken() }
    func payload(of id: UUID) throws -> ClipPayload? { throw Broken() }
    func imageURL(for id: UUID) -> URL? { nil }
    func setPinned(_ isPinned: Bool, id: UUID) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func prune(copiedBefore date: Date?, keeping limit: Int) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}
