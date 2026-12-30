// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
]
/// UI modules run on the main actor unless a declaration opts out.
let mainActor: [SwiftSetting] = strict + [.defaultIsolation(MainActor.self)]

var products: [Product] = [
    .library(name: "NocthlyCore", targets: ["NocthlyCore"]),
]
var targets: [Target] = [
    .target(name: "NocthlyCore", swiftSettings: strict),
    .testTarget(name: "NocthlyCoreTests", dependencies: ["NocthlyCore"], swiftSettings: strict),
]
var dependencies: [Package.Dependency] = []

#if os(macOS)
products += [
    .library(name: "NocthlyDesign", targets: ["NocthlyDesign"]),
    .library(name: "NocthlyNotch", targets: ["NocthlyNotch"]),
]
targets += [
    .target(name: "NocthlyDesign", dependencies: ["NocthlyCore"], swiftSettings: mainActor),
    .target(name: "NocthlyNotch", dependencies: ["NocthlyCore", "NocthlyDesign"], swiftSettings: mainActor),
]
#endif

let package = Package(
    name: "NocthlyKit",
    platforms: [.macOS(.v26)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
