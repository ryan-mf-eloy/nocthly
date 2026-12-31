import NocthlyCore
import NocthlyDemo
import Testing
@testable import SettingsFeature

@MainActor
@Suite("Who transcribes the meetings")
struct TranscriptionTests {
    /// Takes one key, or has a problem of its own.
    private struct Keys: TranscriptionKeyTesting {
        var right = "0123456789abcdef0123456789abcdef01234567"
        var problem: CloudSpeechProblem?
        func test(_ key: String, for engine: TranscriptionEngineID) async throws {
            if let problem { throw problem }
            if key != right { throw CloudSpeechProblem.refusedKey }
        }
    }

    private let settings = SettingsStore(fileURL: nil)
    private let secrets = InMemorySecretStore()

    private func make(_ keys: Keys = Keys()) -> TranscriptionModel {
        TranscriptionModel(secrets: secrets, tester: keys, settings: settings)
    }

    @Test func aServiceIsUsedOnceItsKeyWorks() async {
        let model = make()
        #expect(model.choose(.deepgram))
        // Nothing changes for the meetings yet.
        #expect(model.shown == .deepgram && settings.settings.meetings.engine == .apple)
        model.draft = "export DEEPGRAM_API_KEY=\"\(Keys().right)\"\n"
        #expect(await model.save())
        #expect(secrets.secret(for: "transcription.deepgram") == Keys().right)
        #expect(settings.settings.meetings.engine == .deepgram && model.editing == nil && model.draft.isEmpty)

        // From now on it is one click away.
        #expect(!model.choose(.apple) && !model.choose(.deepgram))
        #expect(settings.settings.meetings.engine == .deepgram)
    }

    @Test func aKeyTheServiceRefusesIsNotKept() async {
        secrets.setSecret("an older one that works", for: "transcription.elevenLabs")
        let model = make()
        await model.load()
        #expect(!model.choose(.elevenLabs))
        model.edit(.elevenLabs)
        model.draft = "sk_0000000000000000000000000000"
        #expect(await !model.save())
        #expect(secrets.secret(for: "transcription.elevenLabs") == "an older one that works")
        #expect(model.problem?.contains("ElevenLabs") == true && model.draft.isEmpty && model.editing == .elevenLabs)
    }

    /// The next try needs no other paste.
    @Test func withoutInternetTheKeyWaits() async {
        let model = make(Keys(problem: .unreachable))
        model.choose(.deepgram)
        model.draft = Keys().right
        #expect(await !model.save())
        #expect(model.draft == Keys().right && model.problem != nil)
        #expect(secrets.secret(for: "transcription.deepgram") == nil && settings.settings.meetings.engine == .apple)
    }

    @Test func whatIsNoKeyIsNotSent() async {
        let model = make()
        model.choose(.deepgram)
        model.draft = "not a key"
        #expect(await !model.save())
        #expect(model.problem != nil && model.editing == .deepgram)
        model.edit(nil)
        #expect(model.problem == nil && model.shown == .apple)
    }

    @Test func withoutItsKeyTheMeetingsComeBackToThisMac() async {
        secrets.setSecret(Keys().right, for: "transcription.deepgram")
        settings.settings.meetings.engine = .deepgram
        let model = make()
        await model.load()
        await model.removeKey(of: .deepgram)
        #expect(secrets.secret(for: "transcription.deepgram") == nil)
        #expect(settings.settings.meetings.engine == .apple && model.choose(.deepgram))
    }
}
