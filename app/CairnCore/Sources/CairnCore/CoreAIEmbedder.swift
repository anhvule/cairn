import Foundation
#if canImport(CoreAI)
import CoreAI
#endif

/// Sentence embeddings from all-MiniLM-L6-v2, converted and compressed on a Mac
/// and run through Core AI ([#17](https://github.com/anhvule/cairn/issues/17)).
///
/// The model isn't in the app. `python/README.md` says how to make it and put it
/// in `directory`. The simulator SDK has no Core AI, so it needs an iPhone.
public actor CoreAIEmbedder: Embedder {
    public nonisolated let id = "core-ai-sentence"
    public nonisolated let version = "1"
    public nonisolated let dimension = 384

    /// Where the model and its vocabulary are looked for.
    public static var directory: URL {
        .documentsDirectory.appending(path: "embeddings", directoryHint: .isDirectory)
    }

    /// Why the embedder can't be used, in words for the screen. Nil when it can.
    public static func problem(in directory: URL = directory) -> String? {
        for file in [modelURL(in: directory), vocabularyURL(in: directory)]
        where !FileManager.default.fileExists(atPath: file.path) {
            return "\(file.lastPathComponent) is missing from Documents/embeddings on this iPhone."
        }
        #if canImport(CoreAI)
        guard AIModelAsset.isValid(at: modelURL(in: directory)) else {
            return "sentence.aimodel can't be read. Copy it to this iPhone again."
        }
        return nil
        #else
        return "Core AI models run only on an iPhone, not in the simulator."
        #endif
    }

    private static func modelURL(in directory: URL) -> URL {
        directory.appending(path: "sentence.aimodel", directoryHint: .isDirectory)
    }

    private static func vocabularyURL(in directory: URL) -> URL {
        directory.appending(path: "vocab.txt", directoryHint: .notDirectory)
    }

    private let directory: URL

    /// Nil when `problem(in:)` has something to say. The model loads on first use.
    public init?(directory: URL = CoreAIEmbedder.directory) {
        guard Self.problem(in: directory) == nil else { return nil }
        self.directory = directory
    }

    #if canImport(CoreAI)
    private struct Loaded: Sendable {
        let tokenizer: WordPieceTokenizer
        let function: InferenceFunction
        /// Every text is padded, or cut, to this many tokens.
        let length: Int
    }

    /// Kept when it fails too: loading is slow, and would be tried again for
    /// every note. Choosing the embedder again or a relaunch makes a new one.
    private var loading: Task<Loaded, any Error>?

    private func loaded() async throws -> Loaded {
        if let loading { return try await loading.value }
        let task = Task { [directory] in
            let model = try await AIModel(contentsOf: Self.modelURL(in: directory))
            guard let tokenizer = try WordPieceTokenizer(contentsOf: Self.vocabularyURL(in: directory)),
                  let function = try model.loadFunction(named: "main"),
                  case .ndArray(let input) = function.descriptor.inputDescriptor(of: "input_ids"),
                  let length = input.shape.last
            else { throw EmbedderError.assetsUnavailable }
            return Loaded(tokenizer: tokenizer, function: function, length: length)
        }
        loading = task
        return try await task.value
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        let model = try await loaded()
        var vectors: [[Float]] = []
        for text in texts {
            let ids = model.tokenizer.ids(for: text, limit: model.length)
            let padding = [Int32](repeating: 0, count: model.length - ids.count)
            let mask = [Int32](repeating: 1, count: ids.count) + padding
            var outputs = try await model.function.run(inputs: [
                "input_ids": NDArray(scalars: ids + padding, shape: [1, model.length]),
                "attention_mask": NDArray(scalars: mask, shape: [1, model.length]),
            ])
            guard let output = outputs.remove("embedding")?.ndArray,
                  output.scalarType == .float16, output.shape == [1, dimension]
            else { throw EmbedderError.assetsUnavailable }
            vectors.append(output.view(as: Float16.self).withUnsafePointer { values, _, strides in
                (0..<dimension).map { Float(values[$0 * strides[1]]) }
            })
        }
        return vectors
    }
    #else
    public func embed(_ texts: [String]) async throws -> [[Float]] {
        throw EmbedderError.assetsUnavailable
    }
    #endif
}
