// swift-tools-version:5.9
import PackageDescription

// CryptoKit ships with macOS. On Linux (used only for running the tests)
// swift-crypto provides the same API.
#if os(Linux)
let packages: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
]
let cryptoDeps: [Target.Dependency] = [.product(name: "Crypto", package: "swift-crypto")]
let appTargets: [Target] = []
#else
let packages: [Package.Dependency] = []
let cryptoDeps: [Target.Dependency] = []
let appTargets: [Target] = [
    .executableTarget(name: "ProjectorBar", dependencies: ["PJLink"])
]
#endif

let package = Package(
    name: "ProjectorBar",
    platforms: [.macOS(.v13)],
    dependencies: packages,
    targets: [
        .target(name: "PJLink", dependencies: cryptoDeps),
        .testTarget(name: "PJLinkTests", dependencies: ["PJLink"]),
    ] + appTargets
)
