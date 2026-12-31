@testable import CairnCore
import Evaluations
import Foundation
import FoundationModels
import Testing

private let mlxEvalModel: URL? = {
    guard let name = ProcessInfo.processInfo.environment["CAIRN_MLX_MODEL"], !name.isEmpty else { return nil }
    return name.hasPrefix("/") ? URL(filePath: name) : ModelWeightsStore.folder(for: name)
}()

/// The MLX backend with real weights ([#16](https://github.com/anhvule/cairn/issues/16)).
/// Off unless `TEST_RUNNER_CAIRN_MLX_MODEL` names a model: a folder in the app's
/// `Documents/models`, or a full path. Decision 0016 says where it can run.
@MainActor
@Suite("Model evals on MLX", .enabled(if: mlxEvalModel != nil), .serialized)
struct MLXModelEvalTests {
    init() {
        #if targetEnvironment(simulator)
        MLXModel.useCPU()
        #endif
    }

    /// Checks that every case was scored, not how well: read the `EVAL` lines.
    @Test("Enrichment over the sample notes", .timeLimit(.minutes(60)))
    func enrichment() async throws {
        let directory = try #require(mlxEvalModel)
        let evaluation = EnrichmentEvaluation(
            backend: EnrichmentBackend(
                name: "mlx \(directory.lastPathComponent)", model: MLXModel.make(directory: directory),
                budget: MLXModel.budget(directory: directory)),
            cases: EnrichmentCase.all)
        let result = try await evaluation.run()
        print(evaluation.report(result))
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(result.errors.evaluatorFailureCount == 0)
        #expect(evaluation.produced.withLock { $0.count } == EnrichmentCase.all.count)
    }

    @Test("Ask over the sample questions", .timeLimit(.minutes(60)))
    func ask() async throws {
        let directory = try #require(mlxEvalModel)
        let evaluation = AskEvaluation(
            backend: AskBackend(
                name: "mlx \(directory.lastPathComponent)", model: MLXModel.make(directory: directory),
                budget: MLXModel.budget(directory: directory), embedder: { NLEmbedder() }),
            cases: AskCase.all)
        let result = try await evaluation.run()
        print(evaluation.report(result))
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(result.errors.evaluatorFailureCount == 0)
        #expect(evaluation.produced.withLock { $0.count } == AskCase.all.count)
    }

    @Test("The benchmark suite, one pass", .timeLimit(.minutes(60)))
    func benchmark() async throws {
        let directory = try #require(mlxEvalModel)
        let runner = BenchmarkRunner(
            backend: "mlx \(directory.lastPathComponent)", model: MLXModel.make(directory: directory),
            availability: { .available })
        var samples: [BenchmarkSample] = []
        for try await sample in runner.run(.passes(1)) { samples.append(sample) }
        for line in BenchmarkSuite.csv(samples).split(separator: "\n") { print("CSV \(line)") }
        #expect(samples.count == BenchmarkSuite.prompts.count)
        #expect(samples.allSatisfy { $0.inputTokens > 0 && $0.outputTokens > 0 })
        // Cairn asks Qwen3 not to think.
        #expect(samples.allSatisfy { $0.reasoningTokens == 0 })
    }

    @Test("Damaged weights and too little memory are reported, not a crash")
    func loadFailures() async throws {
        let directory = try #require(mlxEvalModel)
        let damaged = URL.temporaryDirectory.appending(path: "damaged-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: damaged, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: damaged) }
        for file in ["config.json", "tokenizer.json", "tokenizer_config.json"] {
            try FileManager.default.copyItem(at: directory.appending(path: file), to: damaged.appending(path: file))
        }
        // The header survives and most of the weights are gone, as after a cut-off copy.
        let weights = try FileHandle(forReadingFrom: directory.appending(path: "model.safetensors"))
        try weights.read(upToCount: 1_048_576)?.write(to: damaged.appending(path: "model.safetensors"))

        #expect(await failure(of: damaged, availableMemory: nil) == .mlxLoadFailed)
        #expect(await failure(of: damaged, availableMemory: 1_000_000) == .mlxNotEnoughMemory)
    }

    /// What the loader is told, once the request has failed for the same reason.
    private func failure(of directory: URL, availableMemory: UInt64?) async -> ModelAvailability? {
        let loader = MLXLanguageModelLoader(root: directory.deletingLastPathComponent(), runsHere: true)
        let model = MLXModel.make(
            directory: directory, availableMemory: { availableMemory },
            loadFailed: { await loader.recordFailure($0) })
        do {
            _ = try await LanguageModelSession(model: model).respond(to: "Hello")
            return nil
        } catch {
            let reason = SummaryError(error).unavailableReason
            #expect(reason != nil, "\(String(reflecting: error))")
            return loader.recordedFailure == reason ? reason : nil
        }
    }
}
