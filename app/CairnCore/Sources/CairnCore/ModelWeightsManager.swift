import Foundation
import Observation

@MainActor
@Observable
public final class ModelWeightsManager {
    public private(set) var offerings: [ModelWeightsOffering] = []
    public private(set) var installedIDs: Set<String> = []
    public var activeDownloadID: String?
    public var downloadProgress: Double = 0
    public var lastFreedBytes: UInt64?
    public var lastError: String?

    private let downloader: any ModelWeightsDownloading

    public convenience init(downloader: any ModelWeightsDownloading) {
        self.init(
            downloader: downloader,
            offerings: (try? ModelWeightsCatalog.load().offerings) ?? [])
    }

    init(downloader: any ModelWeightsDownloading, offerings: [ModelWeightsOffering]) {
        self.downloader = downloader
        self.offerings = offerings
    }

    public func refreshInstalled() {
        installedIDs = Set(offerings.map(\.id).filter(ModelWeightsStore.isInstalled))
    }

    public func blockReason(for offering: ModelWeightsOffering) -> String? {
        ModelMemoryPolicy.blockReason(estimatedMemoryBytes: offering.estimatedMemoryBytes)
    }

    public func canDownload(_ offering: ModelWeightsOffering) -> Bool {
        offering.hasDownloadSource
            && activeDownloadID == nil
            && blockReason(for: offering) == nil
            && !installedIDs.contains(offering.id)
    }

    public func download(_ offering: ModelWeightsOffering) async {
        guard offering.hasDownloadSource else { return }
        if let reason = blockReason(for: offering) {
            lastError = reason
            return
        }
        guard canDownload(offering) else { return }
        lastError = nil
        lastFreedBytes = nil
        activeDownloadID = offering.id
        downloadProgress = 0
        defer {
            activeDownloadID = nil
            downloadProgress = 0
        }
        do {
            _ = try await downloader.download(offering) { [weak self] value in
                Task { @MainActor in
                    self?.downloadProgress = value
                }
            }
            ModelWeightsStore.selectForMLXBackend(offering.id)
            refreshInstalled()
        } catch let error as ModelWeightsError {
            if case .downloadFailed(let text) = error {
                lastError = text
            } else {
                lastError = String(describing: error)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func delete(_ offering: ModelWeightsOffering) {
        guard ModelWeightsStore.isInstalled(offering.id) else { return }
        do {
            let freed = try ModelWeightsStore.deleteInstalled(offering.id)
            lastFreedBytes = freed
            if UserDefaults.standard.string(forKey: ModelWeightsStore.selectionKey) == offering.id {
                UserDefaults.standard.removeObject(forKey: ModelWeightsStore.selectionKey)
                MLXLanguageModelLoader.shared.refresh()
            }
            // The model may still be in memory, with its files gone.
            MLXLanguageModelLoader.shared.unload()
            refreshInstalled()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
