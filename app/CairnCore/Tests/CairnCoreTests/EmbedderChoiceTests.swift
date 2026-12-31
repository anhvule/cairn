@testable import CairnCore
import Testing

struct EmbedderChoiceTests {
    @MainActor
    @Test func switchingEmbedderRebuildsIndex() async throws {
        let engine = try CairnEngine(
            storage: .inMemory,
            embedder: { FakeEmbedder(id: "nl-contextual", version: "1") })
        _ = try engine.capture(text: "grocery budget tomatoes")
        await engine.indexPending()
        let before = try await engine.search("tomatoes")
        #expect(!before.isEmpty)

        engine.setEmbedderChoice(.coreAI)
        await engine.indexPending()
        let rows = try await engine.search("tomatoes")
        #expect(!rows.isEmpty)
    }
}