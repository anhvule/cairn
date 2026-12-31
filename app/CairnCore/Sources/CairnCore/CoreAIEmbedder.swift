import CoreML
import Foundation

/// Sentence embeddings from a Core AI–converted `.mlmodelc` in Documents ([#17](https://github.com/anhvule/cairn/issues/17)).
public final class CoreAIEmbedder: Embedder, @unchecked Sendable {
    public let id = "core-ai-sentence"
    public let version = "1"
    public let dimension: Int

    private let model: MLModel

    public init?() {
        let url = URL.documentsDirectory
            .appending(path: "embeddings/sentence.mlpackage", directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let compiled = try? MLModel.compileModel(at: url),
              let loaded = try? MLModel(contentsOf: compiled) else { return nil }
        model = loaded
        dimension = Self.outputDimension(in: loaded) ?? 384
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        try texts.map { try embedOne($0) }
    }

    private func embedOne(_ text: String) throws -> [Float] {
        let input = try MLDictionaryFeatureProvider(dictionary: ["text": MLFeatureValue(string: text)])
        let out = try model.prediction(from: input)
        guard let multi = out.featureValue(for: "embedding")?.multiArrayValue else {
            throw EmbedderError.assetsUnavailable
        }
        return (0..<multi.count).map { Float(truncating: multi[$0]) }
    }

    private static func outputDimension(in model: MLModel) -> Int? {
        model.modelDescription.outputDescriptionsByName["embedding"]?.multiArrayConstraint?.shape.first?.intValue
    }
}