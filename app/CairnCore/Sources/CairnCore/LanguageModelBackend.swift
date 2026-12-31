import Foundation
import FoundationModels
import MLXFoundationModels
import Observation

/// Which on-device language model powers Ask and Enrichment ([#16](https://github.com/anhvule/cairn/issues/16)).
public enum LanguageModelBackend: String, CaseIterable, Sendable {
    case system
    case mlx

    public static var stored: LanguageModelBackend {
        get {
            LanguageModelBackend(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }

    private static let key = "cairn.language-model-backend"

    @MainActor
    public static func makeModel(_ backend: LanguageModelBackend) -> any LanguageModel {
        switch backend {
        case .system: SystemLanguageModel.default
        case .mlx: MLXLanguageModelLoader.shared.model
        }
    }

    /// How much fits in one request to the backend's model.
    @MainActor
    public static func contextBudget(for backend: LanguageModelBackend) -> ContextBudget {
        switch backend {
        case .system: .system
        case .mlx: MLXLanguageModelLoader.shared.contextBudget
        }
    }

    public var displayName: String {
        switch self {
        case .system: "Apple Intelligence"
        case .mlx: "MLX open model"
        }
    }
}

extension ModelAvailability {
    /// Whether the model behind `backend` can run right now.
    @MainActor
    public static func current(for backend: LanguageModelBackend) -> ModelAvailability {
        switch backend {
        case .system: .system
        case .mlx: MLXLanguageModelLoader.shared.availability
        }
    }
}

/// Finds the open model's weights in `Documents/models/<name>` and builds the
/// model that runs them. The weights load on the first request.
@MainActor
@Observable
public final class MLXLanguageModelLoader {
    public static let shared = MLXLanguageModelLoader()

    /// Why the last load failed. Stays until `refresh()`, so a model that can't
    /// load isn't tried again for every note.
    private(set) var recordedFailure: ModelAvailability?
    /// Changes when files or settings may have, so views read the folder again.
    private var refreshes = 0
    @ObservationIgnored let root: URL
    /// Remembers the chosen folder's name.
    @ObservationIgnored private let defaults: UserDefaults
    private static let selectionKey = "cairn.mlx-model-folder"
    @ObservationIgnored private let runsHere: Bool
    @ObservationIgnored private let evict: @Sendable () async -> Void
    /// The last `unload()`, which the next request waits for.
    @ObservationIgnored private var eviction: Task<Void, Never>?

    /// MLX aborts the whole process on a simulator, whose GPU can't do what it
    /// needs (decision 0016), so nothing here may start it there.
    #if targetEnvironment(simulator)
    nonisolated static let runsOnThisDevice = false
    #else
    nonisolated static let runsOnThisDevice = true
    #endif

    /// Without the other defaults, which would make the app link MLX itself.
    public convenience init(root: URL, defaults: UserDefaults) {
        self.init(root: root, defaults: defaults, runsHere: Self.runsOnThisDevice)
    }

    init(
        root: URL = ModelWeightsStore.root,
        defaults: UserDefaults = .standard,
        runsHere: Bool = MLXLanguageModelLoader.runsOnThisDevice,
        evict: @escaping @Sendable () async -> Void = { await MLXLanguageModel.evictAll() }
    ) {
        self.root = root
        self.defaults = defaults
        self.runsHere = runsHere
        self.evict = evict
    }

    /// The chosen folder, or the first one with a model in it, so weights copied
    /// from a Mac work without choosing.
    var directory: URL? {
        if let name = defaults.string(forKey: Self.selectionKey),
           ModelWeightsStore.holdsModel(root.appending(path: name)) {
            return root.appending(path: name)
        }
        return ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter(ModelWeightsStore.holdsModel)
            .min { $0.lastPathComponent < $1.lastPathComponent }
    }

    public var availability: ModelAvailability {
        _ = refreshes
        guard runsHere else { return .mlxNeedsDevice }
        guard directory != nil else { return .mlxWeightsMissing }
        return recordedFailure ?? .available
    }

    /// The model, or one that only says why there is none.
    var model: any LanguageModel {
        guard runsHere, let directory else { return UnavailableLanguageModel(reason: availability) }
        return waitingForEviction(MLXModel.make(directory: directory, loadFailed: { [weak self] reason in
            await self?.recordFailure(reason)
        }))
    }

    /// An eviction also cancels a load in progress. Without the wait, one asked
    /// for before a request could still drop what that request is loading.
    func waitingForEviction(_ model: some LanguageModel) -> some LanguageModel {
        DelayedLanguageModel(base: model) { [weak self] in await self?.eviction?.value }
    }

    var contextBudget: ContextBudget {
        guard let directory else {
            // Nothing runs without weights, so nothing is measured either.
            return ContextBudget(contextSize: MLXModel.contextSize) { $0.utf8.count }
        }
        return MLXModel.budget(directory: directory)
    }

    /// Chooses the folder to use, or with `nil` the first one with a model.
    func select(_ name: String?) {
        defaults.set(name, forKey: Self.selectionKey)
        refresh()
    }

    /// Looks for weights again and allows another try after a failed load.
    public func refresh() {
        recordedFailure = nil
        refreshes += 1
    }

    /// Frees the model's memory; the next request loads it again. An answer in
    /// progress finishes first and frees it then. One still waiting for the
    /// model to load fails as `.busy`.
    public func unload() {
        guard runsHere else { return }
        let earlier = eviction
        eviction = Task { [evict] in
            await earlier?.value
            await evict()
        }
    }

    func recordFailure(_ reason: ModelAvailability) {
        recordedFailure = reason
    }
}

/// Runs `base` once `ready` returns.
private struct DelayedLanguageModel<Base: LanguageModel>: LanguageModel {
    let base: Base
    let ready: @Sendable () async -> Void

    var capabilities: LanguageModelCapabilities { base.capabilities }
    var executorConfiguration: Base.Executor.Configuration { base.executorConfiguration }

    struct Executor: LanguageModelExecutor {
        let base: Base.Executor

        init(configuration: Base.Executor.Configuration) throws {
            base = try Base.Executor(configuration: configuration)
        }

        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: DelayedLanguageModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            await model.ready()
            try await base.respond(to: request, model: model.base, streamingInto: channel)
        }
    }
}

/// Stands in where the chosen model can't run. Every request says why.
struct UnavailableLanguageModel: LanguageModel {
    let reason: ModelAvailability

    var capabilities: LanguageModelCapabilities { .init([.guidedGeneration, .toolCalling]) }
    var executorConfiguration: Executor.Configuration { .init() }

    struct Executor: LanguageModelExecutor {
        struct Configuration: Hashable, Sendable {}
        init(configuration: Configuration) {}
        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: UnavailableLanguageModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            throw SummaryError.unavailable(model.reason)
        }
    }
}
