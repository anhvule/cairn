@testable import CairnCore
import Foundation
import Testing
#if canImport(CoreAI)
import CoreAI
#endif

/// Natural Language against Core AI. Decision 0017 says how to run it and what
/// it gave. Read the `EVAL` lines; the tests check only that both were scored.
///
/// On an iPhone with the model on it both embedders run live. The simulator can
/// run neither, so there `python/compare_embedders.sh` supplies their vectors.
@MainActor
@Suite("Embedder comparison", .serialized)
struct EmbedderComparisonTests {
    private nonisolated static let environment = ProcessInfo.processInfo.environment
    private nonisolated static let isRequested = environment["CAIRN_EVALS"] == "1"
    private nonisolated static let isLive = CoreAIEmbedder.problem() == nil
    /// Where the texts to embed are written and their vectors read.
    private nonisolated static let recordings = environment["CAIRN_EMBEDDINGS"].map { URL(filePath: $0) }

    enum Contender: String, CaseIterable {
        case naturalLanguage = "natural-language"
        case coreAI = "core-ai"

        /// Nil when it can neither run here nor be read from a recording.
        func make() throws -> (any Embedder)? {
            if isLive {
                switch self {
                case .naturalLanguage: return NLEmbedder()
                case .coreAI: return CoreAIEmbedder()
                }
            }
            guard let file = recordings?.appending(path: "\(rawValue).json"),
                  FileManager.default.fileExists(atPath: file.path) else { return nil }
            return try RecordedEmbedder(contentsOf: file)
        }
    }

    @Test("Writes the texts to embed on a Mac", .enabled(if: isRequested && recordings != nil))
    func writeTexts() throws {
        let texts = [
            "notes": EmbedderComparison.notes.flatMap { NoteChunker.chunks(in: $0) },
            "questions": (EmbedderComparison.askQuestions + EmbedderComparison.extraQuestions).map(\.question),
            "passages": EmbedderComparison.passages,
        ]
        let directory = try #require(Self.recordings)
        try JSONEncoder().encode(texts).write(to: directory.appending(path: "texts.json"))
    }

    @Test("Each question finds its note", .enabled(if: isRequested), .timeLimit(.minutes(5)),
          arguments: Contender.allCases)
    func retrieval(_ contender: Contender) async throws {
        guard let embedder = try contender.make() else {
            print("EVAL \(contender.rawValue) not run: no model and no recording")
            return
        }
        let name = contender.rawValue
        let engine = try await EmbedderComparison.engine(notes: EmbedderComparison.notes) { embedder }
        for (set, questions) in [
            ("ask", EmbedderComparison.askQuestions), ("extra", EmbedderComparison.extraQuestions),
        ] {
            let ranks = try await EmbedderComparison.ranks(questions, in: engine)
            for (question, rank) in zip(questions, ranks) {
                print("EVAL rank,\(name),\(set),\(rank.map(String.init) ?? "none"),\(question.question)")
            }
            print("EVAL retrieval,\(name),\(set),notes,\(EmbedderComparison.notes.count),\(EmbedderComparison.summary(ranks))")
        }
        // As the Ask eval runs them: each case in a store holding only its own notes.
        var ranks: [Int?] = []
        for (sample, question) in zip(
            AskCase.all.filter { !$0.expectedCitedTexts.isEmpty }, EmbedderComparison.askQuestions) {
            let own = try await EmbedderComparison.engine(notes: sample.input.notes) { embedder }
            ranks += try await EmbedderComparison.ranks([question], in: own)
        }
        print("EVAL retrieval,\(name),ask-own-notes,notes,1-2,\(EmbedderComparison.summary(ranks))")

        // Matching words instead of vectors would make the numbers meaningless.
        let question = try #require(EmbedderComparison.askQuestions.first?.question)
        let hits = try await engine.search(question)
        #expect(!hits.isEmpty && hits.allSatisfy { !$0.isKeyword })
    }

    @Test("Search over 1,000 notes", .enabled(if: isRequested), .timeLimit(.minutes(5)),
          arguments: Contender.allCases)
    func searchSpeed(_ contender: Contender) async throws {
        guard let embedder = try contender.make() else { return }
        let many = (0..<1000).map { EmbedderComparison.notes[$0 % EmbedderComparison.notes.count] }
        let questions = (EmbedderComparison.askQuestions + EmbedderComparison.extraQuestions).map(\.question)
        let engine = try await EmbedderComparison.engine(notes: many) { embedder }
        _ = try await engine.search(questions[0])
        print("EVAL speed,\(contender.rawValue),\(Self.isLive ? "search" : "search-without-embedding")-1000-notes,"
            + (try await EmbedderComparison.time(runs: questions.count * 3) {
                _ = try await engine.search(questions[$0 % questions.count])
            }))
    }

    @Test("Embedding speed", .enabled(if: isRequested && isLive), .timeLimit(.minutes(5)),
          arguments: Contender.allCases)
    func embeddingSpeed(_ contender: Contender) async throws {
        let name = contender.rawValue
        let thermal = ProcessInfo.processInfo.thermalState.label
        #if canImport(CoreAI)
        if contender == .coreAI {
            // What the first use after copying the model costs.
            try AIModelCache.default.deleteEntries(
                for: CoreAIEmbedder.directory.appending(path: "sentence.aimodel"))
            let first = try #require(try contender.make())
            print("EVAL speed,\(name),first-ever-embed,"
                + (try await EmbedderComparison.time(runs: 1) { _ in _ = try await first.embed(["hello"]) }))
        }
        #endif
        print("EVAL speed,\(name),load-and-embed-one,"
            + (try await EmbedderComparison.time(runs: 5) { _ in
                _ = try await contender.make()?.embed(["hello"])
            }))
        let embedder = try #require(try contender.make())
        _ = try await embedder.embed(["hello"])
        let questions = (EmbedderComparison.askQuestions + EmbedderComparison.extraQuestions).map(\.question)
        for (what, texts, passes) in [
            ("embed-question", questions, 5), ("embed-80-words", EmbedderComparison.passages, 3),
        ] {
            print("EVAL speed,\(name),\(what),"
                + (try await EmbedderComparison.time(runs: texts.count * passes) {
                    _ = try await embedder.embed([texts[$0 % texts.count]])
                }))
        }
        print("EVAL speed,\(name),thermal,\(thermal),\(ProcessInfo.processInfo.thermalState.label)")
    }
}
