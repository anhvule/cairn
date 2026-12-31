import CairnCore
import Foundation
import Testing

@MainActor
@Suite("Semantic search")
struct SearchTests {
    @Test("A note that matches by meaning ranks above an unrelated one")
    func semanticRanking() async throws {
        let embedder = FakeEmbedder()
        let engine = try makeSearchEngine(embedder: { embedder })
        _ = try engine.capture(text: "We blew the cloud budget and overspent on idle VMs.")
        _ = try engine.capture(text: "Recipe: pasta with garlic and olive oil.")
        await engine.indexPending()

        let hits = try await engine.search("cloud budget overspent VMs")

        #expect(hits.first?.note.text.contains("budget") == true)
        #expect(hits.allSatisfy { !$0.isKeyword })
    }

    @Test("Keyword search is used when embeddings are turned off")
    func keywordFallback() async throws {
        let engine = try makeSearchEngine(embedder: { nil })
        _ = try engine.capture(text: "Quarterly budget review for infra.")
        _ = try engine.capture(text: "Pasta night on Friday.")
        await engine.indexPending()

        let hits = try await engine.search("budget")

        #expect(hits.count == 1)
        #expect(hits[0].isKeyword)
        #expect(hits[0].passage.contains("budget"))
    }

    @Test("Deleting a note removes it from results")
    func deleteRemovesFromSearch() async throws {
        let engine = try makeSearchEngine(embedder: { FakeEmbedder() })
        let keeper = try engine.capture(text: "Keep this note about cats.")
        let gone = try engine.capture(text: "Remove this note about dogs.")
        await engine.indexPending()

        try engine.delete(gone.id)
        let hits = try await engine.search("dogs")

        #expect(hits.isEmpty)
        let still = try await engine.search("cats")
        #expect(still.first?.note.id == keeper.id)
    }

    @Test("A new embedder version triggers a full re-index on reopen")
    func reindexOnEmbedderChange() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let engine = try makeSearchEngine(
                .file(url),
                embedder: { FakeEmbedder(version: "1") }
            )
            _ = try engine.capture(text: "Unique searchable phrase alpha bravo.")
            await engine.indexPending()
        }
        let reopened = try makeSearchEngine(
            .file(url),
            embedder: { FakeEmbedder(version: "2") }
        )
        await reopened.indexPending()
        let hits = try await reopened.search("alpha bravo")
        #expect(hits.count == 1)
    }
}

@MainActor
private func makeSearchEngine(
    _ storage: Storage = .inMemory,
    embedder: @escaping () -> (any Embedder)? = { FakeEmbedder() }
) throws -> CairnEngine {
    try CairnEngine(
        storage: storage,
        model: ScriptedModel(.text([])),
        availability: { .appleIntelligenceOff },
        contextBudget: .words(4096),
        embedder: embedder
    )
}

private func temporaryStoreURL() -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "CairnTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        .appending(path: "Cairn.store")
}