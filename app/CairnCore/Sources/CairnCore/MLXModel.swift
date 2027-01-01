import Foundation
import FoundationModels
import MLX
import MLXFoundationModels
import MLXLLM
import MLXLMCommon
import Tokenizers
import os

/// Builds the open model behind the MLX backend from a folder of weights
/// ([#16](https://github.com/anhvule/cairn/issues/16), decision 0016).
///
/// The model type is `MLXLanguageModel` from `mlx-swift-lm`, which conforms to
/// Apple's `LanguageModel`. Weights and tokenizer are read from the folder.
/// The tokenizer's package has code for downloading, which Cairn never calls.
enum MLXModel {
    /// How much of the model's window Cairn uses. Qwen3 1.7B can read 40,960
    /// tokens, but each one costs about 112 KB of memory while it is in use
    /// (28 layers × 2 × 8 heads × 128 values × 2 bytes), so this is kept
    /// small. The system model reports 8,192 on an iPhone 15 Pro Max.
    static let contextSize = 4096

    /// Freed GPU buffers MLX may keep for reuse. They count against the app.
    private static let bufferCacheBytes = 20 * 1_048_576

    /// - Parameters:
    ///   - directory: a folder with `config.json`, the tokenizer and `.safetensors` files.
    ///   - availableMemory: bytes the app may still use, or `nil` when there is no limit to check.
    ///   - loadFailed: told why, before the request that needed the model fails.
    static func make(
        directory: URL,
        availableMemory: @escaping @Sendable () -> UInt64? = ModelMemoryPolicy.availableMemory,
        loadFailed: @escaping @Sendable (ModelAvailability) async -> Void = { _ in }
    ) -> any FoundationModels.LanguageModel {
        MLXLanguageModel(
            configuration: ModelConfiguration(directory: directory),
            // Not `.reasoning`: the adapter then tells Qwen3 not to think, which
            // would cost time and memory on every answer.
            capabilities: [.guidedGeneration, .toolCalling],
            weightsLocation: { _ in directory },
            load: { _, _ in
                do {
                    let weights = ModelWeightsStore.byteSize(of: directory)
                    if let available = availableMemory(),
                       !ModelMemoryPolicy.canLoad(weightBytes: weights, availableMemory: available) {
                        throw SummaryError.unavailable(.mlxNotEnoughMemory)
                    }
                    Memory.cacheLimit = bufferCacheBytes
                    // Reads all the weights, so a damaged file fails here and not
                    // in the middle of an answer.
                    return try await LLMModelFactory.shared.loadContainer(
                        from: directory, using: LocalTokenizerLoader())
                } catch is CancellationError {
                    // Freeing the model's memory drops a load in progress. Nothing is
                    // wrong with the model, and whoever asked has not cancelled, so
                    // they must hear that no answer is coming.
                    throw SummaryError.busy
                } catch {
                    log.error("MLX model failed to load: \(String(reflecting: error), privacy: .public)")
                    let reason = (error as? SummaryError)?.unavailableReason ?? .mlxLoadFailed
                    await loadFailed(reason)
                    throw SummaryError.unavailable(reason)
                }
            })
    }

    /// Counts tokens with the model's own tokenizer.
    static func budget(directory: URL) -> ContextBudget {
        let tokenizer = TokenizerBox(directory: directory)
        return ContextBudget(contextSize: contextSize) { try await tokenizer.count($0) }
    }

    #if targetEnvironment(simulator)
    /// For the checks in `playground/mlx-simulator-cpu`, which build a patched
    /// MLX. With the real one, this ends the process like any other MLX call.
    static func useCPU() {
        Device.setDefault(device: Device(.cpu))
        // MLX takes its limit from the simulated GPU, which reports so little
        // that it would wait after every step.
        Memory.memoryLimit = 8 * 1_073_741_824
    }
    #endif

    private static let log = Logger(subsystem: "dev.cairn", category: "MLX")
}

/// Loads the tokenizer once, on first use. It is much smaller than the model,
/// so a note can be measured without loading the weights.
private actor TokenizerBox {
    private let directory: URL
    private var loading: Task<any MLXLMCommon.Tokenizer, any Error>?

    init(directory: URL) { self.directory = directory }

    func count(_ text: String) async throws -> Int {
        let directory = directory
        let task = loading ?? Task { try await LocalTokenizerLoader().load(from: directory) }
        loading = task
        return try await task.value.encode(text: text, addSpecialTokens: false).count
    }
}

/// `mlx-swift-lm` ships no tokenizer. This adapts the Hugging Face one to it.
private struct LocalTokenizer: MLXLMCommon.Tokenizer {
    let upstream: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }

    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        try upstream.applyChatTemplate(
            messages: messages, tools: tools, additionalContext: additionalContext)
    }
}

private struct LocalTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        LocalTokenizer(upstream: try await AutoTokenizer.from(modelFolder: directory))
    }
}
