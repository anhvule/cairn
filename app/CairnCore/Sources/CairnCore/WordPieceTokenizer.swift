import Foundation

/// Turns text into the token ids a BERT-family sentence model was trained on:
/// lower-cased, accents removed, split at spaces and punctuation, then cut into
/// the longest pieces the vocabulary has.
///
/// It works on Unicode scalars because Swift compares strings by canonical
/// equivalence, which would merge entries the vocabulary keeps apart.
/// A note that literally contains "[SEP]" is read as ordinary text.
struct WordPieceTokenizer: Sendable {
    private let vocabulary: [[Unicode.Scalar]: Int32]
    private let unknown: Int32
    private let start: Int32
    private let end: Int32

    /// Nil when the vocabulary lacks the special tokens.
    init?(vocabulary: [[Unicode.Scalar]: Int32]) {
        func id(_ token: String) -> Int32? { vocabulary[Array(token.unicodeScalars)] }
        guard let unknown = id("[UNK]"), let start = id("[CLS]"), let end = id("[SEP]") else {
            return nil
        }
        self.vocabulary = vocabulary
        self.unknown = unknown
        self.start = start
        self.end = end
    }

    /// Reads a `vocab.txt`: one token per line, its id being the line number.
    init?(contentsOf url: URL) throws {
        let lines = try String(contentsOf: url, encoding: .utf8).unicodeScalars
            .split(separator: "\n", omittingEmptySubsequences: false)
        var vocabulary: [[Unicode.Scalar]: Int32] = [:]
        vocabulary.reserveCapacity(lines.count)
        for (index, line) in lines.enumerated() where !line.isEmpty {
            vocabulary[Array(line)] = Int32(index)
        }
        self.init(vocabulary: vocabulary)
    }

    /// At most `limit` ids, counting the start and end markers.
    func ids(for text: String, limit: Int) -> [Int32] {
        var ids = [start]
        for word in Self.words(in: text) {
            ids += pieces(of: word)
            if ids.count >= limit { break }
        }
        return ids.prefix(limit - 1) + [end]
    }

    private func pieces(of word: [Unicode.Scalar]) -> [Int32] {
        guard word.count <= 100 else { return [unknown] }
        var ids: [Int32] = []
        var from = 0
        while from < word.count {
            let prefix: [Unicode.Scalar] = from == 0 ? [] : ["#", "#"]
            var to = word.count
            var match: Int32?
            while to > from {
                match = vocabulary[prefix + word[from..<to]]
                if match != nil { break }
                to -= 1
            }
            guard let match else { return [unknown] }
            ids.append(match)
            from = to
        }
        return ids
    }

    private static func words(in text: String) -> [[Unicode.Scalar]] {
        var cleaned = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where !isDropped(scalar) {
            if scalar.properties.isWhitespace {
                cleaned.append(" ")
            } else if isChineseCharacter(scalar) {
                cleaned.append(contentsOf: [" ", scalar, " "])
            } else {
                cleaned.append(scalar)
            }
        }
        var words: [[Unicode.Scalar]] = []
        var word: [Unicode.Scalar] = []
        func endWord() {
            if !word.isEmpty { words.append(word) }
            word = []
        }
        for scalar in String(cleaned).decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            for lower in scalar.properties.lowercaseMapping.unicodeScalars {
                if lower == " " {
                    endWord()
                } else if isPunctuation(lower) {
                    endWord()
                    words.append([lower])
                } else {
                    word.append(lower)
                }
            }
        }
        endWord()
        return words
    }

    private static func isDropped(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "\t" || scalar == "\n" || scalar == "\r" { return false }
        if scalar == "\u{FFFD}" { return true }
        switch scalar.properties.generalCategory {
        case .control, .format, .privateUse, .surrogate: return true
        default: return false
        }
    }

    private static func isPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 33...47, 58...64, 91...96, 123...126: return true
        default: break
        }
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: return true
        default: return false
        }
    }

    private static func isChineseCharacter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF, 0x2A700...0x2B73F,
             0x2B740...0x2B81F, 0x2B920...0x2CEAF, 0xF900...0xFAFF, 0x2F800...0x2FA1F: return true
        default: return false
        }
    }
}
