import NocthlyDemo
import Testing
@testable import ClipboardFeature

@MainActor
struct SceneTests {
    @Test func everySceneHasItsOwnName() {
        let names = ClipboardScenes.all().map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("clipboard") })
    }

    @Test func theSamplesHaveOneOfEachKind() {
        let clips = ClipSamples.all.map(\.clip)
        #expect(Set(clips.map(\.id)).count == clips.count)
        #expect(Set(clips.map(\.kind)).count == 5)
    }

    @Test func theLinksHaveASiteOfEveryKind() {
        let ids = Set(ClipSamples.links.map(\.clip.id))
        #expect(ids.isSuperset(of: ClipSamples.sites.keys))
        #expect(ClipSamples.sites.values.contains { $0.imageURL == nil })
        #expect(ClipSamples.sites.values.allSatisfy { !$0.isEmpty })
    }
}
