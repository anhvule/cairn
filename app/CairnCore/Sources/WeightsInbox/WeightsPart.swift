import BackgroundAssets
import Foundation

/// What is downloaded in one go: a whole file, or a stretch of a large one.
public struct WeightsPart: Codable, Sendable, Hashable {
    /// How many of a model's parts are under way together. iOS would fetch all of
    /// them at once, and a broken connection would then lose some of each.
    public static let atOnce = 3

    /// The file's name in the inbox.
    public let name: String
    public let downloadURL: URL
    public let bytes: UInt64
    /// Where it starts in its file. `nil` for a whole file.
    public let offset: UInt64?

    public init(name: String, downloadURL: URL, bytes: UInt64, offset: UInt64?) {
        self.name = name
        self.downloadURL = downloadURL
        self.bytes = bytes
        self.offset = offset
    }

    public var end: UInt64 { (offset ?? 0) + bytes }

    public var request: URLRequest {
        var request = URLRequest(url: downloadURL)
        if let offset { request.setValue("bytes=\(offset)-\(end - 1)", forHTTPHeaderField: "Range") }
        return request
    }

    public func download(of model: String) -> BAURLDownload {
        BAURLDownload(
            identifier: WeightsInbox.identifier(model: model, file: name),
            request: request,
            // iOS refuses anything else, such as the whole file from a server
            // that ignores the range.
            fileSize: Int(bytes),
            applicationGroupIdentifier: WeightsInbox.appGroup)
    }
}
