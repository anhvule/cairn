import BackgroundAssets
import CairnCore
import Foundation
import os
import WeightsInbox

/// Fetches model files with Background Assets, one download for each part
/// ([#19](https://github.com/anhvule/cairn/issues/19), decision 0019). iOS does
/// the downloading, so it goes on while Cairn is in the background or closed.
/// It sends the address of a model file, never anything from a note.
@MainActor
final class BackgroundAssetsTransport: ModelWeightsTransport {
    var onEvent: ((ModelWeightsEvent) -> Void)?

    private let manager = BADownloadManager.shared
    private let delegate: Delegate

    init(inbox: WeightsInbox?) {
        delegate = Delegate(inbox: inbox)
        delegate.report = { [weak self] event in
            Task { @MainActor in self?.onEvent?(event) }
        }
        manager.delegate = delegate
    }

    func start(_ part: ModelWeightsOffering.Part, of model: String) throws {
        let download = part.download(of: model)
        // Now, not when iOS sees fit: somebody has just asked for it. iOS makes
        // it a background download when Cairn leaves the screen.
        do {
            do {
                try manager.startForegroundDownload(download)
            } catch let error as NSError
                where error.domain == BAErrorDomain
                && error.code == BAErrorCode.callFromInactiveProcessNotAllowed.rawValue {
                // Cairn has left the screen but still runs.
                try manager.scheduleDownload(download)
            }
        } catch let error as NSError
            where error.domain == BAErrorDomain && error.code == BAErrorCode.downloadAlreadyScheduled.rawValue {
            // iOS is still fetching it for an earlier request, for example from
            // before Cairn was deleted and installed again. That one will do.
        } catch let error as NSError
            where error.domain == BAErrorDomain
            && error.code == BAErrorCode.downloadBackgroundActivityProhibited.rawValue {
            throw ModelWeightsNotNow()
        }
    }

    func pendingFiles(of model: String) async throws -> Set<String> {
        Set(try await downloads(of: model).compactMap { WeightsInbox.parts(of: $0.identifier)?.file })
    }

    func cancel(_ model: String) async {
        for download in (try? await downloads(of: model)) ?? [] {
            delegate.cancelled.withLock { _ = $0.insert(download.uniqueIdentifier) }
            // Throws when it has just finished, which is as good.
            try? manager.cancel(download)
        }
        // iOS refuses to start a download again while it still lists the old one.
        for _ in 0..<50 {
            guard let left = try? await downloads(of: model), !left.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func downloads(of model: String) async throws -> [BADownload] {
        try await manager.currentDownloads.filter { WeightsInbox.parts(of: $0.identifier)?.model == model }
    }
}

/// Called on a queue of the framework's own.
private final class Delegate: NSObject, BADownloadManagerDelegate, @unchecked Sendable {
    /// Set once, before the first download can call back.
    var report: @Sendable (ModelWeightsEvent) -> Void = { _ in }
    /// Downloads Cairn cancelled, whose failure is no news.
    let cancelled = OSAllocatedUnfairLock<Set<String>>(initialState: [])
    private let inbox: WeightsInbox?
    private let reported = OSAllocatedUnfairLock<[String: Int64]>(initialState: [:])

    init(inbox: WeightsInbox?) { self.inbox = inbox }

    func download(
        _ download: BADownload, didWriteBytes: Int64, totalBytesWritten total: Int64,
        totalBytesExpectedToWrite expected: Int64
    ) {
        guard let (model, file) = WeightsInbox.parts(of: download.identifier) else { return }
        // Two hundred steps are enough for a progress bar.
        let isNews = reported.withLock { last in
            guard total - (last[download.uniqueIdentifier] ?? 0) >= expected / 200 else { return false }
            last[download.uniqueIdentifier] = total
            return true
        }
        if isNews { report(.received(bytes: UInt64(max(0, total)), model: model, file: file)) }
    }

    func download(_ download: BADownload, finishedWithFileURL url: URL) {
        guard let (model, file) = WeightsInbox.parts(of: download.identifier) else { return }
        do {
            // The file is deleted when this method returns.
            if try inbox?.receive(url, identifier: download.identifier) == true {
                report(.finished(model: model, file: file))
            }
        } catch {
            report(.failed(error, model: model, file: file))
        }
    }

    func download(_ download: BADownload, failedWithError error: any Error) {
        guard let (model, file) = WeightsInbox.parts(of: download.identifier),
              cancelled.withLock({ $0.remove(download.uniqueIdentifier) }) == nil
        else { return }
        Logger(subsystem: "dev.cairn", category: "ModelWeights")
            .error("\(download.identifier, privacy: .public) failed: \(error, privacy: .public)")
        report(.failed(error, model: model, file: file))
    }
}
