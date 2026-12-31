import Foundation
import NocthlyCore
import Testing
@testable import NocthlyClipboard

struct LinkPreviewerTests {
    private let sites = FakeSites(["https://exemplo.com/a": .page("<title>Colinas</title>"), "https://exemplo.com/vazia": .page("<p>oi"), "https://exemplo.com/lenta": .hanging])
    private let previews = FakePreviews()
    private let desk = Desk()
    private let clock = MutexBox(Date(timeIntervalSinceReferenceDate: 1_000))
    private var previewer: LinkPreviewer { LinkPreviewer(previews: previews, settings: desk.reader, updates: desk.updates, fetcher: sites.fetcher(), now: { [clock] in clock.withLock { $0 } }) }

    /// Settings that anybody can change.
    private final class Desk: Sendable {
        private let settings: MutexBox<AppSettings>
        private let broadcaster = ChangeBroadcaster<AppSettings>()

        init() {
            var settings = AppSettings()
            settings.clipboard.isEnabled = true
            self.settings = MutexBox(settings)
        }

        func change(_ change: @Sendable (inout AppSettings.Clipboard) -> Void) {
            settings.withLock { change(&$0.clipboard) }
            broadcaster.send(reader())
        }

        var reader: @Sendable () -> AppSettings { { [settings] in settings.withLock { $0 } } }
        var updates: @Sendable () -> AsyncStream<AppSettings> { { [broadcaster] in broadcaster.stream() } }
    }

    private func link(_ address: String = "https://exemplo.com/a", from app: Clip.Source? = .safari) -> Clip { Clip(kind: .link, text: address, source: app) }

    @Test func aSiteIsAskedOnceAndItsAnswerIsKept() async {
        let previewer = previewer, clip = link()
        #expect(await previewer.saved(for: [clip]).isEmpty)
        #expect(await previewer.preview(of: clip) == LinkPreview(title: "Colinas"))
        #expect(await previewer.preview(of: clip) == LinkPreview(title: "Colinas"))
        #expect(await previewer.saved(for: [clip, link()]) == [clip.id: LinkPreview(title: "Colinas")])
        #expect(sites.asked.count == 1)
        // The app opened again.
        #expect(await self.previewer.preview(of: clip) == LinkPreview(title: "Colinas"))
        #expect(sites.asked.count == 1)
    }

    @Test func aSiteWithNothingToSayIsNotAskedAgain() async {
        let clip = link("https://exemplo.com/vazia")
        for _ in 0..<2 { #expect(await previewer.preview(of: clip) == nil) }
        #expect(sites.asked.count == 1)
        #expect(await previewer.saved(for: [clip]) == [clip.id: LinkPreview()], "and nothing will come")
        #expect(previews.all[clip.id] == LinkPreview())
    }

    @Test func aSiteThatDidNotAnswerIsAskedAgainAfterAWhile() async {
        let previewer = previewer, clip = link("https://exemplo.com/fora")
        for _ in 0..<2 { #expect(await previewer.preview(of: clip) == nil) }
        #expect(sites.asked.count == 1)
        #expect(previews.all.isEmpty)
        sites.set("https://exemplo.com/fora", .page("<title>Voltou</title>"))
        clock.withLock { $0 += LinkPreviewer.pause }
        #expect(await previewer.preview(of: clip) == LinkPreview(title: "Voltou"))
    }

    @Test(arguments: [
        { $0.previewsLinks = false }, { $0.isEnabled = false }, { $0.pausedUntil = .distantFuture }, { $0.pausedUntil = Date(timeIntervalSinceReferenceDate: 1_001) },
        { $0.excludedApps = ["com.apple.Safari"] },
    ] as [@Sendable (inout AppSettings.Clipboard) -> Void])
    func nothingIsAskedWhileThePersonDoesNotWantIt(change: @Sendable (inout AppSettings.Clipboard) -> Void) async {
        desk.change(change)
        #expect(await previewer.preview(of: link()) == nil)
        #expect(sites.asked.isEmpty && sites.names.isEmpty)
        #expect(previews.all.isEmpty, "it is asked when the person wants it again")
    }

    @Test func aPauseThatIsOverIsNotOne() async {
        desk.change { $0.pausedUntil = Date(timeIntervalSinceReferenceDate: 999) }
        #expect(await previewer.preview(of: link()) != nil)
    }

    @Test func whatCannotBeOpenedIsNotEvenLookedFor() async {
        for clip in [link("https://exemplo.com/a?token=1"), link("https://192.168.0.1/"), link(from: .onePassword), Clip(kind: .text, text: "https://exemplo.com/a", source: .safari)] {
            #expect(await previewer.preview(of: clip) == nil)
        }
        #expect(sites.asked.isEmpty && sites.names.isEmpty)
        let secret = link("https://exemplo.com/a?token=1")
        #expect(await previewer.saved(for: [secret, link()]) == [secret.id: LinkPreview()])
    }

    /// What was kept stays, for when the person turns it on again.
    @Test func turnedOffNothingIsShownAndNothingIsLost() async {
        let clip = link()
        _ = await previewer.preview(of: clip)
        desk.change { $0.previewsLinks = false }
        #expect(await previewer.saved(for: [clip]).isEmpty)
        #expect(await previewer.preview(of: clip) == nil)
        desk.change { $0.previewsLinks = true }
        #expect(await previewer.saved(for: [clip]) == [clip.id: LinkPreview(title: "Colinas")])
        #expect(sites.asked.count == 1)
    }

    @Test(arguments: [{ $0.previewsLinks = false }, { $0.pausedUntil = .distantFuture }, { $0.isEnabled = false }] as [@Sendable (inout AppSettings.Clipboard) -> Void])
    func turningItOffStopsAtOnceWhatIsBeingAsked(change: @Sendable (inout AppSettings.Clipboard) -> Void) async {
        let previewer = previewer, clip = link("https://exemplo.com/lenta")
        let task = Task { await previewer.preview(of: clip) }
        await eventually { sites.waiting == 1 }
        desk.change { $0.keepsDays = 7 }
        #expect(sites.waiting == 1, "anything else can change")
        desk.change(change)
        #expect(await task.value == nil)
        #expect(sites.waiting == 0 && sites.open == 0)
        #expect(previews.all.isEmpty)
    }

    @Test func closingThePanelStopsAll() async {
        let previewer = previewer
        func ask() -> Task<LinkPreview?, Never> { Task { [clip = link("https://exemplo.com/lenta")] in await previewer.preview(of: clip) } }
        var tasks = (0..<LinkPreviewer.atOnce).map { _ in ask() }
        await eventually { sites.waiting == LinkPreviewer.atOnce }
        tasks += (0..<2).map { _ in ask() }
        // The ones that wait go first, or a turn could be theirs before they are gone.
        for task in tasks.reversed() { task.cancel() }
        for task in tasks { #expect(await task.value == nil) }
        await eventually { sites.waiting == 0 && sites.open == 0 }
        #expect(sites.asked.count == LinkPreviewer.atOnce, "who was waiting for a turn did not ask")
        #expect(previews.all.isEmpty)
        // And the turns are free again.
        #expect(await previewer.preview(of: link()) == LinkPreview(title: "Colinas"))
    }

    @Test func aFewAtATime() async {
        let previewer = previewer, slow = (0..<3).map { _ in link("https://exemplo.com/lenta") }, quick = (0..<4).map { _ in link() }
        let first = slow.map { clip in Task { await previewer.preview(of: clip) } }
        await eventually { sites.waiting == 3 }
        let rest = quick.map { clip in Task { await previewer.preview(of: clip) } }
        #expect(sites.asked.count == 3)
        first[0].cancel()
        for task in rest { #expect(await task.value == LinkPreview(title: "Colinas")) }
        #expect(sites.most == 3)
        for task in first { task.cancel() }
    }

    /// The tile and the large view of the same link.
    @Test func whoAsksForTheSameWaitsForTheSame() async {
        let previewer = previewer, clip = link("https://exemplo.com/lenta")
        let tile = Task { await previewer.preview(of: clip) }
        await eventually { sites.waiting == 1 }
        let large = Task { await previewer.preview(of: clip) }
        await eventually { await previewer.listeners(of: clip.id) == 2 }
        tile.cancel()
        await eventually { await previewer.listeners(of: clip.id) == 1 }
        #expect(sites.waiting == 1)
        large.cancel()
        await eventually { sites.waiting == 0 }
        #expect(sites.asked.count == 1)
    }

    @Test func aClipErasedInTheMeantimeKeepsNothing() async {
        let clip = link()
        previews.remove(clip.id)
        #expect(await previewer.preview(of: clip) == nil)
        #expect(previews.all.isEmpty)
    }
}
