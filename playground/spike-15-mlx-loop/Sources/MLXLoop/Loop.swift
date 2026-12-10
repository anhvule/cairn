import Foundation
import MLX
import MLXLLM
import MLXLMCommon

public struct GenerationResult: Codable, Sendable {
    public var prompt: String
    public var output: String
    public var promptTokens: Int
    public var outputTokens: Int
    public var timeToFirstToken: Double
    /// Decode speed: tokens after the first, divided by the time they took.
    public var tokensPerSecond: Double
    public var stoppedAtEndToken: Bool
}

public struct LoadResult: Codable, Sendable {
    public var model: String
    public var weightBytes: Int
    public var loadSeconds: Double
    public var mlxActiveBytesAfterLoad: Int
    public var footprintBytesAfterLoad: Int
}

/// The generation loop written out by hand. `ChatSession` does all of this in one call.
public final class RawLoop: Sendable {
    private let container: ModelContainer
    public let load: LoadResult

    private init(container: ModelContainer, load: LoadResult) {
        self.container = container
        self.load = load
    }

    public static func load(directory: URL) async throws -> RawLoop {
        // MLX keeps freed GPU buffers for reuse. On a phone that cache counts against us.
        Memory.cacheLimit = 20 * 1024 * 1024
        let start = Date()
        let container = try await LLMModelFactory.shared.loadContainer(
            from: directory, using: LocalTokenizerLoader())
        // Weights load lazily. Force them in so the load time and memory are honest.
        await container.perform { context in eval(context.model) }
        let seconds = Date().timeIntervalSince(start)
        log("Loaded in \(seconds) s")

        let files = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey])
        let weightBytes = try files.filter { $0.pathExtension == "safetensors" }
            .reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }

        return RawLoop(
            container: container,
            load: LoadResult(
                model: directory.lastPathComponent,
                weightBytes: weightBytes,
                loadSeconds: seconds,
                mlxActiveBytesAfterLoad: Memory.activeMemory,
                footprintBytesAfterLoad: physicalFootprint()))
    }

    /// Text → token IDs → the token strings, to see what the model actually reads.
    public func tokenize(_ text: String) async -> [(id: Int, piece: String)] {
        await container.perform { context in
            context.tokenizer.encode(text: text, addSpecialTokens: false).map {
                (id: $0, piece: context.tokenizer.decode(tokenIds: [$0], skipSpecialTokens: false))
            }
        }
    }

    public func generate(
        prompt: String,
        maxTokens: Int = 200,
        temperature: Float = 0,
        onText: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> GenerationResult {
        try await container.perform { context in
            // 1. Wrap the prompt in the model's chat template, then tokenize.
            let promptTokens = try context.tokenizer.applyChatTemplate(
                messages: [["role": "user", "content": prompt]],
                tools: nil,
                additionalContext: ["enable_thinking": false])

            // 2. The token IDs that end a reply. The iterator does not check them for us.
            var endTokens = context.configuration.eosTokenIds
            if let id = context.tokenizer.eosTokenId { endTokens.insert(id) }
            for token in context.configuration.extraEOSTokens {
                if let id = context.tokenizer.convertTokenToId(token) { endTokens.insert(id) }
            }

            // 3. Creating the iterator reads the whole prompt (prefill) into the KV cache.
            let start = Date()
            var iterator = try TokenIterator(
                input: LMInput(tokens: MLXArray(promptTokens)),
                model: context.model,
                parameters: GenerateParameters(maxTokens: maxTokens, temperature: temperature))

            // 4. One pass of the model per token: predict, pick, feed it back.
            var detokenizer = context.tokenizer.makeStreamingDetokenizer()
            var output = ""
            var count = 0
            var firstToken: Date?
            var lastToken = start
            var stopped = false
            while let token = iterator.next() {
                lastToken = Date()
                if firstToken == nil { firstToken = lastToken }
                if endTokens.contains(token) {
                    stopped = true
                    break
                }
                count += 1
                detokenizer.append(token: token)
                // `next()` returns "" (not nil) when there is nothing new, so call it
                // once per token. A `while let` here never ends.
                if let text = detokenizer.next() {
                    output += text
                    onText(text)
                }
            }
            if let text = detokenizer.finish() {
                output += text
                onText(text)
            }
            Stream.gpu.synchronize()

            let first = firstToken ?? lastToken
            let decodeSeconds = lastToken.timeIntervalSince(first)
            let decoded = count + (stopped ? 1 : 0) - 1
            return GenerationResult(
                prompt: prompt,
                output: output,
                promptTokens: promptTokens.count,
                outputTokens: count,
                timeToFirstToken: first.timeIntervalSince(start),
                tokensPerSecond: decodeSeconds > 0 ? Double(decoded) / decodeSeconds : 0,
                stoppedAtEndToken: stopped)
        }
    }
}
