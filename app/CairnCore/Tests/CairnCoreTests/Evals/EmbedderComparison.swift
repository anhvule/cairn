@testable import CairnCore
import Foundation

/// A question and the notes, any of which answers it.
struct RetrievalQuestion {
    let question: String
    /// Words found in those notes and no others.
    let answeredBy: [String]
}

enum EmbedderComparison {
    /// The notes of the Ask cases and the Enrichment cases in one store, so that
    /// there are more notes than the 20 Ask is given.
    static let notes = AskCase.all.flatMap(\.input.notes) + EnrichmentCase.all.map(\.input.note)

    /// The Ask cases that have an answer to find.
    static let askQuestions = AskCase.all.filter { !$0.expectedCitedTexts.isEmpty }.map {
        RetrievalQuestion(question: $0.input.question, answeredBy: $0.expectedCitedTexts)
    }

    /// One question per Enrichment note, worded unlike the note. Written before
    /// either embedder had been run on them; don't change one to raise a score.
    static let extraQuestions = [
        RetrievalQuestion(question: "Where are we wasting money on servers?", answeredBy: ["staging cluster", "cloud infra"]),
        RetrievalQuestion(question: "What do I need to buy at the supermarket?", answeredBy: ["oat flour", "oat milk"]),
        RetrievalQuestion(question: "When is my teeth cleaning?", answeredBy: ["Dentist"]),
        RetrievalQuestion(question: "What is wrong with my bicycle?", answeredBy: ["Rear brake"]),
        RetrievalQuestion(question: "How did the mobile developer candidate do?", answeredBy: ["actor reentrancy"]),
        RetrievalQuestion(question: "Where might the team retreat be?", answeredBy: ["Da Lat"]),
        RetrievalQuestion(question: "How do I make the noodle soup stock?", answeredBy: ["star anise"]),
        RetrievalQuestion(question: "What did I read about building routines?", answeredBy: ["level of your systems"]),
        RetrievalQuestion(question: "Which travel document do I have to renew?", answeredBy: ["Passport"]),
        RetrievalQuestion(question: "What is stopping us from shipping?", answeredBy: ["Release blocker"]),
        RetrievalQuestion(question: "How was my workout?", answeredBy: ["Squats"]),
        RetrievalQuestion(question: "How much more will my apartment cost?", answeredBy: ["Landlord"]),
        RetrievalQuestion(question: "What should change on the onboarding screens?", answeredBy: ["empty state"]),
        RetrievalQuestion(question: "What could I get my father for his birthday?", answeredBy: ["fountain pen"]),
        RetrievalQuestion(question: "Why is my plant sick?", answeredBy: ["Tomato leaves"]),
        RetrievalQuestion(question: "What does the person I manage want from their career?", answeredBy: ["1:1 with Sam"]),
        RetrievalQuestion(question: "What was my idea for translating food menus?", answeredBy: ["App idea"]),
        RetrievalQuestion(question: "Khách hàng muốn gì trước cuối tháng?", answeredBy: ["Họp với khách hàng"]),
        RetrievalQuestion(question: "Tôi cần mua gì cho bọn trẻ?", answeredBy: ["lồng đèn"]),
        RetrievalQuestion(question: "Which department spent more than planned?", answeredBy: ["Quarterly numbers"]),
    ]

    /// The longest passages the chunker makes: 80 words.
    static let passages: [String] = {
        let words = EnrichmentCase.all.flatMap { $0.input.note.split(separator: " ") }
        return stride(from: 0, to: words.count - 80, by: 20).map {
            words[$0..<$0 + 80].joined(separator: " ")
        }
    }()

    @MainActor
    static func engine(
        notes: [String], embedder: @escaping @Sendable () -> (any Embedder)?
    ) async throws -> CairnEngine {
        // AI features off: only search is measured, so nothing else may run.
        let engine = try CairnEngine(
            storage: .inMemory, availability: { .appleIntelligenceOff }, embedder: embedder)
        for note in notes { _ = try engine.capture(text: note) }
        await engine.indexPending()
        return engine
    }

    /// Where the first right note came, from 1, among those Ask would be given.
    /// Nil when it wasn't there, or when search fell back to matching words.
    @MainActor
    static func ranks(_ questions: [RetrievalQuestion], in engine: CairnEngine) async throws -> [Int?] {
        var ranks: [Int?] = []
        for question in questions {
            let hits = try await engine.search(question.question)
            let rank = hits.firstIndex { hit in
                !hit.isKeyword && question.answeredBy.contains { hit.note.text.contains($0) }
            }
            ranks.append(rank.map { $0 + 1 })
        }
        return ranks
    }

    static func summary(_ ranks: [Int?]) -> String {
        let count = Double(ranks.count)
        func hitRate(_ k: Int) -> Double { Double(ranks.filter { ($0 ?? .max) <= k }.count) / count }
        let reciprocal = ranks.reduce(0) { $0 + ($1.map { 1 / Double($0) } ?? 0) } / count
        return String(
            format: "questions,%d,hit@20,%.3f,hit@3,%.3f,hit@1,%.3f,MRR,%.3f",
            ranks.count, hitRate(20), hitRate(3), hitRate(1), reciprocal)
    }

    /// Median and slowest of `runs` timings of `work`, in milliseconds.
    @MainActor
    static func time(runs: Int, _ work: (Int) async throws -> Void) async rethrows -> String {
        var times: [Double] = []
        for run in 0..<runs {
            let start = ContinuousClock.now
            try await work(run)
            times.append((ContinuousClock.now - start) / .milliseconds(1))
        }
        times.sort()
        return String(format: "runs,%d,median_ms,%.2f,max_ms,%.2f", runs, times[runs / 2], times[runs - 1])
    }
}

/// Vectors made beforehand on a Mac, for a simulator that can run neither
/// embedder. `python/compare_embedders.sh` makes them.
struct RecordedEmbedder: Embedder {
    private struct Recording: Decodable {
        let texts: [String]
        let vectors: [[Float]]
    }

    let id: String
    let version = "recorded"
    let dimension: Int
    private let vectors: [String: [Float]]

    init(contentsOf url: URL) throws {
        let recording = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
        id = url.deletingPathExtension().lastPathComponent
        dimension = recording.vectors.first?.count ?? 0
        vectors = Dictionary(zip(recording.texts, recording.vectors)) { first, _ in first }
    }

    func embed(_ texts: [String]) async throws -> [[Float]] {
        try texts.map {
            guard let vector = vectors[$0] else { throw EmbedderError.assetsUnavailable }
            return vector
        }
    }
}
