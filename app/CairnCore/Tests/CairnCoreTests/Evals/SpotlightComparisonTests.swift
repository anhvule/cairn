@testable import CairnCore
import CoreSpotlight
import Foundation
import FoundationModels
import os
import Testing

/// Ask's two ways of finding notes, over the same notes and questions. Decision
/// 0013 says how to run it and what it gave. Read the `EVAL` lines.
///
/// Both go through `CairnEngine.ask`. The model is a script that answers at once,
/// so the times are those of finding the notes. With Spotlight the model also
/// writes the search, and the script writes it by rule from the question, which
/// is not what a real model would write.
@MainActor
@Suite("Spotlight comparison", .serialized)
struct SpotlightComparisonTests {
    private nonisolated static let environment = ProcessInfo.processInfo.environment
    private nonisolated static let isRequested = environment["CAIRN_EVALS"] == "1"
    private static let domain = "dev.cairn.evals"
    /// How long Spotlight may take to index the notes, or to forget them.
    private static let patience = Duration.seconds(900)

    enum Contender: String, CaseIterable {
        /// Vectors from `python/compare_embedders.sh`, or made live on a phone.
        case cairnVectors = "cairn-natural-language"
        /// What Cairn falls back to without an embedder.
        case cairnWords = "cairn-words"
        /// The tool's search by meaning, with content words as the fallback its
        /// schema asks for.
        case spotlightMeaning = "spotlight-meaning"
        /// The tool's search for any of the content words.
        case spotlightWords = "spotlight-words"

        /// The search the model would write; nil when Cairn searches by itself.
        var search: (@Sendable (String) -> String)? {
            switch self {
            case .cairnVectors, .cairnWords: nil
            case .spotlightMeaning: SpotlightSearch.byMeaning
            case .spotlightWords: SpotlightSearch.byWords
            }
        }
    }

    @Test("Each question finds its note", .enabled(if: isRequested), .timeLimit(.minutes(60)))
    func retrieval() async throws {
        try await withCleanSpotlight { try await compare($0) }
    }

    /// The Ask cases answered by the real model, one at a time.
    @Test("The system model answers with either way of finding notes",
          .enabled(if: isRequested), .timeLimit(.minutes(60)))
    func answers() async throws {
        let model = SystemLanguageModel.default
        guard model.availability == .available, model.contextSize > 0 else {
            print("EVAL answers not run: system model \(model.availability), context size \(model.contextSize)")
            return
        }
        try await withCleanSpotlight { index in
            for backend in AskRetrievalBackend.allCases {
                let engine = try await Self.engine(
                    model, budget: .system, embedder: Self.naturalLanguage(),
                    spotlight: backend == .spotlightTool ? index : nil)
                engine.askRetrievalBackend = backend
                if backend == .spotlightTool { try await waitUntilIndexed(engine) }
                try await answer(backend, in: engine)
            }
        }
    }

    private func answer(_ backend: AskRetrievalBackend, in engine: CairnEngine) async throws {
        var totals: [String: Double] = [:]
        var times: [Double] = []
        for sample in AskCase.all {
            var outcome = AskOutcome(answer: "", citedTexts: [], failure: "empty")
            let start = ContinuousClock.now
            do {
                for try await answer in engine.ask(sample.input.question, conversation: AskConversationBox()) {
                    outcome = AskOutcome(
                        answer: answer.text, citedTexts: answer.citations.map(\.passage), failure: nil)
                }
            } catch {
                outcome.failure = String(describing: error)
            }
            times.append((ContinuousClock.now - start) / .seconds(1))
            let scores = AskScore.values(outcome, for: sample)
            for (metric, value) in scores { totals[metric.name, default: 0] += value }
            print("EVAL answer,\(backend.rawValue),\(sample.input.name),"
                + scores.map { "\($0.0.name),\($0.1)" }.joined(separator: ",")
                + ",cited,\(outcome.citedTexts.count),\(outcome.failure ?? outcome.answer)")
        }
        times.sort()
        print("EVAL answers,\(backend.rawValue),"
            + AskScore.all.map { String(format: "%@,%.3f", $0.name, totals[$0.name, default: 0] / Double(AskCase.all.count)) }
                .joined(separator: ",")
            + String(format: ",median_s,%.2f,max_s,%.2f", times[times.count / 2], times[times.count - 1]))
    }

    /// Runs `work` with an index of its own, and empties that index afterwards.
    private func withCleanSpotlight(_ work: (SpotlightIndex) async throws -> Void) async throws {
        // Spotlight searches everything the app has indexed, so on a phone with
        // notes in it, real ones would be found and mixed into the results.
        try await eventually(within: Self.patience, every: .seconds(1)) { await indexed("dev.cairn.notes") != nil }
        try #require(await indexed("dev.cairn.notes") == [], "this device has notes in Spotlight")
        let index = SpotlightIndex(domain: Self.domain)
        try await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.domain])
        do {
            try await work(index)
        } catch {
            try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.domain])
            throw error
        }
        try await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.domain])
        try await eventually(within: Self.patience, every: .seconds(1)) { await indexed(Self.domain) == [] }
        print("EVAL cleanup,\(Self.domain),items left,0")
    }

    private func waitUntilIndexed(_ engine: CairnEngine) async throws {
        let ids = Set(engine.notes.map(\.id.uuidString))
        try await eventually(within: Self.patience, every: .seconds(1)) { await indexed(Self.domain) == ids }
    }

    private func compare(_ index: SpotlightIndex) async throws {
        for contender in [Contender.cairnVectors, .cairnWords] {
            let embedder = contender == .cairnVectors ? try Self.naturalLanguage() : nil
            guard embedder != nil || contender == .cairnWords else {
                print("EVAL \(contender.rawValue) not run: no embeddings here and no recording")
                continue
            }
            let engine = try await Self.engine(Self.scripted(.text(["Found."])), embedder: embedder)
            try await score(contender, in: engine)
        }

        // One engine for both kinds of search, so the notes are indexed once.
        let search = OSAllocatedUnfairLock<@Sendable (String) -> String>(initialState: SpotlightSearch.byMeaning)
        let model = Self.scripted(.call(tool: "spotlight_search") { prompt in search.withLock { $0 }(prompt) })
        let start = ContinuousClock.now
        let engine = try await Self.engine(model, spotlight: index)
        engine.askRetrievalBackend = .spotlightTool
        try await waitUntilIndexed(engine)
        print("EVAL indexed,\(engine.notes.count) notes,seconds until Spotlight finds them,"
            + String(format: "%.1f", (ContinuousClock.now - start) / .seconds(1)))
        for contender in Contender.allCases {
            guard let written = contender.search else { continue }
            search.withLock { $0 = written }
            try await score(contender, in: engine)
        }

        // An edit and a deletion reach the real index too.
        let edited = engine.notes[0].id, deleted = engine.notes[1].id
        try engine.setText("Zanzibar ferry timetable", of: edited)
        try engine.delete(deleted)
        try await waitUntilIndexed(engine)
        let found = await identifiers(matching: "domainIdentifier == '\(Self.domain)' && textContent == 'zanzibar'cdw")
        #expect(found == [edited.uuidString])
        print("EVAL updates,edited note found by its new words,\(found == [edited.uuidString]),deleted note gone,true")
    }

    /// Its Enrichment leaves the notes as they are.
    private static func scripted(_ reply: ScriptedModel.Reply) -> ScriptedModel {
        var model = ScriptedModel(reply)
        model.plainEnrichment = enrichmentJSON(title: "", summary: "")
        return model
    }

    private static func engine(
        _ model: any LanguageModel, budget: ContextBudget = .words(4096),
        embedder: (any Embedder)? = nil, spotlight: SpotlightIndex? = nil
    ) async throws -> CairnEngine {
        let engine = try CairnEngine(
            storage: .inMemory, model: model, availability: { .available },
            contextBudget: budget, embedder: { embedder }, spotlight: spotlight)
        for note in EmbedderComparison.notes { _ = try engine.capture(text: note) }
        await engine.enrichPending()
        await engine.indexPending()
        return engine
    }

    private func score(_ contender: Contender, in engine: CairnEngine) async throws {
        for (set, questions) in [
            ("ask", EmbedderComparison.askQuestions), ("extra", EmbedderComparison.extraQuestions),
        ] {
            try await score(questions, set: set, name: contender.rawValue, in: engine)
        }
    }

    private func score(
        _ questions: [RetrievalQuestion], set: String, name: String, in engine: CairnEngine
    ) async throws {
        var ranks: [Int?] = []
        var cited: [Int] = []
        var times: [Double] = []
        for question in questions {
            var latest: Answer?
            for _ in 0..<3 {
                let start = ContinuousClock.now
                latest = nil
                for try await answer in engine.ask(question.question, conversation: AskConversationBox()) {
                    latest = answer
                }
                times.append((ContinuousClock.now - start) / .milliseconds(1))
            }
            let found = try #require(latest).notes
            let rank = found.firstIndex { note in question.answeredBy.contains { note.text.contains($0) } }
            ranks.append(rank.map { $0 + 1 })
            cited.append(found.count)
            print("EVAL rank,\(name),\(set),\(rank.map { String($0 + 1) } ?? "none"),of,\(found.count),\(question.question)")
        }
        times.sort()
        print("EVAL retrieval,\(name),\(set),\(EmbedderComparison.summary(ranks)),"
            + String(format: "notes_cited_mean,%.1f", Double(cited.reduce(0, +)) / Double(cited.count)))
        print("EVAL speed,\(name),\(set),"
            + String(format: "runs,%d,median_ms,%.2f,max_ms,%.2f", times.count, times[times.count / 2], times[times.count - 1]))
    }

    /// Identifiers of the items Spotlight holds in a domain. Nil when it doesn't
    /// say within two minutes: a query waits until everything written before it
    /// is indexed, which a busy Mac's simulator does at the lowest priority.
    private func indexed(_ domain: String) async -> Set<String>? {
        await identifiers(matching: "domainIdentifier == '\(domain)'")
    }

    private func identifiers(matching text: String) async -> Set<String>? {
        nonisolated(unsafe) let query = CSSearchQuery(queryString: text, queryContext: CSSearchQueryContext())
        // Not `query.isCancelled`: that is also true once the results have ended.
        let gaveUp = OSAllocatedUnfairLock(initialState: false)
        let limit = Task {
            try await Task.sleep(for: .seconds(120))
            gaveUp.withLock { $0 = true }
            query.cancel()
        }
        defer { limit.cancel() }
        var ids: Set<String> = []
        do {
            for try await result in query.results { ids.insert(result.item.uniqueIdentifier) }
        } catch {
            if !gaveUp.withLock({ $0 }) { print("EVAL query failed: \(error)") }
            return nil
        }
        return gaveUp.withLock { $0 } ? nil : ids
    }

    private static func naturalLanguage() throws -> (any Embedder)? {
        guard let directory = environment["CAIRN_EMBEDDINGS"] else {
            #if targetEnvironment(simulator)
            return nil
            #else
            return NLEmbedder()
            #endif
        }
        return try RecordedEmbedder(contentsOf: URL(filePath: directory).appending(path: "natural-language.json"))
    }
}

/// Searches for `SpotlightSearchTool`, written by rule from the question. The
/// rule and its word list were fixed before the first run; don't tune them.
enum SpotlightSearch {
    static func byMeaning(of prompt: String) -> String {
        let question = question(in: prompt)
        return search(["type": "semanticSimilar", "value": [
            "contentType": "all", "query": question, "keywords": contentWords(question),
            // The middle of the range the schema calls typical, and no limit.
            "maxDistance": 0.75, "maxCount": 0,
        ] as [String: Any]])
    }

    static func byWords(of prompt: String) -> String {
        search(["type": "operation", "value": [
            "logic": "any",
            "children": contentWords(question(in: prompt)).map {
                ["type": "allText", "value": ["terms": [$0]]] as [String: Any]
            },
        ] as [String: Any]])
    }

    private static func search(_ root: [String: Any]) -> String {
        let arguments: [String: Any] = ["query": ["type": "search", "value": [
            "root": root,
            "modelComposition": ["type": "nonTemporal", "value": [
                "models": [["type": "semantic", "value": ["weight": 1.0]]],
            ]],
        ] as [String: Any]]]
        let data = try! JSONSerialization.data(withJSONObject: arguments)
        return String(decoding: data, as: UTF8.self)
    }

    static func question(in prompt: String) -> String {
        prompt.components(separatedBy: "Question: ").last ?? prompt
    }

    static func contentWords(_ question: String) -> [String] {
        let words = question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let content = words.filter { !functionWords.contains($0) }
        return content.isEmpty ? words : content
    }

    private static let functionWords: Set<String> = [
        "a", "about", "an", "and", "any", "are", "at", "be", "could", "did", "do", "does", "for", "from",
        "get", "have", "his", "how", "i", "in", "is", "it", "me", "might", "more", "much", "my", "need",
        "note", "of", "on", "or", "should", "than", "the", "their", "to", "us", "was", "we", "what", "when",
        "where", "which", "why", "will", "with", "write",
    ]
}
