import FoundationModels

/// Why the model could not produce a summary or an answer.
public enum SummaryError: Error, Equatable, Sendable {
    /// AI features are off; see `ModelAvailability.notice`.
    case unavailable(ModelAvailability)
    /// The model is handling too much right now, or took too long. Worth retrying.
    case busy
    /// The note doesn't fit in the model's context window.
    case tooLong
    /// Safety guardrails or the model declined this note.
    case refused
    /// The model doesn't support the note's language.
    case unsupportedLanguage
    /// Anything else, including an empty reply.
    case failed

    /// Why the model can't run, when that is the problem.
    var unavailableReason: ModelAvailability? {
        if case .unavailable(let reason) = self { reason } else { nil }
    }

    init(_ error: any Error) {
        switch error {
        case let error as SummaryError:
            self = error
        case let error as LanguageModelSession.ToolCallError:
            self.init(error.underlyingError)
        case let error as LanguageModelError:
            switch error {
            case .rateLimited, .timeout:
                self = .busy
            case .contextSizeExceeded:
                self = .tooLong
            case .guardrailViolation, .refusal:
                self = .refused
            case .unsupportedLanguageOrLocale:
                self = .unsupportedLanguage
            default:
                self = .failed
            }
        case LanguageModelSession.Error.concurrentRequests:
            self = .busy
        case SystemLanguageModel.Error.assetsUnavailable:
            self = .unavailable(.modelNotReady)
        default:
            self = .failed
        }
    }
}

/// Streams the summary of `text`: each element is the whole summary so far.
///
/// Cancelling the consumer cancels the request and ends the stream quietly.
/// Any other failure is thrown as a `SummaryError`.
@MainActor
func summaryStream(
    of text: String,
    using model: any LanguageModel
) -> AsyncThrowingStream<String, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                let signpost = ModelSignpost.begin("SummaryStream")
                defer { ModelSignpost.end("SummaryStream", id: signpost) }
                // A session per request: a summary needs no memory of earlier ones.
                let session = LanguageModelSession(model: model, instructions: """
                    You summarize a person's private note. Reply with only the summary: \
                    one or two sentences, in the note's own language. Use only what the \
                    note says.
                    """)
                var latest = ""
                for try await snapshot in session.streamResponse(to: "Summarize this note:\n\n\(text)") {
                    guard snapshot.content != latest else { continue }
                    latest = snapshot.content
                    continuation.yield(latest)
                }
                if latest.isEmpty && !Task.isCancelled {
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
