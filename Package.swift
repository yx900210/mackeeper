// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PowerKeeper",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PowerKeeperCore", targets: ["PowerKeeperCore"]),
        .executable(name: "PowerKeeperApp", targets: ["PowerKeeperApp"]),
        .executable(name: "PowerKeeperProbe", targets: ["PowerKeeperProbe"])
    ],
    targets: [
        .target(
            name: "PowerKeeperCore",
            path: "Sources/PowerKeeperCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "PowerKeeperApp",
            dependencies: ["PowerKeeperCore"],
            path: "Sources/PowerKeeperApp",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "PowerKeeperProbe",
            dependencies: ["PowerKeeperCore"],
            path: "Sources/PowerKeeperProbe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "PowerKeeperSelfTest",
            dependencies: ["PowerKeeperCore"],
            path: "Tests/PowerKeeperSelfTest",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
