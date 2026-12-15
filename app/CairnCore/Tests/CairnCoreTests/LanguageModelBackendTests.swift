@testable import CairnCore
import Foundation
import FoundationModels
import Testing

struct LanguageModelBackendTests {
    @Test func storedDefaultsToSystem() {
        let prior = LanguageModelBackend.stored
        defer { LanguageModelBackend.stored = prior }
        LanguageModelBackend.stored = .system
        #expect(LanguageModelBackend.stored == .system)
    }

    @MainActor
    @Test func mlxWithoutFolderUsesUnavailableModel() {
        let priorFolder = UserDefaults.standard.string(forKey: "cairn.mlx-model-folder")
        defer { UserDefaults.standard.set(priorFolder, forKey: "cairn.mlx-model-folder") }
        UserDefaults.standard.removeObject(forKey: "cairn.mlx-model-folder")
        MLXLanguageModelLoader.shared.refresh()
        let model = LanguageModelBackend.makeModel(.mlx)
        #expect(model is UnavailableMLXLanguageModel == true)
    }
}