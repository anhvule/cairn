@testable import CairnCore
import Evaluations
import Foundation
import FoundationModels
import os

/// A model that Enrichment can be evaluated on.
struct EnrichmentBackend: Sendable {
    var name: String
    var model: any LanguageModel
    var budget: ContextBudget

    static var system: EnrichmentBackend {
        EnrichmentBackend(name: "system", model: SystemLanguageModel.default, budget: .system)
    }
}

/// A title and tags: what a case expects, and what a backend produced.
struct Filing: Codable, Sendable {
    var title: String
    var tags: [String]
    /// Why the backend produced nothing, or `nil`.
    var failure: String? = nil
}

/// One sample note and what a good title and tags for it look like.
///
/// Words are matched from the start of a word, ignoring case, so "budget" also
/// accepts "budgets" and "budgeting".
struct EnrichmentCase: SampleProtocol {
    struct Input: Codable, Sendable, CustomStringConvertible {
        var name: String
        var note: String
        /// Tags already in use on other notes, most used first.
        var existingTags: [String]
        var description: String { "\(name): \(note)" }
    }

    var input: Input
    /// A reference answer. Scoring uses the words below, not this wording.
    var expected: Filing?
    /// Things the title should mention; each is met by any one of its words.
    var titleWords: [[String]]
    /// Topics the tags should cover; each is met by any one of its words.
    var topics: [[String]]
    /// Words that make a further tag acceptable without being required.
    var alsoFine: [String]
}

/// The metrics, all computed in code so a re-run scores the same way.
enum EnrichmentScore {
    /// Share of the title's expected things that it mentions.
    static let titleWords = Metric("TitleWords")
    /// The title is one to eight words long.
    static let titleLength = Metric("TitleLength")
    /// Share of the expected topics covered by a tag.
    static let tagRecall = Metric("TagRecall")
    /// Share of the tags that belong to the note.
    static let tagPrecision = Metric("TagPrecision")
    /// No existing tag was put on a note it doesn't belong to.
    static let noStrayTag = Metric("NoStrayTag")
    /// Share of the existing tags that fit, reused exactly as written.
    static let tagReuse = Metric("TagReuse")
    /// The backend produced a title and tags at all.
    static let produced = Metric("Produced")

    static let all = [titleWords, titleLength, tagRecall, tagPrecision, noStrayTag, tagReuse, produced]

    /// One value from 0 to 1 per metric that applies to the case.
    static func values(_ filing: Filing, for sample: EnrichmentCase) -> [(Metric, Double)] {
        let existing = sample.input.existingTags
        let applicable = existing.filter { tag in sample.topics.contains { mentions(tag, any: $0) } }
        let isProduced = filing.failure == nil
        let titleLengthOK = (1...8).contains(words(filing.title).count)
        let accepted = sample.topics.flatMap { $0 } + sample.alsoFine
        let fitting = filing.tags.filter { mentions($0, any: accepted) }
        let stray = filing.tags.filter { tag in
            !mentions(tag, any: accepted)
                && existing.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }

        var values: [(Metric, Double)] = [
            (titleWords, share(of: sample.titleWords) { mentions(filing.title, any: $0) }),
            (titleLength, titleLengthOK ? 1 : 0),
            (tagRecall, share(of: sample.topics) { topic in
                filing.tags.contains { mentions($0, any: topic) }
            }),
            (tagPrecision, filing.tags.isEmpty ? 0 : Double(fitting.count) / Double(filing.tags.count)),
        ]
        if !existing.isEmpty {
            values.append((noStrayTag, isProduced && stray.isEmpty ? 1 : 0))
        }
        if !applicable.isEmpty {
            values.append((tagReuse, share(of: applicable) { filing.tags.contains($0) }))
        }
        values.append((produced, isProduced ? 1 : 0))
        return values
    }

    private static func share<Item>(of items: [Item], where holds: (Item) -> Bool) -> Double {
        items.isEmpty ? 1 : Double(items.filter(holds).count) / Double(items.count)
    }

    private static func words(_ text: String) -> [Substring] {
        text.precomposedStringWithCanonicalMapping.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
    }

    static func mentions(_ text: String, any alternatives: [String]) -> Bool {
        let haystack = " " + words(text).joined(separator: " ")
        return alternatives.contains { haystack.contains(" " + words($0).joined(separator: " ")) }
    }
}

/// Scores the titles and tags a backend gives the sample notes.
struct EnrichmentEvaluation: Evaluation {
    let backend: EnrichmentBackend
    let cases: [EnrichmentCase]
    /// What the backend produced, by case name, for the failure report.
    let produced = OSAllocatedUnfairLock(initialState: [String: Filing]())

    /// As many tries as the app gives a note that meets a passing error.
    private static let attemptLimit = 3

    var dataset: ArrayLoader<EnrichmentCase> { ArrayLoader(samples: cases) }

    func subject(from sample: EnrichmentCase) async throws -> ModelSubject<Filing> {
        let started = ContinuousClock.now
        let filing = try await file(sample.input)
        produced.withLock { $0[sample.input.name] = filing }
        // Printed at once, so a run that is cut off still leaves these, and with
        // every score, so a run made in parts can be averaged over all its cases.
        let scores = EnrichmentScore.values(filing, for: sample).map { "\($0.0.name)=\($0.1)" }
        let failure = filing.failure.map { " failure=\($0)" } ?? ""
        print("EVAL scored \(sample.input.name) \((ContinuousClock.now - started).components.seconds) s "
            + "\(scores.joined(separator: " ")) | \(filing.title) | \(filing.tags)\(failure)")
        fflush(stdout)
        return ModelSubject(value: filing)
    }

    /// Runs the app's own Enrichment. An error the app would give up on counts
    /// against the backend; an unavailable model stops the case being scored.
    private func file(_ input: EnrichmentCase.Input) async throws -> Filing {
        let enricher = Enricher(model: backend.model, budget: backend.budget)
        var attempt = 1
        while true {
            do {
                let result = try await enricher.enrich(input.note, existingTags: input.existingTags)
                return Filing(title: result.title, tags: result.tags)
            } catch {
                let reason = SummaryError(error)
                switch reason {
                case .unavailable:
                    throw error
                case .busy, .failed:
                    if attempt < Self.attemptLimit {
                        attempt += 1
                        try await Task.sleep(for: .seconds(2))
                        continue
                    }
                case .tooLong, .refused, .unsupportedLanguage:
                    break
                }
                return Filing(title: "", tags: [], failure: "\(reason)")
            }
        }
    }

    var evaluators: [any EvaluatorProtocol<EnrichmentCase, ModelSubject<Filing>>] {
        FilingEvaluator()
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        for metric in EnrichmentScore.all {
            aggregator.computeMean(of: metric)
        }
    }

    /// The means, then every case that lost points and what it got.
    func report(_ result: EvaluationResult) -> String {
        let filings = produced.withLock { $0 }
        var lines = ["backend \(backend.name), context \(backend.budget.contextSize), \(cases.count) cases"]
        for metric in EnrichmentScore.all {
            let mean = result.aggregateValue(.mean(of: metric))
            lines.append("mean \(metric.name) \(String(format: "%.3f", mean))")
        }
        for sample in cases {
            guard let filing = filings[sample.input.name] else {
                lines.append("case \(sample.input.name): not scored")
                continue
            }
            let lost = EnrichmentScore.values(filing, for: sample).filter { $0.1 < 1 }
            guard !lost.isEmpty else { continue }
            let scores = lost.map { "\($0.0.name) \(String(format: "%.2f", $0.1))" }.joined(separator: ", ")
            let failure = filing.failure.map { " failure=\($0)" } ?? ""
            lines.append("case \(sample.input.name): \(scores) | \(filing.title) | \(filing.tags)\(failure)")
        }
        return lines.map { "EVAL " + $0 }.joined(separator: "\n")
    }
}

private struct FilingEvaluator: EvaluatorProtocol {
    func metrics(subject: ModelSubject<Filing>, input: EnrichmentCase) async throws -> [Metric] {
        EnrichmentScore.values(subject.value, for: input).map { $0.0.scoring($0.1) }
    }
}
