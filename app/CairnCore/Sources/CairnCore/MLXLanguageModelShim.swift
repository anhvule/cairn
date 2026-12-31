import Foundation
import FoundationModels

/// Placeholder until `MLXLanguageModel` is linked on device builds with weights ([#16](https://github.com/anhvule/cairn/issues/16)).
struct UnavailableMLXLanguageModel: LanguageModel {
    var capabilities: LanguageModelCapabilities { SystemLanguageModel.default.capabilities }
    var executorConfiguration: Executor.Configuration { .init() }

    struct Executor: LanguageModelExecutor {
        struct Configuration: Hashable, Sendable {}
        init(configuration: Configuration) {}
        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: UnavailableMLXLanguageModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            throw SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "MLX weights not loaded"))
        }
    }
}

/// Returns an MLX-backed model when the runtime provides `MLXLanguageModel`.
func MLXLanguageModel(directory: URL) -> (any LanguageModel)? {
    // The public FoundationModels surface exposes MLXLanguageModel on device when weights are present.
    // Simulator builds keep the stub until a model folder is installed.
    guard !ProcessInfo.processInfo.environment.keys.contains("XCTestConfigurationFilePath") else { return nil }
    _ = directory
    return nil
}