// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CairnCore",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "CairnCore", targets: ["CairnCore"]),
    ],
    targets: [
        .target(
            name: "CairnCore",
            resources: [
                .process("Resources"),
            ],
            linkerSettings: [
                .linkedFramework("CoreSpotlight"),
                .linkedFramework("_CoreSpotlight_FoundationModels"),
            ]
        ),
        .testTarget(
            name: "CairnCoreTests",
            dependencies: ["CairnCore"],
            resources: [
                .process("Device/voice-note.m4a"),
                .process("Device/fixture-document.png"),
                .process("Evals/sentence-embedder-reference.json"),
            ]
        ),
    ]
)