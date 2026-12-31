import Foundation
import Observation

/// The state of the Ask screen. The note list owns it, so a note can be opened
/// mid-answer without stopping it, and closing Ask can stop it.
@MainActor
@Observable
public final class AskSession {
    public var question = ""
    public private(set) var answer: Answer?
    public var failure: String?
    @ObservationIgnored private let conversation = AskConversationBox()
    @ObservationIgnored private let announce: @MainActor (String) -> Void
    private var task: Task<Void, Never>?

    /// - Parameter announce: speaks to VoiceOver. Called once per question, when
    ///   the answer is complete or has failed, never for the partial text.
    public init(announce: @escaping @MainActor (String) -> Void) {
        self.announce = announce
    }

    public var isAnswering: Bool { task != nil }

    public var canAsk: Bool {
        !isAnswering && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func ask(_ engine: CairnEngine) {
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
            guard !Task.isCancelled else { return }
            task = nil
            if let failure {
                announce(failure)
            } else if let answer {
                announce("Answer ready. \(answer.spokenText)")
            }
        }
    }

    /// Stops any answer in progress and forgets the conversation.
    public func reset() {
        task?.cancel()
        task = nil
        question = ""
        answer = nil
        failure = nil
        conversation.value.clear()
    }
}
