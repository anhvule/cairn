import Foundation

/// Downloads model weight archives only — never note content ([#19](https://github.com/anhvule/cairn/issues/19)).
public protocol ModelWeightsDownloading: Sendable {
    func download(
        _ offering: ModelWeightsOffering,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL
}

/// Test double: copies a fixture directory into `Documents/models/<id>`.
public struct FixtureModelWeightsDownloader: ModelWeightsDownloading, Sendable {
    let fixtureRoot: URL

    public init(fixtureRoot: URL) {
        self.fixtureRoot = fixtureRoot
    }

    public func download(
        _ offering: ModelWeightsOffering,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try ModelWeightsStore.ensureRoot()
        let dest = ModelWeightsStore.folder(for: offering.id)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        progress(0.2)
        try await Task.sleep(for: .milliseconds(20))
        try FileManager.default.copyItem(at: fixtureRoot, to: dest)
        progress(1)
        return dest
    }
}