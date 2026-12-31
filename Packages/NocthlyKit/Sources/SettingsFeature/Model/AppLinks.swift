import Foundation

/// Where the source of the app lives.
nonisolated enum AppLinks {
    static let repository = URL(string: "https://github.com/ryan-mf-eloy/nocthly")
    static let license = URL(string: "https://github.com/ryan-mf-eloy/nocthly/blob/main/LICENSE")
}

/// The packages of docs/THIRD_PARTY.md and the speech models that the multilingual transcription downloads.
nonisolated struct ThirdParty: Identifiable, Sendable {
    var name: String
    /// Its name in the file with the licences, when it is another.
    var folder: String?
    var license: String
    var url: URL?
    var id: String { name }
    var package: String { folder ?? name }

    static let all: [ThirdParty] = [
        ThirdParty(name: "GRDB.swift", license: "MIT", url: URL(string: "https://github.com/groue/GRDB.swift")),
        ThirdParty(name: "MCP Swift SDK", folder: "swift-sdk", license: "Apache-2.0, MIT", url: URL(string: "https://github.com/modelcontextprotocol/swift-sdk")),
        ThirdParty(name: "swift-markdown", license: "Apache-2.0", url: URL(string: "https://github.com/swiftlang/swift-markdown")),
        ThirdParty(name: "swift-cmark", license: "BSD-2-Clause, MIT", url: URL(string: "https://github.com/swiftlang/swift-cmark")),
        ThirdParty(name: "KeyboardShortcuts", license: "MIT", url: URL(string: "https://github.com/sindresorhus/KeyboardShortcuts")),
        ThirdParty(name: "mediaremote-adapter", license: "BSD-3-Clause", url: URL(string: "https://github.com/ungive/mediaremote-adapter")),
        ThirdParty(name: "BIP-39", license: "MIT", url: URL(string: "https://github.com/bitcoin/bips/blob/master/bip-0039.mediawiki")),
        ThirdParty(name: "FluidAudio", license: "Apache-2.0", url: URL(string: "https://github.com/FluidInference/FluidAudio")),
        ThirdParty(name: "NVIDIA Nemotron", license: "OpenMDW-1.1", url: URL(string: "https://huggingface.co/nvidia")),
    ]
}
