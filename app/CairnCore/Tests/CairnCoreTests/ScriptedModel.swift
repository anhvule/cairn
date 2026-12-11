import FoundationModels

/// A language model that replays a script instead of running inference
/// (decision 0004). A `LanguageModelSession` can't tell it apart from a real one.
struct ScriptedModel: LanguageModel {
    enum Reply: Sendable {
        /// Sent to the session one fragment at a time.
        case text([String])
        case failure(any Error)
    }

    let reply: Reply
    /// Runs before each text fragment is sent, so a test can pace the stream.
    let beforeFragment: @Sendable () async -> Void

    init(_ reply: Reply, beforeFragment: @escaping @Sendable () async -> Void = {}) {
        self.reply = reply
        self.beforeFragment = beforeFragment
    }

    var capabilities: LanguageModelCapabilities { .init([]) }
    var executorConfiguration: Executor.Configuration { .init() }

    struct Executor: LanguageModelExecutor {
        // Empty on purpose: the script travels on the model, which `respond` receives.
        struct Configuration: Hashable, Sendable {}

        init(configuration: Configuration) {}

        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: ScriptedModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            switch model.reply {
            case .text(let fragments):
                for fragment in fragments {
                    await model.beforeFragment()
                    try Task.checkCancellation()
                    await channel.send(.response(action: .appendText(fragment, tokenCount: 1)))
                }
            case .failure(let error):
                throw error
            }
        }
    }
}
