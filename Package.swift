// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotchIsland",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "NotchIslandKit", targets: ["NotchIslandKit"]),
        .executable(name: "NotchIsland", targets: ["NotchIsland"])
    ],
    targets: [
        .target(
            name: "NotchIslandKit",
            swiftSettings: [
                .defaultIsolation(MainActor.self)
            ]
        ),
        .executableTarget(
            name: "NotchIsland",
            dependencies: ["NotchIslandKit"],
            swiftSettings: [
                .defaultIsolation(MainActor.self)
            ]
        ),
        .testTarget(
            name: "NotchIslandTests",
            dependencies: ["NotchIslandKit"],
            swiftSettings: [
                .defaultIsolation(MainActor.self)
            ]
        )
    ]
)
