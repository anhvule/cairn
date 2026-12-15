import BackgroundAssets
import CairnCore
import Foundation
import System

/// Fetches MLX weight archives via Background Assets only ([#19](https://github.com/anhvule/cairn/issues/19)).
final class BackgroundAssetsModelDownloader: ModelWeightsDownloading, @unchecked Sendable {
    static let shared = BackgroundAssetsModelDownloader()

    /// Weights inside each managed pack live under `mlx/<offering id>/`.
    private static func packPath(for offeringID: String) -> FilePath {
        FilePath("mlx/\(offeringID)")
    }

    private init() {}

    func download(
        _ offering: ModelWeightsOffering,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try ModelWeightsStore.ensureRoot()
        let dest = ModelWeightsStore.folder(for: offering.id)

        if let packID = offering.assetPackID {
            return try await downloadAssetPack(packID: packID, offeringID: offering.id, copyTo: dest, progress: progress)
        }
        if let url = offering.downloadURL {
            return try await downloadSelfHosted(url: url, offeringID: offering.id, copyTo: dest, progress: progress)
        }
        throw ModelWeightsError.downloadUnavailable
    }

    private func downloadAssetPack(
        packID: String,
        offeringID: String,
        copyTo dest: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        progress(0)
        let manifest = try await AssetPackManager.shared.manifest
        guard let pack = try manifest.assetPack(withID: packID) else {
            throw ModelWeightsError.downloadFailed("Asset pack \(packID) is not in the hosted manifest.")
        }
        let updates = Task {
            for await update in AssetPackManager.shared.statusUpdates(forAssetPackWithID: packID) {
                if case .downloading(_, let fraction) = update {
                    progress(fraction.fractionCompleted)
                }
            }
        }
        defer { updates.cancel() }
        try await AssetPackManager.shared.ensureLocalAvailability(of: pack)
        progress(1)
        let source = try AssetPackManager.shared.url(for: Self.packPath(for: offeringID))
        try install(source: source, to: dest)
        return dest
    }

    private func downloadSelfHosted(
        url: URL,
        offeringID: String,
        copyTo dest: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let identifier = "cairn.weights.\(offeringID)"
        let download = BAURLDownload(
            identifier: identifier,
            request: URLRequest(url: url),
            applicationGroupIdentifier: BackgroundAssetsConfiguration.appGroupID
        )
        await MainActor.run { _ = BackgroundDownloadWaiter.shared }
        try await BADownloadManager.shared.withExclusiveControl {
            try BADownloadManager.shared.scheduleDownload(download)
        }
        progress(0.05)
        let finished = try await BackgroundDownloadWaiter.shared.wait(for: identifier, progress: progress)
        try install(source: finished, to: dest)
        return dest
    }

    private func install(source: URL, to dest: URL) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: dest.path) {
            try manager.removeItem(at: dest)
        }
        try manager.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        var isDir: ObjCBool = false
        if manager.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue {
            try manager.copyItem(at: source, to: dest)
        } else {
            try manager.createDirectory(at: dest, withIntermediateDirectories: true)
            try manager.copyItem(at: source, to: dest.appending(path: source.lastPathComponent))
        }
    }
}

enum BackgroundAssetsConfiguration {
    static let appGroupID = "group.dev.anhvule.cairn"
    /// Hosted Background Assets manifest (weights archives linked from here, not in git).
    static let manifestURL = URL(string: "https://raw.githubusercontent.com/anhvule/cairn/main/app/ModelWeights/hosted-manifest.json")!
}

@MainActor
final class BackgroundDownloadWaiter: NSObject, BADownloadManagerDelegate {
    static let shared = BackgroundDownloadWaiter()

    private var continuations: [String: CheckedContinuation<URL, Error>] = [:]
    private var progressHandlers: [String: @Sendable (Double) -> Void] = [:]

    private override init() {
        super.init()
        BADownloadManager.shared.delegate = self
    }

    func wait(
        for identifier: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            continuations[identifier] = continuation
            progressHandlers[identifier] = progress
        }
    }

    nonisolated func downloadDidBegin(_ download: BADownload) {}

    nonisolated func download(
        _ download: BADownload,
        didWriteBytes bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite totalExpectedBytes: Int64
    ) {
        let id = download.identifier
        let fraction = totalExpectedBytes > 0
            ? Double(totalBytesWritten) / Double(totalExpectedBytes) : 0
        Task { @MainActor in
            progressHandlers[id]?(min(0.95, fraction))
        }
    }

    nonisolated func download(_ download: BADownload, finishedWithFileURL url: URL) {
        let id = download.identifier
        Task { @MainActor in
            progressHandlers[id]?(1)
            continuations.removeValue(forKey: id)?.resume(returning: url)
            progressHandlers.removeValue(forKey: id)
        }
    }

    nonisolated func download(_ download: BADownload, failedWithError error: any Error) {
        let id = download.identifier
        Task { @MainActor in
            continuations.removeValue(forKey: id)?
                .resume(throwing: ModelWeightsError.downloadFailed(error.localizedDescription))
            progressHandlers.removeValue(forKey: id)
        }
    }
}