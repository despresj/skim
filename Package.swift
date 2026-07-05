// swift-tools-version:6.0
import PackageDescription

// Shared reading and video-export logic, buildable and verifiable on macOS.
// The iOS app target (see project.yml) compiles the same Sources/SkimCore and
// Sources/SkimVideo files alongside its SwiftUI shell.
//
// Note on testing: the Command Line Tools macOS SDK doesn't ship the XCTest /
// swift-testing swiftmodules, so a normal test target can't build here. Instead
// `CoreChecks` is a self-checking executable (run: `swift run CoreChecks`) that
// asserts the core's behavior and exits non-zero on failure. It can be promoted
// to a real XCTest target once full Xcode is available.
let package = Package(
    name: "SkimCore",
    platforms: [
        .macOS(.v13),
        .iOS(.v17),
    ],
    products: [
        .library(name: "SkimCore", targets: ["SkimCore"]),
        .library(name: "SkimVideo", targets: ["SkimVideo"]),
        .executable(name: "CoreChecks", targets: ["CoreChecks"]),
        .executable(name: "VideoChecks", targets: ["VideoChecks"]),
        .executable(name: "skim-video", targets: ["SkimVideoCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", exact: "1.8.2"),
    ],
    targets: [
        .target(name: "SkimCore"),
        .target(name: "SkimVideo", dependencies: ["SkimCore"]),
        .executableTarget(name: "CoreChecks", dependencies: ["SkimCore"]),
        .executableTarget(name: "VideoChecks", dependencies: ["SkimCore", "SkimVideo"]),
        .executableTarget(
            name: "SkimVideoCLI",
            dependencies: [
                "SkimCore",
                "SkimVideo",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
    ]
)
