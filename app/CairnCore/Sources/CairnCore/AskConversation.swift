import Foundation

/// One note passage included in an Ask request.
public struct AskCitation: Hashable, Sendable {
    public let noteID: Note.ID
    public let passage: String

    public init(noteID: Note.ID, passage: String) {
        self.noteID = noteID
        self.passage = passage
    }
}

/// Prior questions and answers in one Ask thread.
public struct AskConversation: Hashable, Sendable {
    public struct Turn: Hashable, Sendable {
        public let question: String
        public let answer: String
        public let citations: [AskCitation]

        public init(question: String, answer: String, citations: [AskCitation]) {
            self.question = question
            self.answer = answer
            self.citations = citations
        }
    }

    public private(set) var turns: [Turn] = []

    public init() {}

    public mutating func append(_ turn: Turn) {
        turns.append(turn)
    }

    public mutating func clear() {
        turns = []
    }

    /// Drops oldest turns until `block` fits in `budget` with `answerReserve` left for the reply.
    func trimmed(
        fitting block: String,
        budget: ContextBudget,
        answerReserve: Int
    ) async throws -> AskConversation {
        var copy = self
        while true {
            let history = copy.transcript
            let combined = [history, block].filter { !$0.isEmpty }.joined(separator: "\n\n")
            let tokens = try await budget.tokenCount(combined)
            if tokens + answerReserve <= budget.contextSize || copy.turns.isEmpty {
                return copy
            }
            copy.turns.removeFirst()
        }
    }

    private var transcript: String {
        turns.map { turn in
            """
            Q: \(turn.question)
            A: \(turn.answer)
            """
        }.joined(separator: "\n\n")
    }

    var promptSection: String {
        let text = transcript
        return text.isEmpty ? "" : "Earlier in this conversation:\n\(text)"
    }
}

/// Holds conversation across async Ask turns.
public final class AskConversationBox: @unchecked Sendable {
    public var value: AskConversation
    public init(_ value: AskConversation = AskConversation()) { self.value = value }
}