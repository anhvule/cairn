import Foundation

/// Which retrieval path Ask uses. Spotlight is an experimental comparison ([#13](https://github.com/anhvule/cairn/issues/13)).
public enum AskRetrievalBackend: String, Sendable, CaseIterable {
    /// Cairn's chunk index (`search`) packed before the model runs ([#11](https://github.com/anhvule/cairn/issues/11)).
    case cairnIndex
    /// The on-device model calls `SpotlightSearchTool` over Core Spotlight ([#13](https://github.com/anhvule/cairn/issues/13)).
    case spotlightTool
}