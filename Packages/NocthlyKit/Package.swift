// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
]
/// UI modules run on the main actor unless a declaration opts out.
let mainActor: [SwiftSetting] = strict + [.defaultIsolation(MainActor.self)]

func module(
    _ name: String, _ dependencies: [Target.Dependency] = [], resources: [Resource] = [], ui: Bool = false
) -> Target {
    .target(name: name, dependencies: dependencies, resources: resources, swiftSettings: ui ? mainActor : strict)
}

func tests(_ name: String, _ dependencies: [Target.Dependency] = [], fixtures: Bool = false) -> Target {
    .testTarget(
        name: "\(name)Tests",
        dependencies: [.init(stringLiteral: name)] + dependencies,
        resources: fixtures ? [.copy("Fixtures")] : [],
        swiftSettings: strict
    )
}

let core: Target.Dependency = "NocthlyCore"
let design: Target.Dependency = "NocthlyDesign"
let demo: Target.Dependency = "NocthlyDemo"

var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1"),
    .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0"),
]

// MARK: - Portable modules: build and test on Linux too

var targets: [Target] = [
    module("NocthlyCore"),
    module("NocthlyStore", [core, .product(name: "GRDB", package: "GRDB.swift")]),
    module("NocthlyAgents", [core]),
    module("NocthlyMCP", [core, .product(name: "MCP", package: "swift-sdk")]),
    module("NocthlyMeetings", [core]),
    module("NocthlyClipboard", [core]),
    module("NocthlyMedia", [core]),
    module("NocthlyFiles", [core]),
    module("NocthlyDemo", [core]),
    .executableTarget(name: "nocthly-bridge", swiftSettings: strict),

    tests("NocthlyCore"),
    tests("NocthlyStore"),
    tests("NocthlyAgents", fixtures: true),
    tests("NocthlyMCP", [.product(name: "MCP", package: "swift-sdk")], fixtures: true),
    tests("NocthlyMeetings"),
    tests("NocthlyClipboard"),
    tests("NocthlyMedia", fixtures: true),
    tests("NocthlyFiles"),
]

// MARK: - macOS modules

#if os(macOS)
dependencies += [
    .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.9.0"),
    .package(url: "https://github.com/sindresorhus/KeyboardShortcuts.git", from: "3.1.0"),
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["Diarizer"]),
]

let features = [
    "HomeFeature", "AssistantFeature", "MeetingsFeature", "NotesFeature",
    "CaptureFeature", "ConnectionsFeature", "SettingsFeature", "ClipboardFeature", "PlayerFeature", "ProjectsFeature",
]

targets += [
    module(
        "NocthlyDesign", [core, .product(name: "Markdown", package: "swift-markdown")],
        resources: [.copy("Resources/Fonts")], ui: true
    ),
    module("NocthlyNotch", [core, design], ui: true),
    module("NocthlyShortcuts", [core, design, .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")], ui: true),
    module("NocthlyAppViews", [core, design, "NocthlyMCP"], ui: true),
    module("NocthlyEditor", [core, design], ui: true),
    module("NocthlyCapture", [core]),
    module("NocthlyAudio", [core, .product(name: "FluidAudio", package: "FluidAudio")]),
    module("NocthlySystem", [core]),
]
targets += features.map { name in
    var needs = [core, design, demo]
    if name == "NotesFeature" || name == "MeetingsFeature" { needs.append("NocthlyEditor") }
    // The picker and the editor work directly on the capture types.
    if name == "CaptureFeature" { needs.append("NocthlyCapture") }
    if name == "SettingsFeature" { needs += ["NocthlyShortcuts", .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")] }
    return module(name, needs, ui: true)
}
targets += [
    // Puts the screens in the notch. The only module that knows every feature; the app adds the real services.
    module(
        "NocthlyShell",
        [core, design, demo, "NocthlyNotch", "NocthlyShortcuts", "NocthlyAppViews", "NocthlyMCP", "NocthlyCapture"]
            + features.map { .init(stringLiteral: $0) },
        ui: true
    ),
    .executableTarget(
        name: "nocthly-snapshots",
        dependencies: [core, design, demo, "NocthlyNotch", "NocthlyAppViews", "NocthlyEditor", "NocthlyShell"] + features.map { .init(stringLiteral: $0) },
        swiftSettings: mainActor
    ),
    // Tries the Keychain of a real Mac. See scripts/ci-keychain.sh.
    .executableTarget(name: "nocthly-keys", dependencies: [core, "NocthlySystem"], swiftSettings: strict),
    .executableTarget(name: "nocthly-hear", dependencies: [core, "NocthlyAudio"], swiftSettings: strict),
    tests("NocthlyDesign"),
    tests("NocthlyNotch"),
    tests("NocthlyShortcuts", [.product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")]),
    tests("NocthlyAppViews", ["NocthlyMCP"]),
    tests("NocthlyEditor"),
    tests("NocthlyShell", [demo, "NocthlyMCP"]),
    tests("NocthlyCapture"),
    tests("NocthlyAudio"),
]
targets += features.map { tests($0, [demo]) }
#endif

// NOCTHLY_ONLY=NocthlyStore builds one module, its tests and NocthlyCore. Much faster on small machines.
if let only = Context.environment["NOCTHLY_ONLY"] {
    let kept = Set(only.split(separator: ",").map(String.init) + ["NocthlyCore"])
    targets.removeAll { !kept.contains($0.name) && !kept.contains($0.name.replacing("Tests", with: "")) }
}

let package = Package(
    name: "NocthlyKit",
    platforms: [.macOS(.v26)],
    products: targets.filter { $0.type == .regular }.map { .library(name: $0.name, targets: [$0.name]) }
        + targets.filter { $0.name == "nocthly-bridge" }.map { .executable(name: $0.name, targets: [$0.name]) },
    dependencies: dependencies,
    targets: targets
)
