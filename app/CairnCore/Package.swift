// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CairnCore",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "CairnCore", targets: ["CairnCore"]),
        // All that the download extension needs. CairnCore would bring MLX along.
        .library(name: "WeightsInbox", targets: ["WeightsInbox"]),
    ],
    dependencies: [
        // Exact versions: the adapter to Apple's `LanguageModel` is new and still changing.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0"),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.33.1"),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.4.0"),
    ],
    targets: [
        .target(
            name: "CairnCore",
            dependencies: [
                "WeightsInbox",
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXFoundationModels", package: "mlx-swift-lm"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ],
            resources: [
                .process("Resources"),
            ],
            linkerSettings: [
                .linkedFramework("CoreSpotlight"),
                .linkedFramework("_CoreSpotlight_FoundationModels"),
            ]
        ),
        .target(name: "WeightsInbox"),
        .testTarget(
            name: "CairnCoreTests",
            dependencies: ["CairnCore", "WeightsInbox"],
            resources: [
                .process("Device/voice-note.m4a"),
                .process("Device/fixture-document.png"),
                .process("Evals/sentence-embedder-reference.json"),
            ]
        ),
    ]
)