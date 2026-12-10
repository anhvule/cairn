import FoundationModels
import Testing
import FakeModelSpike

struct ScriptedModelTests {
    // The session lags a couple of fragments behind the executor (seen on the iOS 27.2
    // simulator), so only the last fragment is held. If the session buffered the whole
    // reply, no snapshot would open the gate and the time limit would fail the test.
    @Test(.timeLimit(.minutes(1)))
    func streamsTextBeforeTheReplyIsComplete() async throws {
        let fragments = ["The ", "infra ", "budget ", "is ", "over."]
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let model = ScriptedModel(.text(fragments), beforeFragment: { index in
            guard index == fragments.count - 1 else { return }
            for await _ in gate { break }
        })
        var snapshots: [String] = []

        try await summarize("note", using: model) { text in
            snapshots.append(text)
            open.yield()
        }

        let first = try #require(snapshots.first)
        #expect("The infra budget is ".hasPrefix(first))
        #expect(snapshots.last == "The infra budget is over.")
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
