// swift-tools-version: 6.2
// Throwaway spike for issue #3. Nothing here is imported by the app.
import PackageDescription

let package = Package(
    name: "FakeModelSpike",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    targets: [
        .target(name: "FakeModelSpike"),
        .testTarget(name: "FakeModelSpikeTests", dependencies: ["FakeModelSpike"]),
    ]
)
