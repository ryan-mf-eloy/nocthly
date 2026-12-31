import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// Who turns the meetings into text, and the keys of the services that can.
@Observable
final class TranscriptionModel {
    /// The services whose key is in the Keychain.
    private(set) var keyed: Set<TranscriptionEngineID> = []
    /// The service whose key is being pasted. Until it works, the meetings stay with what they have.
    private(set) var editing: TranscriptionEngineID?
    var draft = ""
    private(set) var problem: String?
    private(set) var isTesting = false
    /// The service whose key is about to be removed.
    var removing: TranscriptionEngineID?
    var isAskingToRemove: Bool {
        get { removing != nil }
        set { if !newValue { removing = nil } }
    }

    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let tester: (any TranscriptionKeyTesting)?
    @ObservationIgnored private let settings: SettingsStore

    init(secrets: any SecretStore, tester: (any TranscriptionKeyTesting)?, settings: SettingsStore) {
        self.secrets = secrets
        self.tester = tester
        self.settings = settings
    }

    /// Nothing can try the key of a service where there is no internet to speak of, as in some previews.
    var engines: [TranscriptionEngineID] { TranscriptionEngineID.allCases.filter { tester != nil || !$0.sendsAudio } }

    /// The one in use, or the one that waits for its key.
    var shown: TranscriptionEngineID { editing ?? settings.settings.meetings.engine }

    func load() async {
        for engine in TranscriptionEngineID.allCases where engine.sendsAudio {
            if await Self.hasKey(engine, in: secrets) { keyed.insert(engine) } else { keyed.remove(engine) }
        }
    }

    /// - Returns: whether its key has to be pasted first.
    @discardableResult
    func choose(_ engine: TranscriptionEngineID) -> Bool {
        guard !engine.sendsAudio || keyed.contains(engine) else {
            edit(engine)
            return true
        }
        edit(nil)
        settings.settings.meetings.engine = engine
        return false
    }

    func edit(_ engine: TranscriptionEngineID?) {
        editing = engine
        draft = ""
        problem = nil
    }

    /// The key stays only if the service takes it, so one that does not work never replaces one that does.
    /// - Returns: whether it is in use now.
    @discardableResult
    func save() async -> Bool {
        guard let engine = editing, let tester, !isTesting, !draft.allSatisfy(\.isWhitespace) else { return false }
        guard let key = Self.key(in: draft) else {
            problem = L("Isto não parece uma chave.", "This does not look like a key.")
            return false
        }
        isTesting = true
        problem = nil
        defer { isTesting = false }
        do {
            try await tester.test(key, for: engine)
        } catch {
            // Another one may have been chosen meanwhile.
            guard editing == engine else { return false }
            let reason = error as? CloudSpeechProblem ?? .unreachable
            problem = reason.message(for: engine)
            // Empty again, or the next one would be pasted after it. One that could not be tried is tried again.
            if reason == .refusedKey { draft = "" }
            return false
        }
        guard editing == engine else { return false }
        guard await Self.store(key, for: engine, in: secrets) else {
            problem = L("Não deu para salvar nas Chaves do macOS.", "Could not save it in the macOS Keychain.")
            return false
        }
        keyed.insert(engine)
        if editing == engine {
            edit(nil)
            settings.settings.meetings.engine = engine
        }
        return true
    }

    /// The meetings go back to this Mac.
    func removeKey(of engine: TranscriptionEngineID) async {
        guard await Self.store(nil, for: engine, in: secrets) else {
            problem = L("As Chaves do macOS não soltaram a chave.", "The macOS Keychain did not let go of the key.")
            return
        }
        problem = nil
        keyed.remove(engine)
        if settings.settings.meetings.engine == engine { settings.settings.meetings.engine = .apple }
    }

    /// What was pasted may bring the name of a variable and quotes along.
    static func key(in pasted: String) -> String? {
        let parts = pasted.split { $0.isWhitespace || "\"'`=;,:".contains($0) }
        return parts.last.map(String.init).flatMap { $0.count >= 20 ? $0 : nil }
    }

    // The Keychain can take a while to answer, so it is never called on the main thread.

    @concurrent
    private nonisolated static func hasKey(_ engine: TranscriptionEngineID, in secrets: any SecretStore) async -> Bool {
        guard let name = engine.secretKey else { return false }
        return ((try? secrets.secret(for: name)) ?? nil)?.isEmpty == false
    }

    @concurrent
    private nonisolated static func store(_ key: String?, for engine: TranscriptionEngineID, in secrets: any SecretStore) async -> Bool {
        guard let name = engine.secretKey else { return false }
        do {
            try secrets.setSecret(key, for: name)
            return true
        } catch {
            return false
        }
    }
}

nonisolated extension TranscriptionEngineID {
    /// Where the person creates a key.
    var keyPage: URL? {
        switch self {
        case .apple, .multilingual: nil
        case .deepgram: URL(string: "https://console.deepgram.com/")
        case .elevenLabs: URL(string: "https://elevenlabs.io/app/developers/api-keys")
        }
    }

    var option: NOption<TranscriptionEngineID> {
        switch self {
        case .apple:
            NOption(self, L("Neste Mac", "On this Mac"), symbol: "laptopcomputer", detail: consequence)
        case .multilingual:
            // The size is what nobody would guess.
            NOption(
                self, L("Várias línguas", "Several languages"), symbol: "globe",
                detail: L("Neste Mac. Baixa 864 MB.", "On this Mac. Downloads 864 MB.")
            )
        case .deepgram, .elevenLabs:
            NOption(self, serviceName ?? "", service: rawValue, detail: L("Na internet, com a sua chave", "On the internet, with your key"))
        }
    }

    /// What the choice means, for the line of the setting.
    var consequence: String {
        switch self {
        case .apple: L("Rápida, uma língua por reunião", "Fast, one language per meeting")
        case .multilingual: L("Várias línguas e vozes. Baixa 864 MB.", "Several languages and voices. Downloads 864 MB.")
        case .deepgram:
            L("O áudio das reuniões vai para a Deepgram, que não o guarda", "Meeting audio goes to Deepgram, which does not keep it")
        case .elevenLabs:
            L("O áudio das reuniões vai para a ElevenLabs, que pode guardá-lo", "Meeting audio goes to ElevenLabs, which may keep it")
        }
    }

    /// What the person should know before pasting a key.
    var retention: String? {
        switch self {
        case .apple, .multilingual: nil
        case .deepgram:
            L("O Nocthly pede que ela não guarde o áudio nem treine com ele.", "Nocthly asks it not to keep the audio or train on it.")
        case .elevenLabs:
            L("Ela pode guardar o áudio. Só contas Enterprise impedem isso.", "It may keep the audio. Only Enterprise accounts can prevent it.")
        }
    }
}
