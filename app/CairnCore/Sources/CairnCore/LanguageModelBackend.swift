import Foundation
import FoundationModels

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
        case .system:
            return SystemLanguageModel.default
        case .mlx:
            return MLXLanguageModelLoader.shared.model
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
        case .mlx:
            MLXLanguageModelLoader.shared.model is UnavailableMLXLanguageModel ? .unavailable : .available
        }
    }
}

/// Loads an `MLXLanguageModel` from `Documents/models/<name>` when present ([#16](https://github.com/anhvule/cairn/issues/16), [#19](https://github.com/anhvule/cairn/issues/19)).
@MainActor
public final class MLXLanguageModelLoader {
    public static let shared = MLXLanguageModelLoader()

    private init() {}

    public private(set) var model: any LanguageModel = SystemLanguageModel.default
    public var selectedFolderName: String? {
        UserDefaults.standard.string(forKey: "cairn.mlx-model-folder")
    }

    public func refresh() {
        guard let name = selectedFolderName else {
            model = UnavailableMLXLanguageModel()
            return
        }
        let directory = URL.documentsDirectory.appending(path: "models/\(name)")
        guard FileManager.default.fileExists(atPath: directory.path) else {
            model = UnavailableMLXLanguageModel()
            return
        }
        if let mlx = MLXLanguageModel(directory: directory) {
            model = mlx
        } else {
            model = UnavailableMLXLanguageModel()
        }
    }
}