// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BreakKing",
    platforms: [.macOS(.v14)],
    targets: [
        // The pool itself: table, physics, rules, bots, stroke and the link between Macs. No UI, so it can be tested anywhere.
        .target(name: "PoolCore", swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))]),
        .executableTarget(name: "BreakKing", dependencies: ["PoolCore"], resources: [.copy("Resources/Shaders.metal"), .copy("Resources/art")]),
        // Command Line Tools ship without XCTest, so tests are a plain executable.
        .executableTarget(name: "SelfTest", dependencies: ["PoolCore"]),
    ]
)
