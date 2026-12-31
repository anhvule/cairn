import Foundation

/// A model that can be downloaded for the MLX backend
/// ([#19](https://github.com/anhvule/cairn/issues/19), decision 0019).
public struct ModelWeightsOffering: Codable, Sendable, Identifiable, Hashable {
    public struct File: Codable, Sendable, Hashable {
        public let name: String
        /// Pinned to one commit, so that it always gives the same bytes.
        public let downloadURL: URL
        public let bytes: UInt64
        /// Lowercase hexadecimal.
        public let sha256: String

        public init(name: String, downloadURL: URL, bytes: UInt64, sha256: String) {
            self.name = name
            self.downloadURL = downloadURL
            self.bytes = bytes
            self.sha256 = sha256
        }
    }

    public let id: String
    public let displayName: String
    public let files: [File]

    public init(id: String, displayName: String, files: [File]) {
        self.id = id
        self.displayName = displayName
        self.files = files
    }

    public var downloadBytes: UInt64 { files.reduce(0) { $0 + $1.bytes } }

    /// The weights, which are loaded whole, and the most Cairn needs beside
    /// them. The same sum decides whether the model may be loaded.
    public var estimatedMemoryBytes: UInt64 {
        files.filter { $0.name.hasSuffix(".safetensors") }.reduce(0) { $0 + $1.bytes }
            + ModelMemoryPolicy.loadHeadroomBytes
    }

    /// The models in the app's catalog. It is part of the app, so a failure to
    /// read it is a mistake in the build.
    public static let catalog: [ModelWeightsOffering] = {
        struct Catalog: Decodable { let offerings: [ModelWeightsOffering] }
        let url = Bundle.module.url(forResource: "model-weights-catalog", withExtension: "json")!
        return try! JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url)).offerings
    }()
}
