@testable import CairnCore
import Evaluations
import Foundation
import FoundationModels
import Testing
import os

@Suite("Enrichment evals")
struct EnrichmentEvalTests {
    /// Set by `TEST_RUNNER_CAIRN_EVALS=1 xcodebuild test …`.
    private static var isRequested: Bool {
        ProcessInfo.processInfo.environment["CAIRN_EVALS"] == "1"
    }

    /// The real run. It checks that every case was scored, not how well: read
    /// the `EVAL` lines. Decision 0006 says how to run it.
    @Test("The system model over the sample notes", .enabled(if: Self.isRequested), .timeLimit(.minutes(15)))
    func systemModel() async throws {
        try #require(SystemLanguageModel.default.availability == .available)
        let evaluation = EnrichmentEvaluation(backend: .system, cases: EnrichmentCase.all)

        let result = try await evaluation.run()

        print(evaluation.report(result))
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(result.errors.evaluatorFailureCount == 0)
        #expect(evaluation.produced.withLock { $0.count } == EnrichmentCase.all.count)
    }

    @Test("There are twenty distinct cases, each with an expected title and tags")
    func dataset() {
        let cases = EnrichmentCase.all
        #expect(cases.count == 20)
        #expect(Set(cases.map(\.input.name)).count == 20)
        #expect(Set(cases.map(\.input.note)).count == 20)
        for sample in cases {
            #expect(sample.expected?.title.isEmpty == false, "\(sample.input.name)")
            #expect(!sample.titleWords.isEmpty && !sample.topics.isEmpty, "\(sample.input.name)")
        }
    }

    @Test("The reference answers score full marks, so every case can be passed")
    func referencesPass() {
        for sample in EnrichmentCase.all {
            for (metric, value) in EnrichmentScore.values(sample.expected!, for: sample) {
                #expect(value == 1, "\(sample.input.name) \(metric)")
            }
        }
    }

    private func evaluate(
        _ model: ScriptedModel,
        cases: [EnrichmentCase]
    ) async throws -> (EnrichmentEvaluation, EvaluationResult) {
        let backend = EnrichmentBackend(name: "scripted", model: model, budget: .words(4096))
        let evaluation = EnrichmentEvaluation(backend: backend, cases: cases)
        return (evaluation, try await evaluation.run())
    }

    private func named(_ names: String...) -> [EnrichmentCase] {
        EnrichmentCase.all.filter { names.contains($0.input.name) }
    }

    @Test("Any backend can be scored, and a copied existing tag loses points")
    func scoresAnotherBackend() async throws {
        let json = enrichmentJSON(title: "Grocery list", tags: ["Groceries", "Budgets"])
        let (evaluation, result) = try await evaluate(
            ScriptedModel(enrichment: { _ in json }), cases: named("groceries"))

        func mean(_ metric: Metric) -> Double { result.aggregateValue(.mean(of: metric)) }
        #expect(mean(EnrichmentScore.titleWords) == 1)
        #expect(mean(EnrichmentScore.tagRecall) == 1)
        #expect(mean(EnrichmentScore.tagPrecision) == 0.5)
        #expect(mean(EnrichmentScore.noStrayTag) == 0)
        #expect(mean(EnrichmentScore.produced) == 1)
        // Scored as the app would store it: respelled to the existing tag.
        #expect(evaluation.report(result).contains(#""budget""#))
    }

    @Test("A note the backend refuses counts against it instead of being left out")
    func refusalScoresZero() async throws {
        let refusal = LanguageModelError.guardrailViolation(.init(debugDescription: "scripted"))
        let json = enrichmentJSON(title: "Grocery list", tags: ["groceries"])
        let model = ScriptedModel(enrichment: { request in
            if request.prompt.contains("Dentist") { throw refusal }
            return json
        })
        let (evaluation, result) = try await evaluate(model, cases: named("groceries", "dentist"))

        #expect(result.aggregateValue(.mean(of: EnrichmentScore.produced)) == 0.5)
        #expect(result.aggregateValue(.mean(of: EnrichmentScore.titleWords)) == 0.5)
        #expect(result.errors.inferenceFailureCount == 0)
        #expect(evaluation.report(result).contains("failure=refused"))
    }

    @Test("A one-off error is retried, as the app does")
    func oneOffErrorIsRetried() async throws {
        struct OneOff: Error {}
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let json = enrichmentJSON(title: "Grocery list", tags: ["groceries"])
        let model = ScriptedModel(enrichment: { _ in
            if calls.withLock({ $0 += 1; return $0 == 1 }) { throw OneOff() }
            return json
        })
        let (_, result) = try await evaluate(model, cases: named("groceries"))

        #expect(result.aggregateValue(.mean(of: EnrichmentScore.produced)) == 1)
    }
}
