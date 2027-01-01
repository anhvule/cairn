import BackgroundAssets
import ExtensionFoundation
import os
import WeightsInbox

/// Takes finished model files while Cairn isn't in front: iOS then starts this
/// extension instead of calling the app. Without it iOS deletes them. Cairn
/// checks and installs the files when it is next opened.
@main
struct WeightsDownloader: BADownloaderExtension {
    /// Cairn downloads only when asked to, never on install or on a schedule.
    func downloads(
        for request: BAContentRequest, manifestURL: URL, extensionInfo: BAAppExtensionInfo
    ) -> Set<BADownload> { [] }

    func backgroundDownload(_ download: BADownload, finishedWithFileURL file: URL) {
        do {
            let kept = try WeightsInbox()?.receive(file, identifier: download.identifier) ?? false
            log.notice("\(download.identifier, privacy: .public) finished, kept: \(kept)")
            if kept { startNext(after: download) }
        } catch {
            log.error("\(download.identifier, privacy: .public) was lost: \(error, privacy: .public)")
        }
    }

    /// Cairn isn't there to do it. After a failure it starts nothing: without a
    /// connection that would go on for ever. Cairn goes on when it is opened.
    private func startNext(after finished: BADownload) {
        guard let inbox = WeightsInbox(), let (model, name) = WeightsInbox.parts(of: finished.identifier) else { return }
        do {
            let manager = BADownloadManager.shared
            // Several parts can arrive at the same time.
            starting.lock()
            defer { starting.unlock() }
            let running = try manager.fetchCurrentDownloads().compactMap { WeightsInbox.parts(of: $0.identifier) }
                .filter { $0.model == model && $0.file != name }
            for part in try inbox.takeNext(of: model, running: running.count) {
                do {
                    try manager.scheduleDownload(part.download(of: model))
                    log.notice("\(part.name, privacy: .public) started")
                } catch let error as NSError
                    where error.domain == BAErrorDomain && error.code == BAErrorCode.downloadAlreadyScheduled.rawValue {
                    // Cairn was opened meanwhile and has started it.
                } catch {
                    // As in Low Power Mode. The next part to arrive tries it again, or Cairn when opened.
                    log.error("\(part.name, privacy: .public) not started: \(error, privacy: .public)")
                    try inbox.putBack(part, of: model)
                }
            }
        } catch {
            log.error("Nothing started after \(name, privacy: .public): \(error, privacy: .public)")
        }
    }

    /// Cairn sees that the part is missing and fetches it again.
    func backgroundDownload(_ download: BADownload, failedWithError error: any Error) {
        log.error("\(download.identifier, privacy: .public) failed: \(error, privacy: .public)")
    }
}

private let starting = NSLock()
private let log = Logger(subsystem: "dev.cairn", category: "WeightsDownloader")
