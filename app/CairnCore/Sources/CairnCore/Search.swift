import Foundation

/// One search hit: a note, the passage that matched, and a relevance score.
public struct SearchResult: Identifiable, Hashable, Sendable {
    public var id: Note.ID { note.id }
    public let note: Note
    public let passage: String
    /// Higher is better. Semantic and keyword scores are not comparable across modes.
    public let score: Float
    /// True when the hit came from word matching instead of embeddings.
    public let isKeyword: Bool

    public init(note: Note, passage: String, score: Float, isKeyword: Bool = false) {
        self.note = note
        self.passage = passage
        self.score = score
        self.isKeyword = isKeyword
    }
}

enum KeywordSearch {
    static func rank(notes: [Note], query: String, limit: Int) -> [SearchResult] {
        let terms = terms(in: query)
        guard !terms.isEmpty else { return [] }
        var hits: [(Note, String, Float)] = []
        for note in notes where !note.text.isEmpty {
            if let hit = bestPassage(in: note.text, terms: terms) {
                hits.append((note, hit.0, hit.1))
            }
        }
        return hits.sorted { $0.2 > $1.2 }.prefix(limit).map {
            SearchResult(note: $0.0, passage: $0.1, score: $0.2, isKeyword: true)
        }
    }

    private static func terms(in query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init).filter { !$0.isEmpty }
    }

    private static func bestPassage(in text: String, terms: [String]) -> (String, Float)? {
        let paragraphs = text.components(separatedBy: "\n\n").filter { !$0.isEmpty }
        var best: (String, Float)?
        for paragraph in paragraphs.isEmpty ? [text] : paragraphs {
            let lower = paragraph.lowercased()
            let score = Float(terms.reduce(0) { count, term in
                count + (lower.contains(term) ? 1 : 0)
            })
            guard score > 0, score > (best?.1 ?? 0) else { continue }
            best = (paragraph, score)
        }
        return best
    }
}

enum VectorMath {
    static func cosine(_ lhs: [Float], _ rhs: [Float]) -> Float {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return 0 }
        var dot: Float = 0
        var l: Float = 0
        var r: Float = 0
        for index in lhs.indices {
            dot += lhs[index] * rhs[index]
            l += lhs[index] * lhs[index]
            r += rhs[index] * rhs[index]
        }
        let denom = sqrt(l) * sqrt(r)
        return denom > 0 ? dot / denom : 0
    }
}

enum EmbeddingData {
    static func encode(_ vector: [Float]) -> Data {
        vector.withUnsafeBytes { Data($0) }
    }

    static func decode(_ data: Data, dimension: Int) -> [Float]? {
        guard data.count == dimension * MemoryLayout<Float>.size else { return nil }
        return data.withUnsafeBytes {
            Array($0.bindMemory(to: Float.self))
        }
    }
}