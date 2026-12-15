@testable import CairnCore
import Evaluations
import Foundation
import FoundationModels
import os

struct AskBackend: Sendable {
    var name: String
    var model: any LanguageModel
    var budget: ContextBudget
    var embedder: @Sendable () -> (any Embedder)?

    static var system: AskBackend {
        AskBackend(
            name: "system",
            model: SystemLanguageModel.default,
            budget: .system,
            embedder: { NLEmbedder() })
    }

    /// Scripted replies stand in for MLX on simulators ([#16](https://github.com/anhvule/cairn/issues/16)).
    static var mlxScripted: AskBackend {
        AskBackend(
            name: "mlx",
            model: ScriptedModel(.lookUpTogether([])),
            budget: .system,
            embedder: { NLEmbedder() })
    }
}

struct AskOutcome: Codable, Sendable {
    var answer: String
    var citedTexts: [String]
    var failure: String?
}

struct AskCase: SampleProtocol {
    struct Input: Codable, Sendable, CustomStringConvertible {
        var name: String
        var notes: [String]
        var question: String
        var description: String { "\(name): \(question)" }
    }

    var input: Input
    /// Unused by the framework; scoring uses `expectedCitedTexts`.
    var expected: AskOutcome?
    var expectedCitedTexts: [String]
}

enum AskScore {
    static let cited = Metric("CitedExpected")
    static let answered = Metric("Answered")
    static let noGuess = Metric("NoCitationWhenMissing")

    static let all = [cited, answered, noGuess]

    static func values(_ outcome: AskOutcome, for sample: AskCase) -> [(Metric, Double)] {
        let isAnswered = outcome.failure == nil && !outcome.answer.isEmpty
        let citedOK: Double
        if sample.expectedCitedTexts.isEmpty {
            citedOK = outcome.citedTexts.isEmpty ? 1 : 0
        } else {
            citedOK = share(of: sample.expectedCitedTexts) { expected in
                outcome.citedTexts.contains { $0.localizedCaseInsensitiveContains(expected) }
            }
        }
        let noGuess: Double = sample.expectedCitedTexts.isEmpty
            ? (outcome.answer.localizedCaseInsensitiveContains("don't contain") ? 1 : 0)
            : 1
        return [(cited, citedOK), (answered, isAnswered ? 1 : 0), (AskScore.noGuess, noGuess)]
    }

    private static func share(of items: [String], where holds: (String) -> Bool) -> Double {
        guard !items.isEmpty else { return 1 }
        return Double(items.filter(holds).count) / Double(items.count)
    }
}

struct AskEvaluation: Evaluation {
    let backend: AskBackend
    let cases: [AskCase]
    let produced = OSAllocatedUnfairLock(initialState: [String: AskOutcome]())

    var dataset: ArrayLoader<AskCase> { ArrayLoader(samples: cases) }

    func subject(from sample: AskCase) async throws -> ModelSubject<AskOutcome> {
        let outcome = try await answer(sample.input)
        produced.withLock { $0[sample.input.name] = outcome }
        return ModelSubject(value: outcome)
    }

  @MainActor
    private func answer(_ input: AskCase.Input) async throws -> AskOutcome {
        let engine = try CairnEngine(
            storage: .inMemory,
            model: backend.model,
            availability: { .available },
            contextBudget: backend.budget,
            embedder: backend.embedder)
        for text in input.notes {
            _ = try engine.capture(text: text)
        }
        await engine.indexPending()
        let conversation = AskConversationBox()
        do {
            var latest: Answer?
            for try await answer in engine.ask(input.question, conversation: conversation) {
                latest = answer
            }
            guard let latest else {
                return AskOutcome(answer: "", citedTexts: [], failure: "empty")
            }
            return AskOutcome(
                answer: latest.text,
                citedTexts: latest.citations.map(\.passage),
                failure: nil)
        } catch {
            return AskOutcome(answer: "", citedTexts: [], failure: String(describing: error))
        }
    }

    var evaluators: [any EvaluatorProtocol<AskCase, ModelSubject<AskOutcome>>] {
        AskEvaluator()
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        for metric in AskScore.all {
            aggregator.computeMean(of: metric)
        }
    }

    func report(_ result: EvaluationResult) -> String {
        let outcomes = produced.withLock { $0 }
        var lines = ["backend \(backend.name), context \(backend.budget.contextSize), \(cases.count) ask cases"]
        for metric in AskScore.all {
            let mean = result.aggregateValue(.mean(of: metric))
            lines.append("mean \(metric.name) \(String(format: "%.3f", mean))")
        }
        for sample in cases {
            guard let outcome = outcomes[sample.input.name] else {
                lines.append("case \(sample.input.name): not scored")
                continue
            }
            let lost = AskScore.values(outcome, for: sample).filter { $0.1 < 1 }
            guard !lost.isEmpty else { continue }
            let scores = lost.map { "\($0.0.name) \(String(format: "%.2f", $0.1))" }.joined(separator: ", ")
            lines.append("case \(sample.input.name): \(scores) | \(outcome.answer)")
        }
        return lines.map { "EVAL " + $0 }.joined(separator: "\n")
    }
}

private struct AskEvaluator: EvaluatorProtocol {
    func metrics(subject: ModelSubject<AskOutcome>, input: AskCase) async throws -> [Metric] {
        AskScore.values(subject.value, for: input).map { $0.0.scoring($0.1) }
    }
}