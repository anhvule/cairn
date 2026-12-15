import BackgroundAssets
import Foundation

/// Lets Background Assets downloads continue when Cairn is not foreground ([#19](https://github.com/anhvule/cairn/issues/19)).
@main
struct CairnBackgroundDownloader: ManagedDownloaderExtension {
    func shouldDownload(_ assetPack: AssetPack) -> Bool {
        true
    }
}