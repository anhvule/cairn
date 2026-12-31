import Foundation

/// Packs retrieved passages into the model's window before Ask runs.
enum AskRetrieval {
    struct Pack: Sendable {
        let context: String
        let citations: [AskCitation]
        let omittedCount: Int
    }

    static func pack(
        question: String,
        notes: [Note],
        now: Date,
        calendar: Calendar,
        budget: ContextBudget,
        search: @Sendable (String) async throws -> [SearchResult]
    ) async throws -> Pack {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let answerReserve = budget.contextSize / 4
        let allowance = budget.contextSize - answerReserve

        var hits = try await search(trimmed)
        if hits.isEmpty, !trimmed.isEmpty {
            hits = KeywordSearch.rank(notes: notes, query: trimmed, limit: 40)
        }
        if let period = AskQuestionHints.period(in: trimmed) {
            let range = DateRange(calendar: calendar, now: now).range(of: period)
            hits = hits.filter { range.contains($0.note.createdAt) }
        }
        if hits.isEmpty, AskQuestionHints.isBroadListing(trimmed) {
            hits = fallbackNotes(notes: notes, calendar: calendar, now: now, question: trimmed)
        }

        let dates = DateRange(calendar: calendar, now: now)
        var blocks: [String] = []
        var citations: [AskCitation] = []
        var used = 0
        var omitted = 0
        for hit in hits {
            guard !isDuplicate(hit, in: citations) else { continue }
            let written = dates.written(hit.note.createdAt)
            let tags = hit.note.tags.isEmpty ? "" : "\nTags: \(hit.note.tags.joined(separator: ", "))"
            let block = """
                [note-id: \(hit.note.id.uuidString)]
                Note titled "\(hit.note.name)"
                Written: \(written)\(tags)
                \(hit.passage)
                """
            let tokens = try await budget.tokenCount(block)
            guard citations.isEmpty || used + tokens <= allowance else {
                omitted += 1
                continue
            }
            used += tokens
            citations.append(AskCitation(noteID: hit.note.id, passage: hit.passage))
            blocks.append(block)
        }
        return Pack(
            context: blocks.joined(separator: "\n\n"),
            citations: citations,
            omittedCount: omitted
        )
    }

    private static func isDuplicate(_ hit: SearchResult, in citations: [AskCitation]) -> Bool {
        citations.contains { $0.noteID == hit.note.id && $0.passage == hit.passage }
    }

    /// Newest notes that fit when search finds nothing.
    private static func fallbackNotes(
        notes: [Note],
        calendar: Calendar,
        now: Date,
        question: String
    ) -> [SearchResult] {
        var candidates = notes.filter { !$0.text.isEmpty }
        if let period = AskQuestionHints.period(in: question) {
            let range = DateRange(calendar: calendar, now: now).range(of: period)
            candidates = candidates.filter { range.contains($0.createdAt) }
        }
        return candidates.prefix(20).map { note in
            let passage = String(note.text.prefix(400))
            return SearchResult(note: note, passage: passage, score: 0, isKeyword: true)
        }
    }
}

enum AskQuestionHints {
    static func isBroadListing(_ question: String) -> Bool {
        let lower = question.lowercased()
        return lower.contains("what did i note") || lower.contains("what have i note")
            || lower.contains("list my notes") || lower == "my notes"
    }

    static func period(in question: String) -> NoteLookupTool.Period? {
        let lower = question.lowercased()
        if lower.contains("yesterday") { return .yesterday }
        if lower.contains("last week") { return .lastWeek }
        if lower.contains("this week") { return .thisWeek }
        if lower.contains("last month") { return .lastMonth }
        if lower.contains("this month") { return .thisMonth }
        if lower.contains("today") { return .today }
        return nil
    }
}