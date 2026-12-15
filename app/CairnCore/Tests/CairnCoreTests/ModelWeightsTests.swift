import Foundation
import Testing
@testable import CairnCore

@Suite("Model weights")
struct ModelWeightsTests {
    @Test("Catalog lists Qwen 4-bit and 8-bit from spike-15")
    func catalog() throws {
        let catalog = try ModelWeightsCatalog.load()
        let ids = Set(catalog.offerings.map(\.id))
        #expect(ids.contains("qwen3-1.7b-4bit"))
        #expect(ids.contains("qwen3-1.7b-8bit"))
        let four = catalog.offerings.first { $0.id == "qwen3-1.7b-4bit" }
        #expect(four?.estimatedMemoryBytes == 1_100_000_000)
    }

    @Test("RAM policy blocks models above 45% of physical memory")
    func memoryPolicy() {
        let budget = ModelMemoryPolicy.maximumEstimatedModelMemory
        #expect(ModelMemoryPolicy.fitsDevice(estimatedMemoryBytes: budget))
        #expect(!ModelMemoryPolicy.fitsDevice(estimatedMemoryBytes: budget + 1))
        let qwen8 = UInt64(1_900_000_000)
        #expect(ModelMemoryPolicy.fitsDevice(estimatedMemoryBytes: qwen8))
    }

    @Test("Fixture downloader reports progress, installs, and delete reports freed bytes")
    @MainActor
    func installProgressDelete() async throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        try Data("mlx-weights".utf8).write(to: temp.appending(path: "weights.bin"))
        defer { try? FileManager.default.removeItem(at: temp) }

        let offering = ModelWeightsOffering(
            id: "qwen3-1.7b-4bit",
            displayName: "Test",
            downloadBytes: 16,
            estimatedMemoryBytes: 1_000
        )
        let manager = ModelWeightsManager(
            downloader: FixtureModelWeightsDownloader(fixtureRoot: temp),
            offerings: [offering])

        await manager.download(offering)
        #expect(manager.downloadProgress == 0)
        #expect(ModelWeightsStore.isInstalled(offering.id))

        manager.delete(offering)
        #expect(manager.lastFreedBytes ?? 0 > 0)
        #expect(!ModelWeightsStore.isInstalled(offering.id))
    }

    @Test("Oversized estimate is blocked with explanation")
    @MainActor
    func blockLargeModel() async {
        let huge = ModelWeightsOffering(
            id: "too-big",
            displayName: "Too big",
            downloadBytes: 1,
            estimatedMemoryBytes: ModelMemoryPolicy.maximumEstimatedModelMemory + 1
        )
        let manager = ModelWeightsManager(
            downloader: FixtureModelWeightsDownloader(fixtureRoot: URL(filePath: "/tmp")),
            offerings: [huge])
        #expect(manager.blockReason(for: huge) != nil)
        #expect(!manager.canDownload(huge))
        await manager.download(huge)
        #expect(!ModelWeightsStore.isInstalled("too-big"))
    }
}