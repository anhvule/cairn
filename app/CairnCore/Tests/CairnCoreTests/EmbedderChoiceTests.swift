@testable import CairnCore
import Foundation
import os
import Testing

@MainActor
@Suite("Choosing an embedder", .serialized)
struct EmbedderChoiceTests {
    @Test("Choosing another embedder embeds every note again with it")
    func switchingRebuildsIndex() async throws {
        let stored = EmbedderChoice.stored
        defer { EmbedderChoice.stored = stored }
        let first = RecordingEmbedder(id: "first")
        let second = RecordingEmbedder(id: "second")
        let current = OSAllocatedUnfairLock<any Embedder>(initialState: first)
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let texts = ["grocery budget tomatoes", "dentist on Tuesday", "bike brake squeals"]
        do {
            let engine = try makeEngine(.file(url)) { current.withLock { $0 } }
            for text in texts { _ = try engine.capture(text: text) }
            await engine.indexPending()
            #expect(Set(first.embedded) == Set(texts))

            current.withLock { $0 = second }
            engine.setEmbedderChoice(.coreAI)
            await second.waitUntilEmbedded(texts.count)

            #expect(EmbedderChoice.stored == .coreAI)
            #expect(Set(second.embedded) == Set(texts))
            let asked = first.embedded.count
            let hits = try await engine.search("dentist")
            #expect(hits.first?.note.text == "dentist on Tuesday")
            #expect(hits.allSatisfy { !$0.isKeyword })
            #expect(first.embedded.count == asked, "the old embedder was used after the switch")
        }
    }

    @Test("Vectors still being made when the embedder changes are thrown away")
    func switchingWhileIndexing() async throws {
        let stored = EmbedderChoice.stored
        defer { EmbedderChoice.stored = stored }
        // Vectors of another size: one left behind would never match a query.
        let slow = RecordingEmbedder(id: "slow", dimension: 8, held: true)
        let next = RecordingEmbedder(id: "next")
        let current = OSAllocatedUnfairLock<any Embedder>(initialState: slow)
        let engine = try makeEngine { current.withLock { $0 } }
        _ = try engine.capture(text: "grocery budget tomatoes")
        await slow.waitUntilEmbedded(1)

        current.withLock { $0 = next }
        engine.setEmbedderChoice(.coreAI)
        await engine.indexPending()
        slow.release()
        try await Task.sleep(for: .milliseconds(100))

        let hits = try await engine.search("tomatoes")
        #expect(hits.count == 1)
        #expect(hits.allSatisfy { !$0.isKeyword })
    }

    @Test("With no embedder to use, search matches words")
    func unavailableEmbedder() async throws {
        let stored = EmbedderChoice.stored
        defer { EmbedderChoice.stored = stored }
        let current = OSAllocatedUnfairLock<(any Embedder)?>(initialState: FakeEmbedder())
        let engine = try makeEngine { current.withLock { $0 } }
        _ = try engine.capture(text: "grocery budget tomatoes")
        await engine.indexPending()

        current.withLock { $0 = nil }
        engine.setEmbedderChoice(.coreAI)
        await engine.indexPending()

        let hits = try await engine.search("tomatoes")
        #expect(hits.count == 1)
        #expect(hits.allSatisfy { $0.isKeyword })
    }

    @Test("A missing model file or vocabulary is named")
    func missingFiles() throws {
        let directory = URL.temporaryDirectory
            .appending(path: "CairnEmbeddings-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(CoreAIEmbedder.problem(in: directory)?.contains("sentence.aimodel is missing") == true)
        #expect(CoreAIEmbedder(directory: directory) == nil)

        try FileManager.default.createDirectory(
            at: directory.appending(path: "sentence.aimodel"), withIntermediateDirectories: true)
        #expect(CoreAIEmbedder.problem(in: directory)?.contains("vocab.txt is missing") == true)

        // Both there, but no phone to run them on, or not a model at all.
        try Data().write(to: directory.appending(path: "vocab.txt"))
        #expect(CoreAIEmbedder.problem(in: directory) != nil)
        #expect(CoreAIEmbedder(directory: directory) == nil)
        #expect(EmbedderChoice.nlContextual.problem == nil)
    }

    private func makeEngine(
        _ storage: Storage = .inMemory,
        embedder: @escaping () -> (any Embedder)?
    ) throws -> CairnEngine {
        try CairnEngine(
            storage: storage,
            model: ScriptedModel(.text([])),
            availability: { .appleIntelligenceOff },
            contextBudget: .words(4096),
            embedder: embedder)
    }
}

/// A `FakeEmbedder` that keeps what it was asked for and can hold its answers.
private final class RecordingEmbedder: Embedder {
    private struct State {
        var texts: [String] = []
        var held: Bool
    }

    let id: String
    let version = "1"
    let dimension: Int
    private let state: OSAllocatedUnfairLock<State>

    init(id: String, dimension: Int = 32, held: Bool = false) {
        self.id = id
        self.dimension = dimension
        state = OSAllocatedUnfairLock(initialState: State(held: held))
    }

    var embedded: [String] { state.withLock { $0.texts } }

    func release() { state.withLock { $0.held = false } }

    func waitUntilEmbedded(_ count: Int) async {
        while Set(embedded).count < count { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func embed(_ texts: [String]) async throws -> [[Float]] {
        state.withLock { $0.texts += texts }
        while state.withLock({ $0.held }) { try await Task.sleep(for: .milliseconds(5)) }
        return try await FakeEmbedder(id: id, dimension: dimension).embed(texts)
    }
}
