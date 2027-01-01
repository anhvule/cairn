import Foundation
import FoundationModels
import _CoreSpotlight_FoundationModels

/// Ask retrieval that delegates search to `SpotlightSearchTool` (experiment).
/// The model writes the search; the notes it brings back are the citations.
@MainActor
func spotlightAnswerStream(
    to question: String,
    conversation: AskConversation,
    notes: [Note],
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
                let found = SpotlightFinds(notes: notes)
                let listening = Task {
                    for await reply in tool.searchResults { found.add(reply.content) }
                }
                defer { listening.cancel() }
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
                let latest = try await found.answers(
                    from: session.streamResponse(to: prompt), text: \.content
                ) { continuation.yield($0) }
                if Task.isCancelled {
                    continuation.finish()
                } else if let latest {
                    recordTurn(AskConversation.Turn(
                        question: question, answer: latest.text, citations: latest.citations))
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

/// The notes Spotlight has returned to the model so far, in its order.
@MainActor
final class SpotlightFinds {
    private let known: [String: Note]
    private(set) var notes: [Note] = []

    init(notes: [Note]) {
        known = Dictionary(uniqueKeysWithValues: notes.map { ($0.id.uuidString, $0) })
    }

    /// Spotlight finds whole notes, so the passage is the note's start.
    var citations: [AskCitation] {
        notes.map { AskCitation(noteID: $0.id, passage: String($0.text.prefix(400))) }
    }

    /// Passes on each partial answer, and returns the last one. What Spotlight
    /// found arrives separately and can be later than the text, so the last
    /// answer is sent again when its citations have changed by the end.
    func answers<Snapshots: AsyncSequence>(
        from snapshots: Snapshots, text: (Snapshots.Element) -> String, yield: (Answer) -> Void
    ) async throws -> Answer? {
        var latest: Answer?
        for try await snapshot in snapshots {
            let text = text(snapshot)
            guard !text.isEmpty, text != latest?.text else { continue }
            let answer = Answer(text: text, citations: citations, notes: notes, omittedCount: 0)
            latest = answer
            yield(answer)
        }
        guard let last = latest, last.citations != citations else { return latest }
        let complete = Answer(text: last.text, citations: citations, notes: notes, omittedCount: 0)
        yield(complete)
        return complete
    }

    func add(_ content: SpotlightSearchTool.SearchReply.Content) {
        switch content {
        case .items(let items): add(items.map(\.item))
        case .scoredItems(let items): add(items.map(\.item.item))
        case .groupedItems(let groups): add(groups.values.flatMap { $0.map(\.item) })
        // Counts, tables and statistics name no notes.
        default: break
        }
    }

    func add(_ items: [CSSearchableItem]) {
        for item in items {
            guard let note = known[item.uniqueIdentifier], !notes.contains(where: { $0.id == note.id })
            else { continue }
            notes.append(note)
        }
    }
}
