/// Cuts text that is too long for one request into pieces that fit.
enum TextSplitter {
    /// Splits `text` into pieces of at most `limit` tokens each. Nothing is
    /// dropped: the pieces joined together are `text`.
    ///
    /// It cuts near the middle, preferring a paragraph break, then a line break,
    /// a sentence end and a space, and repeats on each half.
    static func split(
        _ text: String,
        limit: Int,
        tokenCount: @Sendable (String) async throws -> Int
    ) async throws -> [String] {
        guard text.count > 1, try await tokenCount(text) > limit else { return [text] }
        let cut = cutPoint(in: text)
        let head = try await split(String(text[..<cut]), limit: limit, tokenCount: tokenCount)
        let tail = try await split(String(text[cut...]), limit: limit, tokenCount: tokenCount)
        return head + tail
    }

    /// An index strictly inside `text`, which has at least two characters.
    private static func cutPoint(in text: String) -> String.Index {
        let characters = Array(text)
        let middle = characters.count / 2
        // Only the middle half, so both pieces shrink quickly.
        let window = max(1, characters.count / 4)...min(characters.count - 1, characters.count * 3 / 4)
        let boundaries: [(Int) -> Bool] = [
            { $0 >= 2 && characters[$0 - 1].isNewline && characters[$0 - 2].isNewline },
            { characters[$0 - 1].isNewline },
            { "。！？".contains(characters[$0 - 1]) || ($0 >= 2 && ".!?".contains(characters[$0 - 2]) && characters[$0 - 1].isWhitespace) },
            { characters[$0 - 1].isWhitespace },
        ]
        for isBoundary in boundaries {
            let best = window.filter(isBoundary).min { abs($0 - middle) < abs($1 - middle) }
            if let best {
                return text.index(text.startIndex, offsetBy: best)
            }
        }
        return text.index(text.startIndex, offsetBy: max(1, middle))
    }
}
