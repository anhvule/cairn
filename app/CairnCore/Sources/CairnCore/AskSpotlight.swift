import Foundation
import FoundationModels
import _CoreSpotlight_FoundationModels

/// Ask retrieval that delegates search to `SpotlightSearchTool` (experiment).
@MainActor
func spotlightAnswerStream(
    to question: String,
    conversation: AskConversation,
    today: String,
    using model: any LanguageModel,
    recordTurn: @escaping @Sendable (AskConversation.Turn) -> Void
) -> AsyncThrowingStream<Answer, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                let source = CoreSpotlightSource()
                let tool = SpotlightSearchTool(
                    configuration: .init(sources: [.coreSpotlight(source)])
                )
                let history = conversation.promptSection
                let prompt = [history, "Question: \(question)"].filter { !$0.isEmpty }.joined(separator: "\n\n")
                let instructions = """
                    You answer from the person's own notes indexed in Core Spotlight. \
                    Call the spotlight search tool to find relevant notes, then answer in a few \
                    sentences using only what those notes say. Cite note titles you used. If the \
                    notes do not contain an answer, say clearly that your notes don't contain it. \
                    Answer in the language of the question.

                    Today is \(today).
                    """
                let signpost = ModelSignpost.begin("AskSpotlight")
                defer { ModelSignpost.end("AskSpotlight", id: signpost) }
                let session = LanguageModelSession(
                    model: model,
                    tools: [tool],
                    instructions: instructions
                )
                var latest: Answer?
                for try await snapshot in session.streamResponse(to: prompt) {
                    guard !snapshot.content.isEmpty, snapshot.content != latest?.text else { continue }
                    let answer = Answer(
                        text: snapshot.content,
                        citations: [],
                        notes: [],
                        omittedCount: 0
                    )
                    latest = answer
                    continuation.yield(answer)
                }
                if Task.isCancelled {
                    continuation.finish()
                } else if let latest {
                    recordTurn(AskConversation.Turn(
                        question: question, answer: latest.text, citations: []))
                    continuation.finish()
                } else {
                    continuation.finish(throwing: SummaryError.failed)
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