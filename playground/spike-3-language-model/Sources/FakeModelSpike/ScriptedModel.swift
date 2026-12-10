import FoundationModels

/// A language model that replays a script instead of running inference.
/// A `LanguageModelSession` can't tell it apart from a real model.
public struct ScriptedModel: LanguageModel {
    public enum Reply: Sendable {
        /// Sent to the session one fragment at a time.
        case text([String])
        /// A JSON object. The session decodes it into the requested `@Generable` type.
        case json(String)
        case failure(any Error)
    }

    let reply: Reply
    /// Runs before each text fragment is sent, with its index, so a test can hold the stream open.
    let beforeFragment: @Sendable (Int) async -> Void

    public init(_ reply: Reply, beforeFragment: @escaping @Sendable (Int) async -> Void = { _ in }) {
        self.reply = reply
        self.beforeFragment = beforeFragment
    }

    // `.guidedGeneration` is what allows `respond(generating:)`.
    public var capabilities: LanguageModelCapabilities { .init([.guidedGeneration]) }
    public var executorConfiguration: Executor.Configuration { .init() }

    public struct Executor: LanguageModelExecutor {
        // Empty on purpose: the script travels on the model, which `respond` receives.
        public struct Configuration: Hashable, Sendable {}

        public init(configuration: Configuration) {}

        public func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: ScriptedModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            switch model.reply {
            case .text(let fragments):
                for (index, fragment) in fragments.enumerated() {
                    await model.beforeFragment(index)
                    await channel.send(.response(action: .appendText(fragment, tokenCount: 1)))
                }
            case .json(let json):
                await channel.send(.response(action: .appendText(json, tokenCount: 1)))
            case .failure(let error):
                throw error
            }
        }
    }
}
