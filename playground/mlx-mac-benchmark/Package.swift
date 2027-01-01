// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacBenchmark",
    platforms: [.macOS("27.0")],
    products: [.executable(name: "MacBenchmark", targets: ["MacBenchmark"])],
    dependencies: [.package(path: "../spike-15-mlx-loop")],
    targets: [
        .executableTarget(
            name: "MacBenchmark",
            dependencies: [.product(name: "MLXLoop", package: "spike-15-mlx-loop")])
    ]
)
