// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "GrizzyClawMac",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "GrizzyClaw", targets: ["RunGrizzy"]),
        .executable(name: "GrizzyClawCLI", targets: ["GrizzyClawCLI"]),
        .library(name: "GrizzyClawCore", targets: ["GrizzyClawCore"]),
        .library(name: "GrizzyClawAgent", targets: ["GrizzyClawAgent"]),
        .library(name: "GrizzyClawMLX", targets: ["GrizzyClawMLX"]),
        .library(name: "GrizzyClawWorkspaceUI", targets: ["GrizzyClawWorkspaceUI"]),
        .library(name: "GrizzyClawUI", targets: ["GrizzyClawUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.0.0"),
        .package(url: "https://github.com/MihaelIsaev/SwifCron.git", from: "2.0.0"),
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.10.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        // FoundationModelsIntegration is off: GrizzyClaw only uses MLXLLM/MLXLMCommon/MLXHuggingFace, and the
        // MLXFoundationModels target does not build against the current SDK.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", .upToNextMajor(from: "3.33.0"), traits: []),
        .package(url: "https://github.com/huggingface/swift-huggingface.git", from: "0.9.0"),
        // 1.4.0 is the first release that supports swift-jinja 2.4+ (ObjectKey dictionary keys).
        .package(url: "https://github.com/huggingface/swift-transformers.git", from: "1.4.0"),
    ],
    targets: [
        .target(
            name: "GrizzyClawCore",
            dependencies: [
                .product(name: "Yams", package: "yams"),
                .product(name: "SwifCron", package: "swifcron"),
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
            ],
            path: "Sources/GrizzyClawCore",
            // Explicit copies so Xcode embeds Osaurus plugin manifests (`.copy("Resources")` alone can omit new subfolders).
            resources: [
                .copy("Resources/OsaurusPlugins"),
                .copy("Resources/BundledSkills"),
                .copy("Resources/builtin_mcp_marketplace.json"),
                .copy("Resources/swarm_workspace_templates.json"),
                .copy("Resources/mcp_discover.py"),
                .copy("Resources/mcp_call_tool.py"),
            ],
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(
            name: "GrizzyClawAgent",
            dependencies: ["GrizzyClawCore"],
            path: "Sources/GrizzyClawAgent",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ],
            linkerSettings: [
                .linkedFramework("EventKit"),
                .linkedFramework("Contacts"),
                .linkedFramework("Vision"),
            ]
        ),
        .target(
            name: "GrizzyClawMLX",
            dependencies: [
                "GrizzyClawCore",
                "GrizzyClawAgent",
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ],
            path: "Sources/GrizzyClawMLX",
            cxxSettings: [
                .unsafeFlags(["-std=c++17", "-Wno-c++17-extensions"]),
            ],
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ]
        ),
        .target(
            name: "GrizzyClawWorkspaceUI",
            dependencies: ["GrizzyClawCore"],
            path: "Sources/GrizzyClawWorkspaceUI",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ]
        ),
        .target(
            name: "GrizzyClawUI",
            dependencies: ["GrizzyClawCore", "GrizzyClawAgent", "GrizzyClawMLX", "GrizzyClawWorkspaceUI"],
            path: "Sources/GrizzyClawUI",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ],
            linkerSettings: [
                .linkedFramework("AppIntents"),
            ]
        ),
        .executableTarget(
            name: "RunGrizzy",
            dependencies: ["GrizzyClawCore", "GrizzyClawUI"],
            path: "Sources/RunGrizzy",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ]
        ),
        .executableTarget(
            name: "GrizzyClawCLI",
            dependencies: ["GrizzyClawCore"],
            path: "Sources/GrizzyClawCLI",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ]
        ),
        .testTarget(
            name: "GrizzyClawCoreTests",
            dependencies: ["GrizzyClawCore"],
            path: "Tests/GrizzyClawCoreTests"
        ),
        .testTarget(
            name: "GrizzyClawAgentTests",
            dependencies: ["GrizzyClawAgent"],
            path: "Tests/GrizzyClawAgentTests"
        ),
        .testTarget(
            name: "GrizzyClawUITests",
            dependencies: ["GrizzyClawUI", "GrizzyClawAgent"],
            path: "Tests/GrizzyClawUITests"
        ),
        .testTarget(
            name: "GrizzyClawMLXTests",
            dependencies: ["GrizzyClawMLX", "GrizzyClawAgent"],
            path: "Tests/GrizzyClawMLXTests",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ]
        ),
        .testTarget(
            name: "GrizzyClawWorkspaceUITests",
            dependencies: ["GrizzyClawWorkspaceUI", "GrizzyClawCore"],
            path: "Tests/GrizzyClawWorkspaceUITests",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=complete"]),
            ]
        ),
    ],
    cLanguageStandard: .gnu17,
    cxxLanguageStandard: .cxx17
)
