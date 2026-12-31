import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

private func reading(_ picture: FakePicture, previous: FakePicture? = nil) -> WindowReading {
    WindowReading(picture.image, previous: (previous ?? picture).image)
}

struct PerceptualHashTests {
    private func hash(_ picture: FakePicture, _ area: PixelArea = FakePicture.stage) -> PerceptualHash { PerceptualHash(picture.image, area: area) }

    @Test func noiseBarelyMovesIt() {
        let slide = hash(.share(1))
        var noisy = FakePicture.share(1)
        let clean = noisy.image
        noisy.draw(FakePicture.stage) { column, row in
            Int(clean.pixels[(FakePicture.stage.y + row) * clean.width + FakePicture.stage.x + column]) + (column + row) % 5 - 2
        }
        #expect(slide.distance(to: slide) == 0)
        #expect(hash(noisy).distance(to: slide) < 0.04)
        #expect(hash(.share(2)).distance(to: slide) > 0.12)
    }

    @Test func flatPicturesDoNotFlicker() {
        var speckled = FakePicture(tone: 128)
        speckled.draw(FakePicture.stage) { column, row in 127 + (column * row) % 3 }
        #expect(hash(FakePicture(tone: 128)).distance(to: hash(speckled)) == 0)
    }
}

struct WindowReadingTests {
    @Test(arguments: [32, 0, 245] as [UInt8]) func findsTheSharedScreen(background: UInt8) throws {
        let stage = try #require(reading(.share(1, background: background)).stage)
        #expect(stage.isClose(to: FakePicture.stage, within: 2))
    }

    @Test func aGalleryHasNoStage() {
        #expect(reading(.gallery()).stage == nil)
        #expect(reading(FakePicture(tone: 32)).stage == nil)
        // A slide in the same colour as the window has no borders to cut along.
        var slide = FakePicture(tone: 250)
        slide.write(1, in: PixelArea(x: 0, y: 0, width: 400, height: 260))
        #expect(reading(slide).stage == nil)
    }

    @Test func aSlideStandsStillAndAFaceDoesNot() {
        // The cameras beside the slide move; the slide is what is measured.
        let slide = reading(.share(1, moment: 1), previous: .share(1))
        #expect(slide.isStill && slide.looksDrawn)
        let face = reading(.speaker(moment: 1), previous: .speaker())
        #expect(!face.isStill)
        // Not even a frozen camera passes for a drawing.
        #expect(!reading(.speaker()).looksDrawn)
        #expect(!reading(.gallery(moment: 1), previous: .gallery()).isStill)
    }

    @Test func smallPicturesAreLeftAlone() {
        #expect(reading(FakePicture(width: 20, height: 12, tone: 3)).stage == nil)
    }
}

struct ShareJudgeTests {
    private let certain = MeetingWindowPicker.Candidate(id: 1, isCertain: true)
    private let slide = "Resultados do trimestre: receita cresceu 18% contra o plano, retenção em 92%"

    private func judge(
        _ picture: FakePicture, _ text: String, around: String = "", window: MeetingWindowPicker.Candidate? = nil, people: [String] = []
    ) -> ShareJudge.Verdict {
        ShareJudge.judge(reading(picture), text: text, windowText: around + "\n" + text, window: window ?? certain, people: people)
    }

    @Test func aSlideIsShared() {
        #expect(judge(.share(1), slide) == .shared)
        #expect(judge(.share(1), "Obrigado!", around: "Marina is presenting") == .shared)
    }

    @Test func whenInDoubtNothingIsKept() {
        // Three words are a name and a room.
        #expect(judge(.share(1), "Marina Alves  Sala 3") == .nothing)
        #expect(judge(.share(1), "Marina Alves  Theo Lima  Priya Nair  Ana Souza", people: ["Marina Alves", "Theo Lima", "Priya Nair", "Ana Souza"]) == .nothing)
        #expect(judge(.speaker(), slide) == .nothing)
        #expect(judge(.gallery(), slide) == .nothing)
        // A window of a meeting app that nothing says is the call.
        let uncertain = MeetingWindowPicker.Candidate(id: 1, isCertain: false)
        #expect(judge(.share(1), slide, window: uncertain) == .nothing)
        #expect(judge(.share(1), slide, around: "Mute Camera Leave", window: uncertain) == .shared)
    }

    @Test func theOwnShareIsRefused() {
        #expect(judge(.share(1), slide, around: "Você está apresentando para todos") == .own)
    }

    @Test func aPanelOfMessagesIsNotAScreen() {
        var picture = FakePicture(tone: 32)
        picture.film(1, in: PixelArea(x: 8, y: 12, width: 110, height: 80))
        picture.write(1, in: PixelArea(x: 210, y: 12, width: 160, height: 230))
        #expect(reading(picture).stage != nil)
        #expect(judge(picture, slide) == .nothing)
        // A phone looks the same, so somebody has to say so.
        #expect(judge(picture, slide, around: "Theo está compartilhando") == .shared)
    }

    @Test func aWindowThatIsAllSlideNeedsToSaySo() {
        var picture = FakePicture(tone: 250)
        picture.write(1, in: PixelArea(x: 0, y: 0, width: 400, height: 260))
        let long = slide + " lançamento do beta na quinta, contratar duas pessoas para suporte e revisar contratos da agência"
        #expect(judge(picture, long) == .nothing)
        #expect(judge(picture, long, window: .init(id: 1, isCertain: false, isShare: true)) == .shared)
        #expect(judge(picture, "Obrigado!", around: "Marina is presenting") == .nothing)
    }
}
