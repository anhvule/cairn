import Foundation

/// Metadata for an on-demand MLX weight pack ([#19](https://github.com/anhvule/cairn/issues/19)). Weight bytes are not in the app bundle.
public struct ModelWeightsOffering: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var displayName: String
    public var downloadBytes: UInt64
    public var estimatedMemoryBytes: UInt64
    public var assetPackID: String?
    public var downloadURL: URL?

    enum CodingKeys: String, CodingKey {
        case id, displayName, downloadBytes, estimatedMemoryBytes, assetPackID, downloadURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        displayName = try c.decode(String.self, forKey: .displayName)
        downloadBytes = try c.decode(UInt64.self, forKey: .downloadBytes)
        estimatedMemoryBytes = try c.decode(UInt64.self, forKey: .estimatedMemoryBytes)
        assetPackID = try c.decodeIfPresent(String.self, forKey: .assetPackID)
        if let string = try c.decodeIfPresent(String.self, forKey: .downloadURL) {
            downloadURL = URL(string: string)
        } else {
            downloadURL = nil
        }
    }

    public init(
        id: String,
        displayName: String,
        downloadBytes: UInt64,
        estimatedMemoryBytes: UInt64,
        assetPackID: String? = nil,
        downloadURL: URL? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.downloadBytes = downloadBytes
        self.estimatedMemoryBytes = estimatedMemoryBytes
        self.assetPackID = assetPackID
        self.downloadURL = downloadURL
    }

    /// True when a managed asset pack ID or self-hosted archive URL is configured in the catalog.
    public var hasDownloadSource: Bool {
        assetPackID != nil || downloadURL != nil
    }

    public static let unpublishedArchiveMessage = "The weight archive is not published yet."
}

public struct ModelWeightsCatalog: Sendable {
    public let offerings: [ModelWeightsOffering]

    public static func load() throws -> ModelWeightsCatalog {
        try load(bundle: .module)
    }

    static func load(bundle: Bundle) throws -> ModelWeightsCatalog {
        guard let url = bundle.url(forResource: "model-weights-catalog", withExtension: "json") else {
            throw ModelWeightsError.catalogMissing
        }
        struct File: Decodable { var offerings: [ModelWeightsOffering] }
        let data = try Data(contentsOf: url)
        return ModelWeightsCatalog(offerings: try JSONDecoder().decode(File.self, from: data).offerings)
    }
}