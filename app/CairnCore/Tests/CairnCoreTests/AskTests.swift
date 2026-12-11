import CairnCore
import Foundation
import FoundationModels
import Testing

/// Ask, exercised through CairnCore's public API with the scripted fake.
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

    /// Notes captured on given days, asked about on Friday 2026-12-11.
    private func engine(
        _ model: ScriptedModel,
        notes: [(String, String, [String])] = [
            ("2026-11-20", "Old thoughts on the budget", ["money"]),
            ("2026-12-02", "Interview Sam for the iOS role", ["hiring"]),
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
            // Off while capturing, so Enrichment leaves the notes as written.
            availability: { clock.now == Self.day("2026-12-11") ? availability : .unavailable },
            contextBudget: budget ?? .words(context))
        for (date, text, tags) in notes {
            clock.now = Self.day(date)
            let note = try engine.capture(text: text)
            try engine.setTags(tags, of: note.id)
        }
        clock.now = Self.day("2026-12-11")
        return engine
    }

    private func answers(_ engine: CairnEngine) async throws -> [Answer] {
        var answers: [Answer] = []
        for try await answer in engine.ask("What did I note?") {
            answers.append(answer)
        }
        return answers
    }

    private func texts(_ answer: Answer) -> [String] {
        answer.notes.map(\.text)
    }

    @Test("A tool call's results reach the answer, which carries the notes read")
    func resultsReachTheAnswer() async throws {
        let engine = try engine(ScriptedModel(.lookUp(#"{"tag": "groceries"}"#)))

        let answer = try #require(try await answers(engine).last)

        #expect(answer.text.contains("Buy oat milk"))
        #expect(!answer.text.contains("Interview Sam"))
        #expect(texts(answer) == ["Buy oat milk"])
        #expect(answer.omittedCount == 0)
    }

    @Test("Notes are looked up by tag, subject and date", arguments: [
        (#"{"tag": "hiring"}"#, ["Hiring plan: two engineers in spring", "Interview Sam for the iOS role"]),
        (#"{"tag": "Budgets"}"#, ["Old thoughts on the budget"]),
        (#"{"tag": "hiring", "period": "thisWeek"}"#, ["Hiring plan: two engineers in spring"]),
        (#"{"period": "lastWeek"}"#, ["Interview Sam for the iOS role"]),
        (#"{"period": "lastMonth"}"#, ["Old thoughts on the budget"]),
        (#"{"period": "yesterday"}"#, ["Buy oat milk"]),
        (#"{"from": "2026-12-02", "to": "2026-12-08"}"#, ["Hiring plan: two engineers in spring", "Interview Sam for the iOS role"]),
        (#"{"from": "2026-12-08", "to": "2026-12-02"}"#, ["Hiring plan: two engineers in spring", "Interview Sam for the iOS role"]),
        (#"{"to": "2026-11-30"}"#, ["Old thoughts on the budget"]),
        (#"{"tag": "any", "from": "2026-12-09"}"#, ["Buy oat milk"]),
    ])
    func looksUp(arguments: String, expected: [String]) async throws {
        let engine = try engine(ScriptedModel(.lookUp(arguments)))

        let answer = try #require(try await answers(engine).last)

        #expect(texts(answer) == expected)
    }

    @Test("When no notes match, the answer says so instead of the model's words", arguments: [
        #"{"tag": "holiday"}"#,
        #"{"period": "today"}"#,
    ])
    func nothingMatches(arguments: String) async throws {
        let engine = try engine(ScriptedModel(.lookUp(arguments)))

        let all = try await answers(engine)

        #expect(all.map(\.text) == [Answer.nothingMatched])
        #expect(all.first?.notes.isEmpty == true)
    }

    @Test("A model that answers without looking is not passed on")
    func guessIsDropped() async throws {
        let engine = try engine(ScriptedModel(.guess("You decided to hire ten people.")))

        let all = try await answers(engine)

        #expect(all.map(\.text) == [Answer.nothingRead])
    }

    @Test("A badly written date is answered by the tool, not thrown")
    func badDate() async throws {
        let engine = try engine(ScriptedModel(.lookUp(#"{"from": "last Tuesday"}"#)))

        let all = try await answers(engine)

        #expect(all.map(\.text) == [Answer.nothingRead])
    }

    @Test("Notes that don't fit are counted, newest kept")
    func trims() async throws {
        let notes = (1...9).map { ("2026-12-0\($0)", "Note number \($0) " + String(repeating: "word ", count: 20), [String]()) }
        let engine = try engine(ScriptedModel(.lookUp("{}")), notes: notes, context: 300)

        let answer = try #require(try await answers(engine).last)

        #expect(!answer.notes.isEmpty)
        #expect(answer.notes.count < 9)
        #expect(answer.notes.count + answer.omittedCount == 9)
        #expect(answer.notes.first?.text.hasPrefix("Note number 9") == true)
    }

    @Test("A very long note is cut to fit and still read")
    func longNote() async throws {
        let long = "Hiring " + String(repeating: "word ", count: 2000)
        let engine = try engine(
            ScriptedModel(.lookUp("{}")), notes: [("2026-12-10", long, [])], context: 300)

        let answer = try #require(try await answers(engine).last)

        #expect(answer.notes.count == 1)
        #expect(answer.text.contains("…"))
        #expect(answer.text.count < long.count / 2)
    }

    @Test("A refusal becomes a friendly message", arguments: [Failure.guardrail, .refusal])
    func refusal(failure: Failure) async throws {
        let engine = try engine(ScriptedModel(.failure(failure.error)))

        await #expect(throws: SummaryError.refused) {
            _ = try await answers(engine)
        }
        #expect(SummaryError.refused.askMessage.contains("declined to answer"))
    }

    @Test("Lookups that run together list each note once")
    func together() async throws {
        // Slow counting, so the two lookups overlap.
        let slow = ContextBudget(contextSize: 4096) { text in
            try await Task.sleep(for: .milliseconds(20))
            return text.split(whereSeparator: \.isWhitespace).count
        }
        let engine = try engine(
            ScriptedModel(.lookUpTogether(["{}", #"{"period": "thisWeek"}"#])), budget: slow)

        let answer = try #require(try await answers(engine).last)

        #expect(answer.notes.count == 4)
        #expect(Set(answer.notes.map(\.id)).count == 4)
        #expect(answer.omittedCount == 0)
    }

    @Test("A tag that ends in # is looked up whole")
    func sharpTag() async throws {
        let engine = try engine(
            ScriptedModel(.lookUp(##"{"tag": "#C#"}"##)),
            notes: [("2026-12-09", "Records and pattern matching", ["c#"]), ("2026-12-10", "Vitamin C", [])])

        let answer = try #require(try await answers(engine).last)

        #expect(texts(answer) == ["Records and pattern matching"])
    }

    @Test("A symbol subject matches whole words only")
    func symbolWords() async throws {
        let engine = try engine(
            ScriptedModel(.lookUp(##"{"tag": "C#"}"##)),
            notes: [("2026-12-09", "Learning C#.", []), ("2026-12-10", "Invoice doc#42 for C++", [])])

        let answer = try #require(try await answers(engine).last)

        #expect(texts(answer) == ["Learning C#."])
    }

    @Test("A hashtag in an unenriched note is still a mention")
    func hashtagMention() async throws {
        let engine = try engine(
            ScriptedModel(.lookUp(#"{"tag": "hiring"}"#)),
            notes: [("2026-12-09", "Interview for #hiring in Room #4", [])])

        let answer = try #require(try await answers(engine).last)

        #expect(texts(answer) == ["Interview for #hiring in Room #4"])
    }

    @Test("A long note that doesn't fit doesn't hide a shorter, older one")
    func skipsOnlyWhatDoesNotFit() async throws {
        let long = "Big " + String(repeating: "word ", count: 25)
        let engine = try engine(
            ScriptedModel(.lookUp("{}")),
            notes: [("2026-12-07", "Tiny", []), ("2026-12-08", long, []),
                    ("2026-12-09", long, []), ("2026-12-10", long, [])],
            context: 270)

        let answer = try #require(try await answers(engine).last)

        #expect(answer.notes.last?.text == "Tiny")
        #expect(answer.omittedCount > 0)
    }

    @Test("An error inside the tool is reported as what caused it")
    func toolError() async throws {
        // Counting fails only for a note being handed over.
        let failing = ContextBudget(contextSize: 4096) { text in
            if text.hasPrefix("Note titled") {
                throw LanguageModelError.guardrailViolation(.init(debugDescription: "scripted"))
            }
            return 1
        }
        let engine = try engine(ScriptedModel(.lookUp("{}")), budget: failing)

        await #expect(throws: SummaryError.refused) {
            _ = try await answers(engine)
        }
    }

    @Test("Asking with AI off says why")
    func unavailable() async throws {
        let engine = try engine(ScriptedModel(.lookUp("{}")), availability: .appleIntelligenceOff)

        await #expect(throws: SummaryError.unavailable(.appleIntelligenceOff)) {
            _ = try await answers(engine)
        }
    }
}
