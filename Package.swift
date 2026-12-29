// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacKeeper",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MacKeeperCore", targets: ["MacKeeperCore"]),
        .executable(name: "MacKeeperApp", targets: ["MacKeeperApp"]),
        .executable(name: "MacKeeperProbe", targets: ["MacKeeperProbe"])
    ],
    targets: [
        .target(
            name: "MacKeeperCore",
            path: "Sources/MacKeeperCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "MacKeeperApp",
            dependencies: ["MacKeeperCore"],
            path: "Sources/MacKeeperApp",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "MacKeeperProbe",
            dependencies: ["MacKeeperCore"],
            path: "Sources/MacKeeperProbe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "MacKeeperSelfTest",
            dependencies: ["MacKeeperCore"],
            path: "Tests/MacKeeperSelfTest",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
