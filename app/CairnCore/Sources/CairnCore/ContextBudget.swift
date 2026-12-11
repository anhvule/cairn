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

    /// As many existing tags, most used first, as fit in a sixteenth of the window.
    func offeredTags(_ tags: [String]) async throws -> [String] {
        var offered: [String] = []
        var used = 0
        for tag in tags {
            used += try await tokenCount(tag + ", ")
            guard used <= contextSize / 16 else { break }
            offered.append(tag)
        }
        return offered
    }

    /// The system model's own numbers.
    public static var system: ContextBudget {
        ContextBudget(contextSize: SystemLanguageModel.default.contextSize) { text in
            try await SystemLanguageModel.default.tokenCount(for: Prompt(text))
        }
    }
}
