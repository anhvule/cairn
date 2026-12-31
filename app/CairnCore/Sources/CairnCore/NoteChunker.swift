import Foundation

/// Splits a note's text into embeddable pieces.
enum NoteChunker {
    /// Paragraph boundaries first, then a word cap with a small overlap between chunks.
    static func chunks(in text: String, maxWords: Int = 80, overlapWords: Int = 8) -> [String] {
        let paragraphs = text.components(separatedBy: "\n\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        let source = paragraphs.isEmpty ? [text] : paragraphs
        var result: [String] = []
        for paragraph in source {
            let words = paragraph.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { continue }
            if words.count <= maxWords {
                result.append(words.joined(separator: " "))
                continue
            }
            var start = 0
            while start < words.count {
                let end = min(start + maxWords, words.count)
                result.append(words[start..<end].joined(separator: " "))
                if end == words.count { break }
                start = max(start + maxWords - overlapWords, start + 1)
            }
        }
        return result
    }
}