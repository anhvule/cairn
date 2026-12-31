import Foundation

/// Fetches model files, also while Cairn isn't running, and puts each finished
/// one in the `WeightsInbox`. It carries addresses of model files and nothing
/// from a note. The app's is `BackgroundAssetsTransport`.
@MainActor
public protocol ModelWeightsTransport: AnyObject {
    /// Called for every download, also one started before a relaunch.
    var onEvent: ((ModelWeightsEvent) -> Void)? { get set }
    func start(_ part: ModelWeightsOffering.Part, of model: String) throws
    /// The names of this model's parts that are still on their way.
    func pendingFiles(of model: String) async throws -> Set<String>
    /// Returns when the same parts can be started again.
    func cancel(_ model: String) async
}

public enum ModelWeightsEvent: Sendable {
    case received(bytes: UInt64, model: String, file: String)
    /// The file is in the inbox.
    case finished(model: String, file: String)
    case failed(any Error, model: String, file: String)
}
