@testable import CairnCore
import Evaluations
import Testing

/// MLX eval harness using scripted models until device weights are installed ([#16](https://github.com/anhvule/cairn/issues/16)).
@Suite("MLX backend evals (scripted)")
struct MLXScriptedEvalTests {
    @Test("Enrichment completes on scripted MLX", .timeLimit(.minutes(2)))
    func enrichmentMLX() async throws {
        let evaluation = EnrichmentEvaluation(backend: .mlxScripted, cases: [EnrichmentCase.all[0]])
        let result = try await evaluation.run()
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(evaluation.produced.withLock { $0.count } == 1)
    }
}