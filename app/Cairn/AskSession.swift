import CairnCore
import Observation

/// The state of the Ask screen. The note list owns it, so a note can be opened
/// mid-answer without stopping it, and closing Ask can stop it.
@MainActor
@Observable
final class AskSession {
    var question = ""
    private(set) var answer: Answer?
    let conversation = AskConversationBox()
    var failure: String?
    private var task: Task<Void, Never>?

    var isAnswering: Bool { task != nil }

    var canAsk: Bool {
        !isAnswering && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func ask(_ engine: CairnEngine) {
        guard canAsk, engine.availability == .available else { return }
        answer = nil
        failure = nil
        let asked = question
        task = Task {
            do {
                for try await soFar in engine.ask(asked, conversation: conversation) {
                    guard !Task.isCancelled else { return }
                    answer = soFar
                }
            } catch {
                guard !Task.isCancelled else { return }
                answer = nil
                failure = ((error as? SummaryError) ?? .failed).askMessage
            }
            // A cancelled task returns above: `task` may be a newer one by then.
            if !Task.isCancelled {
                task = nil
            }
        }
    }

    /// Stops any answer in progress and forgets the conversation.
    func reset() {
        task?.cancel()
        task = nil
        question = ""
        answer = nil
        failure = nil
        conversation.value.clear()
    }
}
