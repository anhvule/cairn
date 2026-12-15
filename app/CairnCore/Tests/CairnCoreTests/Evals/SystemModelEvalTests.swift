@testable import CairnCore
import Evaluations
import Foundation
import FoundationModels
import Testing

/// Compiled into the package tests, for a simulator, and into the app-hosted
/// CairnEvals target, which a phone needs.
@Suite("Model evals on the system model")
struct SystemModelEvalTests {
    /// Set by `TEST_RUNNER_CAIRN_EVALS=1 xcodebuild test …`.
    private static var isRequested: Bool {
        ProcessInfo.processInfo.environment["CAIRN_EVALS"] == "1"
    }

    /// The real run. It checks that every case was scored, not how well: read
    /// the `EVAL` lines. Decision 0006 says how to run it.
    @Test("The system model over the sample notes", .enabled(if: Self.isRequested), .timeLimit(.minutes(15)))
    func systemModel() async throws {
        try #require(SystemLanguageModel.default.availability == .available)
        // A simulator without the model's assets says it's available and has no
        // context window; every note would then fail for that, not the prompt.
        print("EVAL context size \(SystemLanguageModel.default.contextSize)")
        try #require(SystemLanguageModel.default.contextSize > 0)
        let evaluation = EnrichmentEvaluation(backend: .system, cases: EnrichmentCase.all)

        let result = try await evaluation.run()

        print(evaluation.report(result))
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(result.errors.evaluatorFailureCount == 0)
        #expect(evaluation.produced.withLock { $0.count } == EnrichmentCase.all.count)
    }

    @Test("Ask over the sample questions", .enabled(if: Self.isRequested), .timeLimit(.minutes(15)))
    func askSystemModel() async throws {
        try #require(SystemLanguageModel.default.availability == .available)
        try #require(SystemLanguageModel.default.contextSize > 0)
        let evaluation = AskEvaluation(backend: .system, cases: AskCase.all)
        let result = try await evaluation.run()
        print(evaluation.report(result))
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(result.errors.evaluatorFailureCount == 0)
        #expect(evaluation.produced.withLock { $0.count } == AskCase.all.count)
    }
}
