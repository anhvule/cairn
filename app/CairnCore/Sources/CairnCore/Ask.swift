import Foundation
import FoundationModels

/// What Ask has answered so far.
public struct Answer: Hashable, Sendable {
    /// Shown when retrieval found no passages to answer from.
    public static let notInYourNotes = "Your notes don't contain an answer to that."

    public let text: String
    /// Passages handed to the model for this answer.
    public let citations: [AskCitation]
    /// Notes corresponding to `citations`, in citation order.
    public let notes: [Note]
    /// How many more relevant passages matched but did not fit.
    public let omittedCount: Int

    public init(text: String, citations: [AskCitation], notes: [Note], omittedCount: Int) {
        self.text = text
        self.citations = citations
        self.notes = notes
        self.omittedCount = omittedCount
    }

    /// `text` for VoiceOver: without the `[note-id: …]` markers the model writes,
    /// which would be read out one character at a time.
    public var spokenText: String {
        text.replacing(/\s*\[note-id:[^\]]*\]/, with: "")
    }
}

extension SummaryError {
    /// What to tell someone whose question failed this way.
    public var askMessage: String {
        switch self {
        case .unavailable(.mlxNeedsDevice), .unavailable(.mlxWeightsMissing),
             .unavailable(.mlxNotEnoughMemory), .unavailable(.mlxLoadFailed):
            "The open model can't run. Open Advanced to see why."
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
@MainActor
func answerStream(
    to question: String,
    conversation: AskConversation,
    notes: [Note],
    pack: AskRetrieval.Pack,
    today: String,
    tagLine: String,
    budget: ContextBudget,
    recognize: @escaping CairnEngine.Recognizer,
    using model: any LanguageModel,
    recordTurn: @escaping @Sendable (AskConversation.Turn) -> Void
) -> AsyncThrowingStream<Answer, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                guard !pack.citations.isEmpty else {
                    continuation.yield(
                        Answer(text: Answer.notInYourNotes, citations: [], notes: [], omittedCount: 0))
                    continuation.finish()
                    return
                }
                let citedNotes = pack.citations.compactMap { citation in
                    notes.first { $0.id == citation.noteID }
                }
                let instructions = """
                    You answer a person's question about their own private notes. Use only the note \
                    excerpts below. Cite every note you rely on by writing its note-id in square \
                    brackets, for example [note-id: \(pack.citations[0].noteID.uuidString)]. For photo \
                    notes, you may call OCRTool when the question is about what is visible in the \
                    image. If the excerpts do not answer the question, say clearly that your notes \
                    don't contain the answer. Answer in the language of the question, in a few sentences.

                    Today is \(today).
                    Tags in use: \(tagLine)

                    Note excerpts:
                    \(pack.context)
                    """
                try await streamAnswer(
                    question: question,
                    conversation: conversation,
                    instructions: instructions,
                    citations: pack.citations,
                    citedNotes: citedNotes,
                    omittedCount: pack.omittedCount,
                    budget: budget,
                    model: model,
                    allNotes: notes,
                    recognize: recognize,
                    retried: false,
                    continuation: continuation,
                    recordTurn: recordTurn
                )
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

@MainActor
private func streamAnswer(
    question: String,
    conversation: AskConversation,
    instructions: String,
    citations: [AskCitation],
    citedNotes: [Note],
    omittedCount: Int,
    budget: ContextBudget,
    model: any LanguageModel,
    allNotes: [Note],
    recognize: @escaping CairnEngine.Recognizer,
    retried: Bool,
    continuation: AsyncThrowingStream<Answer, any Error>.Continuation,
    recordTurn: @escaping @Sendable (AskConversation.Turn) -> Void
) async throws {
    let history = conversation.promptSection
    let prompt = [history, "Question: \(question)"].filter { !$0.isEmpty }.joined(separator: "\n\n")
    do {
        let signpost = ModelSignpost.begin("Ask")
        defer { ModelSignpost.end("Ask", id: signpost) }
        let session = LanguageModelSession(
            model: model,
            tools: [NoteOCRTool(notes: allNotes, recognize: recognize)],
            instructions: instructions
        )
        var latest: Answer?
        for try await snapshot in session.streamResponse(to: prompt) {
            guard !snapshot.content.isEmpty, snapshot.content != latest?.text else { continue }
            let answer = Answer(
                text: snapshot.content,
                citations: citations,
                notes: citedNotes,
                omittedCount: omittedCount
            )
            latest = answer
            continuation.yield(answer)
        }
        if Task.isCancelled {
            continuation.finish()
        } else if let latest {
            recordTurn(AskConversation.Turn(
                question: question, answer: latest.text, citations: citations))
            continuation.finish()
        } else {
            continuation.finish(throwing: SummaryError.failed)
        }
    } catch {
        let summary = SummaryError(error)
        guard summary == .tooLong, !retried else { throw summary }
        let trimmed = try await conversation.trimmed(
            fitting: instructions, budget: budget, answerReserve: budget.contextSize / 4)
        try await streamAnswer(
            question: question,
            conversation: trimmed,
            instructions: instructions,
            citations: citations,
            citedNotes: citedNotes,
            omittedCount: omittedCount,
            budget: budget,
            model: model,
            allNotes: allNotes,
            recognize: recognize,
            retried: true,
            continuation: continuation,
            recordTurn: recordTurn
        )
    }
}