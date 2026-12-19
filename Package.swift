// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Slipstream",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SlipstreamCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "Slipstream", dependencies: ["SlipstreamCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "SlipstreamCoreTests", dependencies: ["SlipstreamCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
