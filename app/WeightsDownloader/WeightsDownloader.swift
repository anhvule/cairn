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
        } catch {
            log.error("\(download.identifier, privacy: .public) was lost: \(error, privacy: .public)")
        }
    }

    /// Cairn sees that the file is missing and offers to go on.
    func backgroundDownload(_ download: BADownload, failedWithError error: any Error) {
        log.error("\(download.identifier, privacy: .public) failed: \(error, privacy: .public)")
    }
}

private let log = Logger(subsystem: "dev.cairn", category: "WeightsDownloader")
