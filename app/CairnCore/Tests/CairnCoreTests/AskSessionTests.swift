import CairnCore
import Foundation
import Testing

/// What VoiceOver is told while an answer streams in.
@MainActor
@Suite("Ask announcements")
struct AskSessionTests {
    private final class Spoken {
        var lines: [String] = []
    }

    private func engine(_ model: ScriptedModel) throws -> CairnEngine {
        let engine = try CairnEngine(
            storage: .inMemory, model: model, availability: { .available },
            contextBudget: .words(4096), embedder: { nil })
        try engine.capture(text: "Hiring plan: two engineers in spring")
        return engine
    }

    /// Asks, and returns every partial answer the screen showed.
    private func ask(_ session: AskSession, _ engine: CairnEngine) async throws -> [String] {
        session.question = "What is the hiring plan?"
        session.ask(engine)
        var shown: [String] = []
        while session.isAnswering {
            if let text = session.answer?.text, text != shown.last { shown.append(text) }
            try await Task.sleep(for: .milliseconds(2))
        }
        return shown
    }

    @Test("A streamed answer is announced once, whole, at the end", .timeLimit(.minutes(1)))
    func announcedOnce() async throws {
        let words = (1...40).map { "word\($0) " }
        let model = ScriptedModel(.text(words), beforeFragment: {
            try? await Task.sleep(for: .milliseconds(20))
        })
        let spoken = Spoken()
        let session = AskSession { spoken.lines.append($0) }

        let shown = try await ask(session, engine(model))

        // The answer did arrive in pieces, so there was something to over-announce.
        #expect(shown.count > 1)
        #expect(spoken.lines == ["Answer ready. \(words.joined())"])
    }

    @Test("Note ids in an answer are not read out")
    func noteIDsAreNotSpoken() async throws {
        let id = UUID().uuidString
        let spoken = Spoken()
        let session = AskSession { spoken.lines.append($0) }

        _ = try await ask(session, engine(ScriptedModel(.text(["Two engineers [note-id: \(id)]."]))))

        #expect(spoken.lines == ["Answer ready. Two engineers."])
    }

    @Test("A failed answer is announced once, as the message on screen")
    func failureIsAnnounced() async throws {
        let spoken = Spoken()
        let session = AskSession { spoken.lines.append($0) }

        _ = try await ask(session, engine(ScriptedModel(.failure(CocoaError(.featureUnsupported)))))

        #expect(session.failure != nil)
        #expect(spoken.lines == [session.failure])
    }

    @Test("Closing Ask mid-answer announces nothing")
    func resetIsSilent() async throws {
        let model = ScriptedModel(.text(["One ", "two"]), beforeFragment: {
            try? await Task.sleep(for: .milliseconds(50))
        })
        let spoken = Spoken()
        let session = AskSession { spoken.lines.append($0) }
        session.question = "What is the hiring plan?"
        session.ask(try engine(model))
        session.reset()

        try await Task.sleep(for: .milliseconds(300))

        #expect(spoken.lines.isEmpty)
    }
}
