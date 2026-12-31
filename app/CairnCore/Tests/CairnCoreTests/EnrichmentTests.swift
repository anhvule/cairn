import CairnCore
import Foundation
import FoundationModels
import Testing
import os

/// Enrichment, exercised through CairnCore's public API with the scripted fake.
@MainActor
@Suite("Enrichment", .timeLimit(.minutes(1)))
struct EnrichmentTests {
    private func engine(
        _ model: ScriptedModel,
        storage: Storage = .inMemory,
        availability: SwitchableAvailability = SwitchableAvailability(.available),
        contextSize: Int = 4096,
        retryDelay: Duration = .seconds(30)
    ) throws -> CairnEngine {
        try CairnEngine(
            storage: storage,
            now: TestClock().next,
            model: model,
            availability: { availability.value },
            contextBudget: .words(contextSize),
            retryDelay: retryDelay
        )
    }

    /// A model that always files a note the same way.
    private func filing(
        title: String = "Infra budget",
        tags: [String] = ["budget"],
        summary: String = "Infra spending is too high."
    ) -> ScriptedModel {
        let json = enrichmentJSON(title: title, tags: tags, summary: summary)
        return ScriptedModel(enrichment: { _ in json })
    }

    @Test("Capture returns a saved, pending note while the model is still working")
    func captureDoesNotWait() async throws {
        let gate = Gate()
        let engine = try engine(ScriptedModel(enrichment: { _ in
            await gate.wait()
            return enrichmentJSON(title: "Later")
        }))

        let note = try engine.capture(text: "We're overspending on infra")
        await gate.reached()

        #expect(note.enrichment == .pending)
        #expect(engine.notes == [note])

        gate.open()
        await engine.enrichPending()
        #expect(engine.notes.first?.title == "Later")
        #expect(engine.notes.first?.enrichment == .done)
    }

    @Test("Enrichment gives a title, tags and a summary, and they persist")
    func fillsFields() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = try engine(filing(), storage: .file(url))
        try first.capture(text: "We're overspending on infra")
        await first.enrichPending()

        let reopened = try engine(filing(), storage: .file(url))
        let note = try #require(reopened.notes.first)

        #expect(note.title == "Infra budget")
        #expect(note.tags == ["budget"])
        #expect(note.summary == "Infra spending is too high.")
        #expect(note.enrichment == .done)
    }

    @Test("A note gets at most three tags, without repeats")
    func tagsAreCapped() async throws {
        let engine = try engine(filing(tags: ["#Infra", "infra", " ", "cost", "cloud", "team"]))
        try engine.capture(text: "We're overspending on infra")

        await engine.enrichPending()

        #expect(engine.notes.first?.tags == ["infra", "cost", "cloud"])
    }

    @Test("Existing tags are offered to the model and a near-duplicate reuses them")
    func reusesTags() async throws {
        let prompts = OSAllocatedUnfairLock(initialState: [String]())
        let engine = try engine(ScriptedModel(enrichment: { request in
            let isFirst = prompts.withLock { $0.append(request.prompt); return $0.count == 1 }
            return enrichmentJSON(tags: isFirst
                ? ["budget", "company offsite", "box"]
                : ["Budgets", "company-offsites", "boxes"])
        }))
        try engine.capture(text: "first")
        await engine.enrichPending()

        try engine.capture(text: "second")
        await engine.enrichPending()

        #expect(engine.notes.first?.tags == ["budget", "company offsite", "box"])
        #expect(engine.tags.sorted() == ["box", "budget", "company offsite"])
        let second = try #require(prompts.withLock { $0.last })
        #expect(second.contains("budget") && second.contains("company offsite"))
    }

    @Test("A tag too far down the list to be offered is still reused")
    func reusesUnofferedTags() async throws {
        let replies = OSAllocatedUnfairLock(initialState: [["alpha", "budget"], ["Budgets"]])
        let prompts = OSAllocatedUnfairLock(initialState: [String]())
        // A window of 32 words leaves room to offer only two tags.
        let engine = try engine(ScriptedModel(enrichment: { request in
            prompts.withLock { $0.append(request.prompt) }
            return enrichmentJSON(tags: replies.withLock { $0.removeFirst() })
        }), contextSize: 32)
        try engine.capture(text: "first")
        await engine.enrichPending()
        let first = try #require(engine.notes.first?.id)
        try engine.setTags(["alpha", "beta", "budget"], of: first)

        try engine.capture(text: "second")
        await engine.enrichPending()

        #expect(prompts.withLock { $0.last }?.contains("budget") == false)
        #expect(engine.notes.first?.tags == ["budget"])
    }

    @Test("Words that only look alike stay separate tags")
    func keepsDifferentTags() async throws {
        let replies = OSAllocatedUnfairLock(initialState: [["new", "car", "plan"], ["news", "care", "planet"]])
        let engine = try engine(ScriptedModel(enrichment: { _ in
            enrichmentJSON(tags: replies.withLock { $0.removeFirst() })
        }))
        try engine.capture(text: "first")
        await engine.enrichPending()
        try engine.capture(text: "second")
        await engine.enrichPending()

        #expect(engine.notes.first?.tags == ["news", "care", "planet"])
    }

    @Test("Edited and removed fields survive a later Enrichment")
    func editsWin() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = try engine(filing(), storage: .file(url))
        let id = try first.capture(text: "We're overspending on infra").id
        await first.enrichPending()
        try first.setTitle("My title", of: id)
        try first.setTags(["Money", "money "], of: id)
        try first.setSummary("", of: id)

        let reopened = try engine(
            filing(title: "Other", tags: ["other"], summary: "Other."), storage: .file(url))
        try reopened.retryEnrichment(of: id)
        await reopened.enrichPending()

        let note = try #require(reopened.notes.first)
        #expect(note.title == "My title")
        #expect(note.tags == ["Money"])
        #expect(note.summary == nil)
        #expect(note.isTitleEdited && note.areTagsEdited && note.isSummaryEdited)
        #expect(note.enrichment == .done)
    }

    @Test("An edit made while the model is working is not overwritten")
    func editDuringGeneration() async throws {
        let gate = Gate()
        let engine = try engine(ScriptedModel(enrichment: { _ in
            await gate.wait()
            return enrichmentJSON(title: "Generated", tags: ["generated"], summary: "Generated.")
        }))
        let id = try engine.capture(text: "We're overspending on infra").id
        await gate.reached()

        try engine.setTitle("Mine", of: id)
        gate.open()
        await engine.enrichPending()

        let note = try #require(engine.notes.first)
        #expect(note.title == "Mine")
        #expect(note.summary == "Generated.")
        #expect(note.tags == ["generated"])
    }

    @Test("Notes captured while AI was off are enriched when it turns on, even after a relaunch")
    func queuedNotesCatchUp() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let off = SwitchableAvailability(.appleIntelligenceOff)
        do {
            let engine = try engine(filing(), storage: .file(url), availability: off)
            try engine.capture(text: "first")
            await engine.enrichPending()
            #expect(engine.notes.map(\.enrichment) == [.pending])
        }
        let engine = try engine(filing(), storage: .file(url), availability: off)
        try engine.capture(text: "second")

        off.value = .available
        engine.refreshAvailability()
        await settle(engine)

        #expect(engine.notes.map(\.enrichment) == [.done, .done])
    }

    @Test("Opening the store enriches notes left pending")
    func pendingAtLaunch() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let engine = try engine(
                filing(), storage: .file(url), availability: SwitchableAvailability(.modelNotReady))
            try engine.capture(text: "first")
        }

        let engine = try engine(filing(), storage: .file(url))
        await settle(engine)

        #expect(engine.notes.map(\.enrichment) == [.done])
    }

    @Test("An error that may pass leaves the note pending, and the monitor retries it",
          arguments: [Failure.rateLimited, .timeout, .assetsGone, .unknown])
    func retriesLater(failure: Failure) async throws {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let engine = try engine(ScriptedModel(enrichment: { _ in
            if calls.withLock({ $0 += 1; return $0 }) == 1 { throw failure.error }
            return enrichmentJSON()
        }), retryDelay: .zero)
        try engine.capture(text: "first")
        await engine.enrichPending()
        #expect(engine.notes.map(\.enrichment) == [.pending])

        let monitor = Task { await engine.monitorAvailability(every: .milliseconds(5)) }
        defer { monitor.cancel() }
        await settle(engine)

        #expect(engine.notes.map(\.enrichment) == [.done])
    }

    @Test("Captures made while the model is busy wait out the delay instead of using up retries")
    func captureKeepsBackoff() async throws {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let engine = try engine(ScriptedModel(enrichment: { _ in
            calls.withLock { $0 += 1 }
            throw Failure.rateLimited.error
        }))
        try engine.capture(text: "first")
        await engine.enrichPending()

        for text in ["second", "third", "fourth"] {
            try engine.capture(text: text)
            try await Task.sleep(for: .milliseconds(50))
        }

        #expect(calls.withLock { $0 } == 1)
        #expect(engine.notes.allSatisfy { $0.enrichment == .pending })
    }

    @Test("Accents keep tags apart, and a hash sign inside a tag stays")
    func tagSpelling() async throws {
        let engine = try engine(ScriptedModel(enrichment: { request in
            enrichmentJSON(tags: request.prompt.contains("first") ? ["mưa", "to do"] : ["mua", "todo", "C#"])
        }))
        try engine.capture(text: "first")
        await engine.enrichPending()
        try engine.capture(text: "second")
        await engine.enrichPending()

        #expect(engine.notes.first?.tags == ["mua", "to do", "c#"])
    }

    @Test("A note that keeps meeting a busy model fails, so the next one gets its turn")
    func busyLimit() async throws {
        let engine = try engine(ScriptedModel(enrichment: { request in
            if request.prompt.contains("stuck") { throw Failure.rateLimited.error }
            return enrichmentJSON()
        }))
        try engine.capture(text: "stuck")
        try engine.capture(text: "fine")

        for _ in 1...3 {
            await engine.enrichPending()
        }

        #expect(engine.notes.map(\.enrichment) == [.done, .failed])
    }

    @Test("A note the model can't handle is marked failed, and can be retried",
          arguments: [Failure.guardrail, .refusal, .unsupportedLanguage])
    func fails(failure: Failure) async throws {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let engine = try engine(ScriptedModel(enrichment: { _ in
            if calls.withLock({ $0 += 1; return $0 }) == 1 { throw failure.error }
            return enrichmentJSON()
        }))
        let id = try engine.capture(text: "first").id
        await engine.enrichPending()
        #expect(engine.notes.map(\.enrichment) == [.failed])

        try engine.retryEnrichment(of: id)
        await engine.enrichPending()

        #expect(engine.notes.map(\.enrichment) == [.done])
    }

    @Test("An error that never passes ends as failed")
    func unknownErrorLimit() async throws {
        let engine = try engine(ScriptedModel(enrichment: { _ in throw Failure.unknown.error }))
        try engine.capture(text: "first")

        for _ in 1...3 {
            await engine.enrichPending()
        }

        #expect(engine.notes.map(\.enrichment) == [.failed])
    }

    @Test("A note longer than the context is summarized in parts that cover all of it")
    func longNote() async throws {
        let requests = OSAllocatedUnfairLock(initialState: [ScriptedModel.Request]())
        let engine = try engine(ScriptedModel(enrichment: { request in
            requests.withLock { $0.append(request) }
            return request.isStructured ? enrichmentJSON(summary: "All of it.") : "A part."
        }), contextSize: 400)
        let words = (0..<600).map { "word\($0)" }
        let text = stride(from: 0, to: words.count, by: 40)
            .map { words[$0..<$0 + 40].joined(separator: " ") + "." }
            .joined(separator: "\n\n")
        try engine.capture(text: text)

        await engine.enrichPending()

        #expect(engine.notes.first?.summary == "All of it.")
        let parts = requests.withLock { $0.filter { !$0.isStructured } }
        #expect(parts.count > 1)
        // Every word of the note reached the model, none cut off.
        let sent = Set(parts.flatMap { $0.prompt.split { $0.isWhitespace || $0 == "." }.map(String.init) })
        #expect(sent.isSuperset(of: words))
    }

    @Test("A long note without spaces is still split and enriched")
    func longNoteWithoutSpaces() async throws {
        let parts = OSAllocatedUnfairLock(initialState: [String]())
        let engine = try CairnEngine(
            storage: .inMemory,
            model: ScriptedModel(enrichment: { request in
                if request.isStructured { return enrichmentJSON() }
                parts.withLock { $0.append(String(request.prompt.dropFirst("Summarize this part:\n\n".count))) }
                return "。"
            }),
            availability: { .available },
            contextBudget: ContextBudget(contextSize: 1000) { $0.count }
        )
        let text = String(repeating: "会議の予算", count: 100)
        try engine.capture(text: text)

        await engine.enrichPending()

        #expect(engine.notes.first?.enrichment == .done)
        #expect(parts.withLock { $0.joined() } == text)
    }

    @Test("A context overflow retries with smaller parts instead of failing")
    func overflowRetries() async throws {
        let requests = OSAllocatedUnfairLock(initialState: [ScriptedModel.Request]())
        let engine = try engine(ScriptedModel(enrichment: { request in
            requests.withLock { $0.append(request) }
            // Smaller than the budget believes: the whole note overflows.
            if request.prompt.split(whereSeparator: \.isWhitespace).count > 120 {
                throw Failure.contextOverflow.error
            }
            return request.isStructured ? enrichmentJSON() : "A part."
        }), contextSize: 1000)
        try engine.capture(text: String(repeating: "word ", count: 300))

        await engine.enrichPending()

        #expect(engine.notes.first?.enrichment == .done)
        #expect(requests.withLock { $0.contains { !$0.isStructured } })
    }

    @Test("A note that can never fit ends as failed, with no partial summary")
    func overflowGivesUp() async throws {
        let engine = try engine(
            ScriptedModel(enrichment: { _ in throw Failure.contextOverflow.error }), contextSize: 1000)
        try engine.capture(text: String(repeating: "word ", count: 300))

        await engine.enrichPending()

        #expect(engine.notes.first?.enrichment == .failed)
        #expect(engine.notes.first?.summary == nil)
    }

    @Test("Part summaries that never get shorter end as failed")
    func reductionIsBounded() async throws {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let engine = try engine(ScriptedModel(enrichment: { request in
            calls.withLock { $0 += 1 }
            return request.isStructured ? enrichmentJSON() : String(repeating: "long ", count: 200)
        }), contextSize: 200)
        try engine.capture(text: String(repeating: "word ", count: 150))

        await engine.enrichPending()

        #expect(engine.notes.first?.enrichment == .failed)
        #expect(engine.notes.first?.summary == nil)
        // One round of parts, not four: it gave up when the text didn't shrink.
        #expect(calls.withLock { $0 } < 20)
    }

    @Test("Notes can be filtered by tag")
    func filterByTag() async throws {
        let engine = try engine(ScriptedModel(enrichment: { request in
            enrichmentJSON(tags: request.prompt.contains("infra") ? ["budget"] : ["home"])
        }))
        try engine.capture(text: "infra costs")
        try engine.capture(text: "buy milk")
        try engine.capture(text: "infra review")
        await engine.enrichPending()

        #expect(engine.notes(tagged: "budget").map(\.text) == ["infra review", "infra costs"])
        #expect(engine.tags == ["budget", "home"])
    }

    /// Waits for a run the engine started by itself, without starting one.
    private func settle(_ engine: CairnEngine) async {
        while engine.notes.contains(where: { $0.enrichment == .pending }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

/// Holds the fake model mid-request until a test lets it go.
final class Gate: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (isReached: false, isOpen: false))

    func wait() async {
        state.withLock { $0.isReached = true }
        while !state.withLock({ $0.isOpen }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func reached() async {
        while !state.withLock({ $0.isReached }) {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func open() {
        state.withLock { $0.isOpen = true }
    }
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "CairnTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
