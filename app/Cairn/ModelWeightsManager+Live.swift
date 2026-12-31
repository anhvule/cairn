import CairnCore

extension ModelWeightsManager {
    static let live = ModelWeightsManager(downloader: BackgroundAssetsModelDownloader.shared)
}