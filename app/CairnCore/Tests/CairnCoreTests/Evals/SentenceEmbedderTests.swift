@testable import CairnCore
import Foundation
import Testing

/// Token ids and vectors the original PyTorch model gave for some sentences.
/// `python/check_embedder.py` writes the file.
private struct Reference: Decodable {
    struct Case: Decodable {
        let text: String
        let ids: [Int32]
        let embedding: [Float]
    }

    let maxTokens: Int
    /// Only the entries the sentences use.
    let vocabulary: [String: Int32]
    let cases: [Case]

    static func load() throws -> Reference {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: BundleToken.self)
        #endif
        let url = try #require(bundle.url(forResource: "sentence-embedder-reference", withExtension: "json"))
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }
}

private final class BundleToken {}

@Suite("Sentence embedder")
struct SentenceEmbedderTests {
    @Test("Text is cut into the tokens the model was trained on")
    func tokens() throws {
        let reference = try Reference.load()
        let tokenizer = try #require(WordPieceTokenizer(vocabulary: Dictionary(
            uniqueKeysWithValues: reference.vocabulary.map { (Array($0.key.unicodeScalars), $0.value) })))
        #expect(!reference.cases.isEmpty)
        for sample in reference.cases {
            #expect(tokenizer.ids(for: sample.text, limit: reference.maxTokens) == sample.ids, "\(sample.text)")
        }
    }

    /// Needs an iPhone with the model copied to it; `python/README.md` says how.
    @Test("Vectors match the original PyTorch model",
          .enabled(if: CoreAIEmbedder.problem() == nil, "needs an iPhone with the model on it"),
          .timeLimit(.minutes(2)))
    func parity() async throws {
        let reference = try Reference.load()
        let embedder = try #require(CoreAIEmbedder())
        let vectors = try await embedder.embed(reference.cases.map(\.text))
        try #require(vectors.count == reference.cases.count)
        var lowest: Float = 1
        for (sample, vector) in zip(reference.cases, vectors) {
            #expect(vector.count == embedder.dimension)
            let cosine = VectorMath.cosine(vector, sample.embedding)
            #expect(cosine > 0.99, "\(sample.text)")
            lowest = min(lowest, cosine)
            print("EVAL parity \(cosine) \(sample.text.prefix(40).debugDescription)")
        }
        print("EVAL parity lowest \(lowest) over \(vectors.count) sentences")
    }
}
