import Foundation

/// Where CairnEngine keeps its notes.
public enum Storage: Sendable, Equatable {
    /// The app's store: `CairnEngine.defaultStoreURL`, on disk.
    case onDisk
    /// An on-disk store at a specific file URL.
    case file(URL)
    /// A store that lives only as long as the engine. For tests and previews.
    case inMemory
}
