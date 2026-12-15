import Foundation
import NaturalLanguage

/// Turns text into vectors for semantic search (the only Cairn-defined model seam).
public protocol Embedder: Sendable {
    var id: String { get }
    var version: String { get }
    var dimension: Int { get }
    func embed(_ texts: [String]) async throws -> [[Float]]
}

/// On-device contextual embeddings from Natural Language.
public final class NLEmbedder: Embedder, @unchecked Sendable {
    public let id = "nl-contextual"
    public let version = "1"
    public let dimension: Int

    private let contextual: NLContextualEmbedding

    public init?() {
        guard let model = NLContextualEmbedding(language: .english) else { return nil }
        contextual = model
        dimension = Int(model.dimension)
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        if !contextual.hasAvailableAssets {
            let assets = try await contextual.requestAssets()
            guard assets == .available else { throw EmbedderError.assetsUnavailable }
        }
        try contextual.load()
        return try texts.map { text in
            let result = try contextual.embeddingResult(for: text, language: .english)
            var sum = [Double](repeating: 0, count: dimension)
            var count = 0
            result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { vector, _ in
                for (index, value) in vector.enumerated() where index < sum.count {
                    sum[index] += value
                }
                count += 1
                return true
            }
            guard count > 0 else { return [Float](repeating: 0, count: dimension) }
            return sum.map { Float($0 / Double(count)) }
        }
    }
}

enum EmbedderError: Error {
    case assetsUnavailable
}

/// Deterministic vectors for tests: hashed word counts in a fixed-size bag.
public struct FakeEmbedder: Embedder {
    public let id: String
    public let version: String
    public let dimension: Int

    public init(id: String = "fake", version: String = "1", dimension: Int = 32) {
        self.id = id
        self.version = version
        self.dimension = dimension
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        texts.map { text in
            var vector = [Float](repeating: 0, count: dimension)
            text.lowercased().enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
                guard let word else { return }
                let bucket = stableHash(word) % dimension
                vector[bucket] += 1
            }
            return vector
        }
    }

    private func stableHash(_ word: String) -> Int {
        word.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
    }
}