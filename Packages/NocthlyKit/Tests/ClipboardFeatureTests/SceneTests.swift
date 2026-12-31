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
}
