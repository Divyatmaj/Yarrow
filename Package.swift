// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacBuddy",
    platforms: [.macOS(.v14)],
    targets: [
        // The SSD health log is only reachable through a COM-style plug-in, which needs C.
        .target(name: "CNVMe", linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]),
        .target(name: "YarrowCore", dependencies: ["CNVMe"]),
        .testTarget(name: "YarrowCoreTests", dependencies: ["YarrowCore"]),
        .executableTarget(
            name: "MacBuddy",
            dependencies: ["YarrowCore"],
            path: "Sources/MacBuddy",
            swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]
        )
    ],
    swiftLanguageModes: [.v5]
)
