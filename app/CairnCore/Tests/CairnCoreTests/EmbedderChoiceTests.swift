@testable import CairnCore
import Foundation
import os
import SwiftData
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
            try await eventually { Set(second.embedded).count == texts.count }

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
        let text = "grocery budget tomatoes"
        // Vectors of another size: one left behind would never match a query.
        let slow = RecordingEmbedder(id: "slow", dimension: 8, holding: [text])
        let next = RecordingEmbedder(id: "next")
        let current = OSAllocatedUnfairLock<any Embedder>(initialState: slow)
        let engine = try makeEngine { current.withLock { $0 } }
        _ = try engine.capture(text: text)
        try await eventually { slow.asked == [text] }

        current.withLock { $0 = next }
        engine.setEmbedderChoice(.coreAI)
        await engine.indexPending()
        // The switch queued the note again. Held there, that can't hide what
        // became of the slow embedder's vectors.
        next.hold([text])
        slow.release()
        try await eventually { next.asked == [text, text] }

        let hits = try await engine.search("tomatoes")
        #expect(hits.count == 1)
        #expect(hits.allSatisfy { !$0.isKeyword })
        next.release()
    }

    @Test("A new embedder starts at once, though the old one hasn't answered")
    func switchingDoesNotWait() async throws {
        let stored = EmbedderChoice.stored
        defer { EmbedderChoice.stored = stored }
        let texts = ["grocery budget tomatoes", "dentist on Tuesday"]
        let slow = RecordingEmbedder(id: "slow", holding: Set(texts))
        let next = RecordingEmbedder(id: "next")
        let current = OSAllocatedUnfairLock<any Embedder>(initialState: slow)
        let engine = try makeEngine { current.withLock { $0 } }
        for text in texts { _ = try engine.capture(text: text) }
        try await eventually { !slow.asked.isEmpty }

        current.withLock { $0 = next }
        engine.setEmbedderChoice(.coreAI)
        try await eventually(within: .seconds(5)) { Set(next.embedded) == Set(texts) }
        slow.release()

        // The stopped task must not have cleared the way for a second one.
        _ = try engine.capture(text: "bike brake squeals")
        try await eventually { next.embedded.contains("bike brake squeals") }
        #expect(slow.asked.count == 1, "the old embedder was asked again")
    }

    @Test("A queued note is embedded once, as it is by then, and not at all once deleted")
    func queuedNotes() async throws {
        let embedder = RecordingEmbedder(id: "slow", holding: ["dentist on Tuesday"])
        let engine = try makeEngine { embedder }
        _ = try engine.capture(text: "dentist on Tuesday")
        try await eventually { !embedder.asked.isEmpty }

        let edited = try engine.capture(text: "grocery budget")
        try engine.setText("grocery budget tomatoes", of: edited.id)
        let deleted = try engine.capture(text: "passport renewal")
        try engine.delete(deleted.id)
        _ = try engine.capture(text: "bike brake squeals")
        embedder.release()

        try await eventually { embedder.embedded.contains("bike brake squeals") }
        #expect(embedder.asked == ["dentist on Tuesday", "grocery budget tomatoes", "bike brake squeals"])
    }

    @Test("A note captured while the others are being indexed doesn't stop them")
    func capturingWhileIndexing() async throws {
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let texts = ["grocery budget tomatoes", "dentist on Tuesday", "bike brake squeals"]
        do {
            let engine = try makeEngine(.file(url)) { nil }
            for text in texts { _ = try engine.capture(text: text) }
        }
        let embedder = RecordingEmbedder(id: "slow", holding: Set(texts), honoursCancellation: true)
        let engine = try makeEngine(.file(url)) { embedder }
        try await eventually { !embedder.asked.isEmpty }

        _ = try engine.capture(text: "passport renewal")
        embedder.release()

        try await eventually { Set(embedder.embedded) == Set(texts + ["passport renewal"]) }
    }

    @Test("A note deleted while it is being indexed leaves no vectors")
    func deletingWhileIndexing() async throws {
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let embedder = RecordingEmbedder(id: "slow", holding: ["dentist on Tuesday"])
        let engine = try makeEngine(.file(url)) { embedder }
        let note = try engine.capture(text: "dentist on Tuesday")
        try await eventually { !embedder.asked.isEmpty }

        try engine.delete(note.id)
        _ = try engine.capture(text: "bike brake squeals")
        embedder.release()
        // Queued behind the deleted one, so that one is finished with by now.
        try await eventually { try storedPassages(url).contains("bike brake squeals") }

        #expect(try storedPassages(url) == ["bike brake squeals"])
    }

    @Test("Vectors outlive a launch without a usable embedder, unless the note changed")
    func vectorsKeptWithoutEmbedder() async throws {
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let engine = try makeEngine(.file(url)) { FakeEmbedder() }
            _ = try engine.capture(text: "grocery budget tomatoes")
            _ = try engine.capture(text: "dentist on Tuesday")
            await engine.indexPending()
        }
        #expect(try storedPassages(url) == ["dentist on Tuesday", "grocery budget tomatoes"])

        for unusable in [nil, FailingEmbedder()] as [(any Embedder)?] {
            let engine = try makeEngine(.file(url)) { unusable }
            await engine.indexPending()
            #expect(try storedPassages(url) == ["dentist on Tuesday", "grocery budget tomatoes"])
        }

        let engine = try makeEngine(.file(url)) { nil }
        let dentist = try #require(engine.notes.first { $0.text.contains("dentist") })
        try engine.setText("dentist on Friday", of: dentist.id)
        await engine.indexPending()
        #expect(try storedPassages(url) == ["grocery budget tomatoes"])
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

/// The passages with vectors in the store, in alphabetical order.
@MainActor
private func storedPassages(_ url: URL) throws -> [String] {
    let schema = Schema(versionedSchema: SchemaV4.self)
    let container = try ModelContainer(
        for: schema, configurations: ModelConfiguration(schema: schema, url: url))
    return try ModelContext(container).fetch(FetchDescriptor<ChunkRecord>()).map(\.passage).sorted()
}

/// An embedder whose model can't be loaded.
private struct FailingEmbedder: Embedder {
    let id = "fake"
    let version = "1"
    let dimension = 32
    func embed(_ texts: [String]) async throws -> [[Float]] { throw EmbedderError.assetsUnavailable }
}

/// A `FakeEmbedder` that keeps what it was asked for and can hold its answers.
private final class RecordingEmbedder: Embedder {
    private struct State {
        var asked: [String] = []
        var embedded: [String] = []
        var held: Set<String>
    }

    let id: String
    let version = "1"
    let dimension: Int
    private let honoursCancellation: Bool
    private let state: OSAllocatedUnfairLock<State>

    init(id: String, dimension: Int = 32, holding held: Set<String> = [], honoursCancellation: Bool = false) {
        self.id = id
        self.dimension = dimension
        self.honoursCancellation = honoursCancellation
        state = OSAllocatedUnfairLock(initialState: State(held: held))
    }

    var asked: [String] { state.withLock { $0.asked } }
    /// The texts it gave vectors for.
    var embedded: [String] { state.withLock { $0.embedded } }

    /// Holds the answer for these texts until `release()`.
    func hold(_ texts: Set<String>) { state.withLock { $0.held = texts } }
    func release() { hold([]) }

    func embed(_ texts: [String]) async throws -> [[Float]] {
        state.withLock { $0.asked += texts }
        while state.withLock({ !$0.held.isDisjoint(with: texts) }) {
            // A task of its own, because a cancelled one can't sleep.
            await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value
            if honoursCancellation { try Task.checkCancellation() }
        }
        if honoursCancellation { try Task.checkCancellation() }
        state.withLock { $0.embedded += texts }
        return try await FakeEmbedder(id: id, dimension: dimension).embed(texts)
    }
}
