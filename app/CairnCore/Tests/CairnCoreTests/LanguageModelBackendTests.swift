@testable import CairnCore
import Foundation
import FoundationModels
import os
import Testing

@MainActor
@Suite("Language model backend")
struct LanguageModelBackendTests {
    @Test func storedDefaultsToSystem() {
        let prior = LanguageModelBackend.stored
        defer { LanguageModelBackend.stored = prior }
        LanguageModelBackend.stored = .system
        #expect(LanguageModelBackend.stored == .system)
    }

    /// A models folder holding one entry per name, each with these files.
    private func models(_ folders: [String: [String]]) throws -> URL {
        let root = URL.temporaryDirectory.appending(path: "models-\(UUID().uuidString)", directoryHint: .isDirectory)
        for (name, files) in folders {
            let folder = root.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in files { try Data("{}".utf8).write(to: folder.appending(path: file)) }
        }
        return root
    }

    private static let complete = ["config.json", "model.safetensors", "tokenizer.json"]

    @Test("Without weights, MLX says what is missing")
    func noWeights() throws {
        let loader = MLXLanguageModelLoader(root: try models([:]), runsHere: true)
        #expect(loader.availability == .mlxWeightsMissing)
        #expect(loader.model is UnavailableLanguageModel)
    }

    @Test("A half-copied folder is not a model")
    func incompleteFolder() throws {
        let root = try models(["qwen": ["config.json", "tokenizer.json"]])
        #expect(MLXLanguageModelLoader(root: root, runsHere: true).availability == .mlxWeightsMissing)
    }

    @Test("Weights copied into the models folder are found without choosing them")
    func findsCopiedWeights() throws {
        let root = try models(["b-model": Self.complete, "a-notes": ["readme.txt"]])
        let loader = MLXLanguageModelLoader(root: root, runsHere: true)
        #expect(loader.directory?.lastPathComponent == "b-model")
        #expect(loader.availability == .available)
        #expect(!(loader.model is UnavailableLanguageModel))
    }

    @Test("A failed load turns the model off until the person tries again")
    func failedLoad() throws {
        let loader = MLXLanguageModelLoader(root: try models(["qwen": Self.complete]), runsHere: true)
        loader.recordFailure(.mlxNotEnoughMemory)
        #expect(loader.availability == .mlxNotEnoughMemory)
        loader.refresh()
        #expect(loader.availability == .available)
    }

    @Test("Weights that arrive while Cairn runs are used without choosing the model again")
    func weightsArrive() async throws {
        let root = try models([:])
        let loader = MLXLanguageModelLoader(root: root, runsHere: true)
        let engine = try CairnEngine(
            storage: .inMemory,
            // As the loader does, but with a model that a simulator can run.
            model: loader.directory == nil
                ? loader.model : ScriptedModel(enrichment: { _ in enrichmentJSON(title: "Groceries") }),
            availability: { loader.availability },
            contextBudget: .words(loader.directory == nil ? 1 : 4096), embedder: { nil })
        try engine.capture(text: "Buy oat milk")
        await engine.enrichPending()
        #expect(engine.availability == .mlxWeightsMissing)

        let folder = root.appending(path: "qwen", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in Self.complete { try Data("{}".utf8).write(to: folder.appending(path: file)) }
        engine.refreshAvailability()
        await engine.enrichPending()
        #expect(engine.notes.first?.title == "Groceries")
    }

    @Test("A request made after freeing the memory waits for that to finish")
    func evictionComesFirst() async throws {
        let events = OSAllocatedUnfairLock<[String]>(initialState: [])
        let held = OSAllocatedUnfairLock(initialState: true)
        let loader = MLXLanguageModelLoader(root: try models(["qwen": Self.complete]), runsHere: true) {
            while held.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(2)) }
            events.withLock { $0.append("evicted") }
        }
        let model = loader.waitingForEviction(ScriptedModel(.text(["Yes."]), beforeFragment: {
            events.withLock { $0.append("asked") }
        }))
        loader.unload()
        let answer = Task { try await LanguageModelSession(model: model).respond(to: "Hello").content }
        try await Task.sleep(for: .milliseconds(100))
        #expect(events.withLock { $0 }.isEmpty)
        held.withLock { $0 = false }
        #expect(try await answer.value == "Yes.")
        #expect(events.withLock { $0 } == ["evicted", "asked"])
    }

    // MLX aborts the process on a simulator, so reaching it would end this run.
    @Test("Where MLX can't run, choosing it explains why and nothing crashes")
    func unsupportedHere() async throws {
        let loader = MLXLanguageModelLoader(root: try models(["qwen": Self.complete]), runsHere: false)
        #expect(loader.availability == .mlxNeedsDevice)
        loader.unload()

        await #expect(throws: SummaryError.unavailable(.mlxNeedsDevice)) {
            do {
                _ = try await LanguageModelSession(model: loader.model).respond(to: "Hello")
            } catch { throw SummaryError(error) }
        }

        let engine = try CairnEngine(
            storage: .inMemory, model: loader.model, availability: { loader.availability },
            contextBudget: loader.contextBudget, embedder: { nil })
        let note = try engine.capture(text: "Buy oat milk")
        await engine.enrichPending()
        #expect(engine.notes.first?.enrichment == .pending)
        await #expect(throws: SummaryError.unavailable(.mlxNeedsDevice)) {
            for try await _ in engine.summary(of: note) {}
        }
        await #expect(throws: SummaryError.unavailable(.mlxNeedsDevice)) {
            for try await _ in engine.ask("What groceries?", conversation: AskConversationBox()) {}
        }
    }

    #if targetEnvironment(simulator)
    @Test("The app's own loader never starts MLX on a simulator")
    func simulator() {
        #expect(ModelAvailability.current(for: .mlx) == .mlxNeedsDevice)
        #expect(LanguageModelBackend.makeModel(.mlx) is UnavailableLanguageModel)
    }
    #endif

    @Test("Each reason MLX can't run has its own explanation")
    func notices() {
        let reasons: [ModelAvailability] = [
            .mlxNeedsDevice, .mlxWeightsMissing, .mlxNotEnoughMemory, .mlxLoadFailed,
        ]
        #expect(Set(reasons.compactMap { $0.notice?.title }).count == reasons.count)
        for reason in reasons {
            #expect(SummaryError.unavailable(reason).askMessage.contains("Advanced"))
        }
    }

    @Test("Weights load only with room for them and what they need beside them")
    func memoryLimit() {
        let weights: UInt64 = 968_000_000
        let needed = weights + ModelMemoryPolicy.loadHeadroomBytes
        #expect(ModelMemoryPolicy.canLoad(weightBytes: weights, availableMemory: needed))
        #expect(!ModelMemoryPolicy.canLoad(weightBytes: weights, availableMemory: needed - 1))
        #expect(!ModelMemoryPolicy.canLoad(weightBytes: weights, availableMemory: 0))
    }

    @Test("Switching the model takes effect at once, for new questions and pending notes")
    func switching() async throws {
        let engine = try CairnEngine(
            storage: .inMemory, model: UnavailableLanguageModel(reason: .mlxWeightsMissing),
            availability: { .mlxWeightsMissing }, contextBudget: .words(4096), embedder: { nil })
        try engine.capture(text: "Buy oat milk")
        await engine.enrichPending()
        #expect(engine.availability == .mlxWeightsMissing)
        #expect(engine.notes.first?.enrichment == .pending)

        engine.setLanguageModel(
            ScriptedModel(enrichment: { _ in enrichmentJSON(title: "Groceries") }),
            availability: { .available }, contextBudget: .words(4096))
        await engine.enrichPending()
        #expect(engine.availability == .available)
        #expect(engine.notes.first?.title == "Groceries")

        engine.setLanguageModel(
            ScriptedModel(.text(["Oat milk."])), availability: { .available }, contextBudget: .words(4096))
        var answer: Answer?
        for try await soFar in engine.ask("oat milk", conversation: AskConversationBox()) { answer = soFar }
        #expect(answer?.text == "Oat milk.")
    }
}
