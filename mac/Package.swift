// swift-tools-version: 6.2
import PackageDescription

let settings: [SwiftSetting] = [.swiftLanguageMode(.v5), .defaultIsolation(MainActor.self)]

let package = Package(
    name: "VibeDeck",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "VibeDeck", path: "Sources/VibeDeck", swiftSettings: settings),
        .testTarget(name: "VibeDeckTests", dependencies: ["VibeDeck"], path: "Tests/VibeDeckTests", exclude: ["fake_obs.py"], swiftSettings: settings),
    ]
)
