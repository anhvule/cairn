import FoundationModels

/// How much fits in one request to the model. `LanguageModel` can't say, so
/// this is passed in beside the model (decision 0004).
public struct ContextBudget: Sendable {
    /// The context window, in tokens.
    public var contextSize: Int
    /// How many tokens a piece of text takes.
    public var tokenCount: @Sendable (String) async throws -> Int

    public init(
        contextSize: Int,
        tokenCount: @escaping @Sendable (String) async throws -> Int
    ) {
        self.contextSize = contextSize
        self.tokenCount = tokenCount
    }

    /// The system model's own numbers.
    public static var system: ContextBudget {
        ContextBudget(contextSize: SystemLanguageModel.default.contextSize) { text in
            try await SystemLanguageModel.default.tokenCount(for: Prompt(text))
        }
    }
}
