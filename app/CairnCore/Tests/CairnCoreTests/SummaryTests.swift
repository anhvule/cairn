import CairnCore
import Foundation
import FoundationModels
import Testing
import os

/// Streamed summaries, exercised through CairnCore's public API with the scripted fake.
@MainActor
@Suite("Summary")
struct SummaryTests {
    private func engine(_ model: ScriptedModel) throws -> (CairnEngine, Note) {
        let engine = try CairnEngine(
            storage: .inMemory, model: model, availability: { .available },
            contextBudget: .words(4096))
        return (engine, try engine.capture(text: "We're overspending on infra"))
    }

    // Snapshots lag the model and sometimes none arrives until more text does
    // (decision 0004), so the fake paces a long reply and never waits for one.
    @Test("The summary arrives in parts before it is complete", .timeLimit(.minutes(1)))
    func streams() async throws {
        let fragments = Array(repeating: "word ", count: 500)
        let full = fragments.joined()
        let seen = OSAllocatedUnfairLock(initialState: false)
        let (engine, note) = try engine(ScriptedModel(.text(fragments), beforeFragment: {
            if !seen.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(10)) }
        }))
        var snapshots: [String] = []

        for try await soFar in engine.summary(of: note) {
            snapshots.append(soFar)
            seen.withLock { $0 = true }
        }

        let first = try #require(snapshots.first)
        #expect(first.count < full.count)
        #expect(snapshots.allSatisfy { full.hasPrefix($0) })
        #expect(snapshots.last == full)
    }

    @Test("Model errors reach the caller as a SummaryError", arguments: [
        (Failure.rateLimited, SummaryError.busy),
        (.timeout, .busy),
        (.concurrentRequests, .busy),
        (.contextOverflow, .tooLong),
        (.guardrail, .refused),
        (.refusal, .refused),
        (.unsupportedLanguage, .unsupportedLanguage),
        (.assetsGone, .unavailable(.modelNotReady)),
        (.unknown, .failed),
    ])
    func mapsErrors(failure: Failure, expected: SummaryError) async throws {
        let (engine, note) = try engine(ScriptedModel(.failure(failure.error)))

        await #expect(throws: expected) {
            for try await _ in engine.summary(of: note) {}
        }
        #expect(engine.notes.map(\.id) == [note.id])
    }

    @Test("An empty reply is a failure, not an empty summary")
    func emptyReply() async throws {
        let (engine, note) = try engine(ScriptedModel(.text([])))

        await #expect(throws: SummaryError.failed) {
            for try await _ in engine.summary(of: note) {}
        }
    }

    // A finite script, so a cancel that never reaches the model fails instead of hanging.
    @Test("Cancelling the reader stops the model", .timeLimit(.minutes(1)))
    func cancelStopsGeneration() async throws {
        let sent = OSAllocatedUnfairLock(initialState: 0)
        let fragments = Array(repeating: "word ", count: 300)
        let (engine, note) = try engine(ScriptedModel(.text(fragments), beforeFragment: {
            sent.withLock { $0 += 1 }
            try? await Task.sleep(for: .milliseconds(10))
        }))
        let reader = Task {
            for try await _ in engine.summary(of: note) {}
        }
        while sent.withLock({ $0 }) < 3 {
            try await Task.sleep(for: .milliseconds(5))
        }

        reader.cancel()
        try await reader.value
        // Long enough for an uncancelled script to send many more fragments.
        try await Task.sleep(for: .milliseconds(200))
        let afterCancel = sent.withLock { $0 }
        try await Task.sleep(for: .milliseconds(200))

        #expect(sent.withLock { $0 } == afterCancel)
        #expect(afterCancel < fragments.count)
    }
}

enum Failure: Sendable {
    case rateLimited, timeout, concurrentRequests, contextOverflow, guardrail, refusal, unsupportedLanguage, assetsGone, unknown

    var error: any Error {
        switch self {
        case .rateLimited:
            LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "scripted"))
        case .timeout:
            LanguageModelError.timeout(.init(debugDescription: "scripted"))
        case .concurrentRequests:
            LanguageModelSession.Error.concurrentRequests
        case .contextOverflow:
            LanguageModelError.contextSizeExceeded(
                .init(contextSize: 4096, tokenCount: 5000, debugDescription: "scripted"))
        case .guardrail:
            LanguageModelError.guardrailViolation(.init(debugDescription: "scripted"))
        case .refusal:
            LanguageModelError.refusal(
                .init(explanation: "scripted", debugDescription: "scripted"))
        case .unsupportedLanguage:
            LanguageModelError.unsupportedLanguageOrLocale(
                .init(languageCode: "tlh", debugDescription: "scripted"))
        case .assetsGone:
            SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "scripted"))
        case .unknown:
            URLError(.unknown)
        }
    }
}
