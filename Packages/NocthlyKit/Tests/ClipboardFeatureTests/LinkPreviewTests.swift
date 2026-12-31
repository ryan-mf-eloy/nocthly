import CoreGraphics
import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import Testing
@testable import ClipboardFeature

struct LinkCoverTests {
    private typealias Pixel = LinkCover.Pixel
    private let wide = CGSize(width: 1_200, height: 630)

    /// A square of pixels, each from where it is.
    private func cover(_ size: CGSize? = nil, side: Int = 16, _ color: (_ x: Int, _ y: Int) -> [Double]) -> LinkCover {
        LinkCover((0..<side * side).map { Pixel(color($0 % side, $0 / side)) }, size: size ?? wide)
    }

    @Test func aPhotoFillsItsPlace() {
        #expect(cover { x, y in [Double(x) / 16, Double(y) / 16, 0.4, 1] } == .photo)
    }

    @Test func whatIsWrittenOnACardIsNotCut() {
        let card = cover { x, y in (4..<12).contains(x) && (6..<9).contains(y) ? [0.1, 0.1, 0.1, 1] : [1, 0.99, 1, 1] }
        guard case .card(let ground) = card else { return #expect(Bool(false), "\(card)") }
        #expect(ground.luminance > 0.95)
        #expect(!card.hasAir)
    }

    @Test func onlyADarkLogoIsTurnedLight() {
        func logo(_ ink: [Double]) -> LinkCover { cover { x, y in (3..<13).contains(x) && (5..<10).contains(y) ? ink : [0, 0, 0, 0] } }
        #expect(logo([0.05, 0.08, 0.15, 1]) == .mark(isDark: true))
        #expect(logo([1, 1, 1, 1]) == .mark(isDark: false))
        #expect(logo([0.9, 0.3, 0.1, 1]) == .mark(isDark: false))
        #expect(logo([0.05, 0.08, 0.15, 1]).hasAir)
    }

    @Test func anIconHasAGroundOfItsOwn() {
        // Dark, and only its corners are missing.
        #expect(cover { x, y in (x == 0 || x == 15) && (y == 0 || y == 15) ? [0, 0, 0, 0] : [0.05, 0.05, 0.05, 1] } == .mark(isDark: false))
    }

    @Test func aSmallOneIsNotBlownUp() {
        #expect(cover(CGSize(width: 48, height: 48)) { _, _ in [1, 1, 1, 1] } == .small)
        #expect(cover(CGSize(width: 600, height: 60)) { x, _ in [Double(x) / 16, 0, 0, 1] } == .small)
    }

    @Test(arguments: [
        (DemoPicture.loaf, "photo"), (.poster, "photo"), (.card, "card"), (.chart, "card"), (.peaks, "dark"), (.wave, "light"), (.sun, "light"),
    ])
    func eachKindIsSeenInAPictureThatWasDrawn(_ picture: DemoPicture, _ expected: String) async throws {
        let cover = await LinkCover.of(try #require(picture.image))
        let seen = switch cover {
        case .photo: "photo"
        case .card: "card"
        case .mark(let isDark): isDark ? "dark" : "light"
        case .small: "small"
        }
        #expect(seen == expected)
    }
}

/// A site that was never asked.
private struct FakeSites: LinkPreviewing {
    let answer: LinkPreview

    init(_ answer: LinkPreview) { self.answer = answer }

    func saved(for clips: [Clip]) async -> [UUID: LinkPreview] { [:] }
    func preview(of clip: Clip) async -> LinkPreview? { answer }
}

@MainActor
struct LinkPreviewTests {
    private let page = clip("https://example.com/bread", .link, title: "bread")
    private let bread = LinkPreview(title: "Sourdough bread", summary: "Two days of patience")

    @Test func whatIsKnownComesWithTheList() async {
        let desk = Desk([page, clip("text")], sites: DemoLinkPreviews([page.id: bread]))
        await desk.model.load()
        #expect(desk.model.phase == .loaded)
        #expect(desk.model.previews == [page.id: bread])
    }

    @Test func nothingMovesWhenASiteAnswers() async throws {
        let desk = Desk([page, clip("text", minutes: 1), clip("https://example.com/b", .link, minutes: 2)], sites: FakeSites(bread))
        await desk.model.load()
        let frames = desk.model.plan.tiles.map(\.frame), arrangement = desk.model.arrangement
        let answer = try #require(await desk.model.visit(page, side: 100))
        #expect(desk.model.previews.isEmpty, "it comes in when the screen is ready for it")
        desk.model.keep(answer, of: page)
        #expect(desk.model.previews == [page.id: bread])
        #expect(desk.model.plan.tiles.map(\.frame) == frames)
        #expect(desk.model.arrangement == arrangement)
        await desk.model.load()
        #expect(desk.model.previews == [page.id: bread], "a list that was read before the answer does not lose it")
    }

    /// The room for a picture is only kept where one is, or may still come.
    @Test func aLinkWithoutAPictureTakesLessRoom() async {
        func width(_ sites: any LinkPreviewing, visits: Bool = true) async -> CGFloat? {
            let desk = Desk([page], sites: sites)
            desk.settings.settings.clipboard.previewsLinks = visits
            await desk.model.load()
            #expect(desk.model.mayHavePicture(page) == (desk.model.plan[page.id]?.face.width == 264))
            return desk.model.plan[page.id]?.face.width
        }
        var pictured = bread
        pictured.imageURL = DemoPicture.loaf.file
        #expect(await width(FakeSites(bread)) == 264, "nobody asked yet")
        #expect(await width(DemoLinkPreviews([page.id: pictured])) == 264)
        #expect(await width(DemoLinkPreviews([page.id: bread])) == 206)
        #expect(await width(DemoLinkPreviews()) == 206)
        #expect(await width(FakeSites(bread), visits: false) == 206)
    }

    @Test func aLinkThatIsGoneKeepsNothing() async {
        let desk = Desk([page, clip("text")], sites: FakeSites(bread))
        await desk.model.load()
        desk.clips.delete(id: page.id)
        await desk.model.load()
        desk.model.keep(bread, of: page)
        #expect(desk.model.previews.isEmpty)
    }

    @Test func turnedOffNothingIsShownOrPromised() async {
        let desk = Desk([page], sites: DemoLinkPreviews([page.id: bread]))
        await desk.model.load()
        #expect(desk.model.visitsSites)
        desk.settings.settings.clipboard.previewsLinks = false
        await desk.model.load()
        #expect(desk.model.previews.isEmpty)
        #expect(!desk.model.visitsSites)
        desk.settings.settings.clipboard.previewsLinks = true
        await desk.model.load()
        #expect(desk.model.previews == [page.id: bread])
    }

    @Test func leavingStopsTheVisit() async {
        let desk = Desk([page], sites: DemoLinkPreviews([page.id: bread], isSlow: true))
        await desk.model.load()
        let visit = Task { await desk.model.visit(page, side: 100) }
        visit.cancel()
        #expect(await visit.value == nil)
    }

    @Test func thePictureIsReadyBeforeItIsShown() async throws {
        var preview = bread
        preview.imageURL = DemoPicture.loaf.file
        let desk = Desk([page], sites: FakeSites(preview))
        await desk.model.load()
        #expect(desk.model.pictures.readySite(of: page.id, side: 100) == nil)
        _ = try #require(await desk.model.visit(page, side: 100))
        #expect(desk.model.pictures.readySite(of: page.id, side: 100) != nil)
        desk.model.pictures.forget(page.id)
        #expect(desk.model.pictures.readySite(of: page.id, side: 100) == nil)
    }

    @Test func voiceOverHearsTheNameOfThePage() {
        inLanguage(.english) {
            #expect(ClipWords.description(of: page, face: ClipFace(page), preview: bread, now: noon).hasPrefix("Link: Sourdough bread, example.com"))
            #expect(ClipWords.description(of: page, face: ClipFace(page), now: noon).hasPrefix("Link: bread, example.com"))
        }
    }
}
