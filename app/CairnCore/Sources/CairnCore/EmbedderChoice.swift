import Foundation

/// Which embedding model powers semantic search ([#17](https://github.com/anhvule/cairn/issues/17)).
public enum EmbedderChoice: String, CaseIterable, Sendable {
    case nlContextual = "nl-contextual"
    case coreAI = "core-ai-sentence"

    private static let key = "cairn.embedder-choice"

    public static var stored: EmbedderChoice {
        get { EmbedderChoice(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .nlContextual }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    public var displayName: String {
        switch self {
        case .nlContextual: "Natural Language (contextual)"
        case .coreAI: "Core AI sentence model"
        }
    }

    /// Why this embedder can't be used, in words for the screen. Nil when it can.
    public var problem: String? {
        switch self {
        case .nlContextual: nil
        case .coreAI: CoreAIEmbedder.problem()
        }
    }

    public static func makeEmbedder() -> (any Embedder)? {
        switch stored {
        case .nlContextual:
            return NLEmbedder()
        case .coreAI:
            return CoreAIEmbedder()
        }
    }
}