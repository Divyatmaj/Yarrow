// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacBuddy",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MacBuddy",
            path: "Sources/MacBuddy",
            swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]
        )
    ],
    swiftLanguageModes: [.v5]
)
