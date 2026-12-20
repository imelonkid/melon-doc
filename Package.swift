// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "melon-doc",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MelonDocCore",
            targets: ["MelonDocCore"]
        ),
        .executable(
            name: "melon-doc",
            targets: ["melon-doc"]
        ),
        .executable(
            name: "MelonDocApp",
            targets: ["MelonDocApp"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "MelonDocCore",
            path: "Sources/MelonDocCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "melon-doc",
            dependencies: ["MelonDocCore"],
            path: "Sources/MelonDocCLI"
        ),
        .executableTarget(
            name: "MelonDocApp",
            dependencies: ["MelonDocCore"],
            path: "Sources/MelonDocApp"
        ),
        .testTarget(
            name: "MelonDocCoreTests",
            dependencies: ["MelonDocCore"],
            path: "Tests/MelonDocCoreTests"
        ),
        .testTarget(
            name: "MelonDocCLITests",
            dependencies: ["MelonDocCore", "melon-doc"],
            path: "Tests/MelonDocCLITests"
        )
    ]
)
