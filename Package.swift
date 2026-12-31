// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Berth",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "BerthCore", targets: ["BerthCore"]),
        .executable(name: "Berth", targets: ["Berth"]),
        .executable(name: "berth-cli", targets: ["BerthCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.99.6"),
        .package(url: "https://github.com/orlandos-nl/Citadel.git", from: "0.12.1"),
    ],
    targets: [
        .target(
            name: "BerthCore",
            dependencies: [
                .product(name: "Citadel", package: "Citadel"),
            ],
            path: "Sources/BerthCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "Berth",
            dependencies: [
                "BerthCore",
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            path: "Sources/Berth",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path",
                    "-Xlinker", "-dead_strip"
                ])
            ]
        ),
        .executableTarget(
            name: "BerthCLI",
            dependencies: ["BerthCore"],
            path: "Sources/BerthCLI",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-dead_strip"
                ])
            ]
        ),
        .testTarget(
            name: "BerthCoreTests",
            dependencies: ["BerthCore"],
            path: "Tests/BerthCoreTests"
        ),
    ]
)
