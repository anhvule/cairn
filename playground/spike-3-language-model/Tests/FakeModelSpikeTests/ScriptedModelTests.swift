import FoundationModels
import Testing
import os
import FakeModelSpike

struct ScriptedModelTests {
    // The session lags behind the executor, and sometimes delivers nothing until more
    // fragments arrive, so the fake must not stop and wait. Instead it paces a long reply
    // until the first snapshot lands. If the session buffered the whole reply, that
    // snapshot would be the full text.
    @Test func streamsTextBeforeTheReplyIsComplete() async throws {
        let fragments = Array(repeating: "word ", count: 500)
        let full = fragments.joined()
        let seen = OSAllocatedUnfairLock(initialState: false)
        let model = ScriptedModel(.text(fragments), beforeFragment: { _ in
            if !seen.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(10)) }
        })
        var snapshots: [String] = []

        try await summarize("note", using: model) { text in
            snapshots.append(text)
            seen.withLock { $0 = true }
        }

        let first = try #require(snapshots.first)
        #expect(first.count < full.count)
        #expect(full.hasPrefix(first))
        #expect(snapshots.last == full)
    }

    @Test func returnsAGenerableResult() async throws {
        let model = ScriptedModel(.json(#"{"title": "Infra budget", "tags": ["budget", "infra"]}"#))

        let labels = try await label("We're overspending on infra", using: model)

        #expect(labels.title == "Infra budget")
        #expect(labels.tags == ["budget", "infra"])
    }

    @Test func throwsContextOverflow() async {
        let overflow = LanguageModelError.contextSizeExceeded(
            .init(contextSize: 4096, tokenCount: 5000, debugDescription: "scripted"))

        await #expect {
            try await label("note", using: ScriptedModel(.failure(overflow)))
        } throws: { error in
            guard case LanguageModelError.contextSizeExceeded(let info) = error else { return false }
            return info.tokenCount == 5000
        }
    }

    @Test func throwsGuardrailViolationWhileStreaming() async {
        let violation = LanguageModelError.guardrailViolation(.init(debugDescription: "scripted"))

        await #expect {
            try await summarize("note", using: ScriptedModel(.failure(violation))) { _ in }
        } throws: { error in
            guard case LanguageModelError.guardrailViolation = error else { return false }
            return true
        }
    }
}
