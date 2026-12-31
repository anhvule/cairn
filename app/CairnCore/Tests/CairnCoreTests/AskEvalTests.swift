@testable import CairnCore
import Evaluations
import Foundation
import FoundationModels
import Testing

@Suite("Ask evals")
struct AskEvalTests {
    @Test("There are five cases with expected citations")
    func dataset() {
        #expect(AskCase.all.count == 5)
        #expect(Set(AskCase.all.map(\.input.name)).count == 5)
    }

    @Test("A scripted backend cites the expected note")
    func scriptedCites() async throws {
        let model = ScriptedModel(.sequentialText(
            AskCase.all.map { _ in "From your notes about groceries and hiring." }))
        let backend = AskBackend(
            name: "scripted",
            model: model,
            budget: .words(4096),
            embedder: { FakeEmbedder() })
        let evaluation = AskEvaluation(backend: backend, cases: [AskCase.all[0], AskCase.all[1]])
        let result = try await evaluation.run()
        #expect(result.aggregateValue(.mean(of: AskScore.cited)) >= 0.5)
        #expect(result.errors.inferenceFailureCount == 0)
    }
}