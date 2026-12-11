import Foundation
import FoundationModels

/// What Ask has answered so far.
public struct Answer: Hashable, Sendable {
    /// Said instead of the model's words when no note matched the question.
    public static let nothingMatched = "I couldn't find any notes that match, so I can't answer that."
    /// Said instead of the model's words when it answered without looking.
    public static let nothingRead = """
        I couldn't tell which notes to look at, so I can't answer that. \
        Try naming a subject or a time, such as "this week".
        """

    public let text: String
    /// The notes the model was given for this answer.
    public let notes: [Note]
    /// How many more notes matched but didn't fit.
    public let omittedCount: Int
}

extension SummaryError {
    /// What to tell someone whose question failed this way.
    public var askMessage: String {
        switch self {
        case .unavailable: "The on-device model isn't ready yet. Try again in a moment."
        case .busy: "The model is busy. Try again in a moment."
        case .tooLong: "That question needs more than the model can read at once. Try a narrower one."
        case .refused: "The on-device model declined to answer that. Try asking it another way."
        case .unsupportedLanguage: "The on-device model doesn't support this language yet."
        case .failed: "Couldn't answer that. Try again."
        }
    }
}

/// Streams the answer to `question`: each element is the whole answer so far.
///
/// Nothing the model says is passed on until it has been given a note, so an
/// answer can't be made up from nothing.
@MainActor
func answerStream(
    to question: String,
    instructions: @escaping @Sendable () async throws -> String,
    lookup: NoteLookup,
    using model: any LanguageModel
) -> AsyncThrowingStream<Answer, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                let session = LanguageModelSession(
                    model: model,
                    tools: [NoteLookupTool(lookup: lookup)],
                    instructions: try await instructions()
                )
                var latest: Answer?
                for try await snapshot in session.streamResponse(to: question) {
                    let notes = await lookup.given
                    guard !notes.isEmpty, !snapshot.content.isEmpty,
                          snapshot.content != latest?.text
                    else { continue }
                    let answer = Answer(
                        text: snapshot.content, notes: notes, omittedCount: await lookup.omittedCount)
                    latest = answer
                    continuation.yield(answer)
                }
                if Task.isCancelled {
                    continuation.finish()
                } else if await lookup.given.isEmpty {
                    let text = await lookup.hasSearched ? Answer.nothingMatched : Answer.nothingRead
                    continuation.yield(Answer(text: text, notes: [], omittedCount: 0))
                    continuation.finish()
                } else if latest == nil {
                    continuation.finish(throwing: SummaryError.failed)
                } else {
                    continuation.finish()
                }
            } catch {
                if error is CancellationError || Task.isCancelled {
                    continuation.finish()
                } else {
                    continuation.finish(throwing: SummaryError(error))
                }
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
