import CairnCore
import Foundation
import FoundationModels
import Testing

/// Ask v1, exercised through CairnCore's public API with the scripted fake.
@MainActor
@Suite("Ask")
struct AskTests {
    /// Weeks start on Monday, in UTC, so the dates below mean the same everywhere.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func day(_ text: String) -> Date {
        try! Date("\(text)T12:00:00Z", strategy: .iso8601)
    }

    private final class Clock {
        var now = Date.distantPast
    }

    private func engine(
        _ model: ScriptedModel,
        notes: [(String, String, [String])] = [
            ("2026-11-20", "Old thoughts on the budget", ["money"]),
            ("2026-12-02", "Interview Sam for the iOS hiring role", ["hiring"]),
            ("2026-12-08", "Hiring plan: two engineers in spring", []),
            ("2026-12-10", "Buy oat milk", ["groceries"]),
        ],
        context: Int = 4096,
        availability: ModelAvailability = .available,
        budget: ContextBudget? = nil
    ) throws -> CairnEngine {
        let clock = Clock()
        let engine = try CairnEngine(
            storage: .inMemory, now: { clock.now }, calendar: Self.calendar, model: model,
            availability: { clock.now == Self.day("2026-12-11") ? availability : .unavailable },
            contextBudget: budget ?? .words(context),
            embedder: { nil })
        for (date, text, tags) in notes {
            clock.now = Self.day(date)
            let note = try engine.capture(text: text)
            try engine.setTags(tags, of: note.id)
        }
        clock.now = Self.day("2026-12-11")
        return engine
    }

    private func answers(_ engine: CairnEngine, _ question: String = "What did I note?") async throws -> [Answer] {
        let conversation = AskConversationBox()
        var answers: [Answer] = []
        for try await answer in engine.ask(question, conversation: conversation) {
            answers.append(answer)
        }
        return answers
    }

    private func texts(_ answer: Answer) -> [String] {
        answer.notes.map(\.text)
    }

    @Test("Retrieved notes reach the answer with citations")
    func resultsReachTheAnswer() async throws {
        let engine = try engine(ScriptedModel(.text(["You noted oat milk groceries."])))

        let answer = try #require(try await answers(engine, "oat milk groceries").last)

        #expect(answer.text.contains("oat milk"))
        #expect(texts(answer) == ["Buy oat milk"])
        #expect(answer.citations.count == 1)
        #expect(answer.omittedCount == 0)
    }

    @Test("Questions find notes by subject and date", arguments: [
        ("hiring engineers", ["Hiring plan: two engineers in spring"]),
        ("budget money", ["Old thoughts on the budget"]),
        ("oat milk", ["Buy oat milk"]),
    ])
    func retrieval(question: String, expected: [String]) async throws {
        let engine = try engine(ScriptedModel(.text(["From your notes."])))

        let answer = try #require(try await answers(engine, question).last)

        #expect(!expected.isEmpty)
        for want in expected {
            #expect(texts(answer).contains(want))
        }
    }

    @Test("A period in the question filters by capture date")
    func periodFilter() async throws {
        let engine = try engine(ScriptedModel(.text(["This week only."])))
        let answer = try #require(try await answers(engine, "hiring this week").last)
        #expect(texts(answer) == ["Hiring plan: two engineers in spring"])
    }

    @Test("When no notes match, the answer says they don't contain it", arguments: [
        "holiday travel plans",
        "notes about rockets today",
    ])
    func nothingMatches(question: String) async throws {
        let engine = try engine(ScriptedModel(.text(["Should not appear."])))

        let all = try await answers(engine, question)

        #expect(all.map(\.text) == [Answer.notInYourNotes])
        #expect(all.first?.citations.isEmpty == true)
    }

    @Test("Notes that don't fit are counted, newest kept")
    func trims() async throws {
        let notes = (1...9).map { ("2026-12-0\($0)", "Note number \($0) " + String(repeating: "word ", count: 20), [String]()) }
        let engine = try engine(ScriptedModel(.text(["Listed notes."])), notes: notes, context: 300)

        let answer = try #require(try await answers(engine, "note number word").last)

        #expect(!answer.notes.isEmpty)
        #expect(answer.notes.count < 9)
        #expect(answer.notes.count + answer.omittedCount <= 9)
        #expect(answer.omittedCount > 0)
        #expect(answer.notes.first?.text.hasPrefix("Note number 9") == true)
    }

    @Test("A very long note is cut to fit and still read")
    func longNote() async throws {
        let long = "Hiring " + String(repeating: "word ", count: 2000)
        let engine = try engine(
            ScriptedModel(.text(["Hiring noted."])), notes: [("2026-12-10", long, [])], context: 300)

        let answer = try #require(try await answers(engine, "hiring word").last)

        #expect(answer.notes.count == 1)
        #expect(answer.citations.first?.passage.contains("…") == true || answer.citations.first!.passage.count < long.count)
    }

    @Test("A refusal becomes a friendly message", arguments: [Failure.guardrail, .refusal])
    func refusal(failure: Failure) async throws {
        let engine = try engine(ScriptedModel(.failure(failure.error)))

        await #expect(throws: SummaryError.refused) {
            _ = try await answers(engine, "budget")
        }
        #expect(SummaryError.refused.askMessage.contains("declined to answer"))
    }

    @Test("A tag that ends in # is found")
    func sharpTag() async throws {
        let engine = try engine(
            ScriptedModel(.text(["C# notes."])),
            notes: [("2026-12-09", "Records and pattern matching", ["c#"]), ("2026-12-10", "Vitamin C", [])])

        let answer = try #require(try await answers(engine, "Records pattern matching c#").last)

        #expect(texts(answer) == ["Records and pattern matching"])
    }

    @Test("A symbol subject matches whole words only")
    func symbolWords() async throws {
        let engine = try engine(
            ScriptedModel(.text(["C# noted."])),
            notes: [("2026-12-09", "Learning C#.", [])])

        let answer = try #require(try await answers(engine, "Learning C#").last)

        #expect(texts(answer) == ["Learning C#."])
    }

    @Test("A hashtag in an unenriched note is still found")
    func hashtagMention() async throws {
        let engine = try engine(
            ScriptedModel(.text(["Hiring noted."])),
            notes: [("2026-12-09", "Interview for #hiring in Room #4", [])])

        let answer = try #require(try await answers(engine, "hiring interview room").last)

        #expect(texts(answer) == ["Interview for #hiring in Room #4"])
    }

    @Test("A long note that doesn't fit doesn't hide a shorter, older one")
    func skipsOnlyWhatDoesNotFit() async throws {
        let long = "Big " + String(repeating: "word ", count: 25)
        let engine = try engine(
            ScriptedModel(.text(["Several notes."])),
            notes: [("2026-12-07", "Tiny", []), ("2026-12-08", long, []),
                    ("2026-12-09", long, []), ("2026-12-10", long, [])],
            context: 270)

        let answer = try #require(try await answers(engine, "Tiny Big word notes").last)

        #expect(answer.notes.contains { $0.text == "Tiny" } || answer.citations.contains { $0.passage == "Tiny" })
        #expect(answer.omittedCount >= 0)
    }

    @Test("Follow-up questions keep earlier turns until they are trimmed")
    func followUp() async throws {
        let engine = try engine(ScriptedModel(.sequentialText(["First answer.", "Second answer."])))
        await engine.indexPending()
        let conversation = AskConversationBox()
        _ = try await collect(engine.ask("hiring", conversation: conversation))
        let followUps = try await collect(engine.ask("oat milk", conversation: conversation))
        #expect(followUps.last?.text == "Second answer.")
        #expect(conversation.value.turns.count == 2)
    }

    @Test("Context overflow retries once with a trimmed conversation")
    func overflowRetry() async throws {
        let engine = try engine(ScriptedModel(.overflowThenText("After retry.")))
        await engine.indexPending()
        let conversation = AskConversationBox()
        for _ in 0..<4 {
            conversation.value.append(AskConversation.Turn(
                question: "Prior " + String(repeating: "word ", count: 80),
                answer: "Prior answer " + String(repeating: "word ", count: 80),
                citations: []))
        }
        let answer = try #require(try await collect(engine.ask("budget", conversation: conversation)).last)
        #expect(answer.text == "After retry.")
    }

    @Test("Asking with AI off says why")
    func unavailable() async throws {
        let engine = try engine(ScriptedModel(.text(["Nope."])), availability: .appleIntelligenceOff)

        await #expect(throws: SummaryError.unavailable(.appleIntelligenceOff)) {
            _ = try await answers(engine)
        }
    }

    @Test("OCRTool reads a photo note's image when the stored text is wrong")
    func ocrReadsImage() async throws {
        let clock = Clock()
        let secret = "Infrastructure spend must drop"
        let engine = try CairnEngine(
            storage: .inMemory,
            now: { clock.now },
            calendar: Self.calendar,
            model: ScriptedModel(.ocrThenText(
                ocr: #"{"noteTitle": "Budget scan"}"#,
                answer: "The image says infrastructure spend must drop."
            )),
            availability: { .available },
            contextBudget: .words(4096),
            embedder: { nil },
            recognize: { _ in secret }
        )
        clock.now = Self.day("2026-12-10")
        let image = FileManager.default.temporaryDirectory
            .appending(path: "ask-photo-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: image)
        let note = try engine.capture(image: image)
        try engine.setTitle("Budget scan", of: note.id)
        try engine.setTags(["budget"], of: note.id)
        try engine.setText("budget photo placeholder", of: note.id)
        clock.now = Self.day("2026-12-11")

        let answer = try #require(try await answers(
            engine, "What does the budget photo say?").last)

        #expect(answer.text.lowercased().contains("infrastructure"))
        #expect(answer.notes.map(\.name).contains("Budget scan"))
    }

    @Test("The Spotlight experiment answers through the same model")
    func spotlightBackend() async throws {
        let engine = try engine(ScriptedModel(.guess("From Spotlight.")))
        engine.askRetrievalBackend = .spotlightTool

        #expect(try await answers(engine).last?.text == "From Spotlight.")
    }

    private func collect(_ stream: AsyncThrowingStream<Answer, any Error>) async throws -> [Answer] {
        var answers: [Answer] = []
        for try await answer in stream { answers.append(answer) }
        return answers
    }
}
