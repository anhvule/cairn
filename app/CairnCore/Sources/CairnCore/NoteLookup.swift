import Foundation
import FoundationModels

/// The tool Ask gives the model: it reads notes by tag and date.
struct NoteLookupTool: Tool {
    let lookup: NoteLookup

    let name = "lookUpNotes"
    let description = "Reads the person's notes, by tag or subject and by date."

    @Generable
    struct Arguments {
        @Guide(description: "A tag or subject the question is about. Leave out for notes on any subject.")
        var tag: String?
        @Guide(description: "The time period the question names. Leave out if it names none.")
        var period: Period?
        @Guide(description: "Earliest date, as yyyy-MM-dd. Only for a date the question gives.")
        var from: String?
        @Guide(description: "Latest date, as yyyy-MM-dd. Only for a date the question gives.")
        var to: String?
    }

    /// Named periods, so the date arithmetic is done here and not by the model.
    @Generable
    enum Period: Sendable {
        case today, yesterday, thisWeek, lastWeek, thisMonth, lastMonth
    }

    func call(arguments: Arguments) async throws -> String {
        try await lookup.read(arguments)
    }
}

/// One question's lookups: finds notes and remembers which the model was given.
actor NoteLookup {
    /// Lookups after this many are refused, so a model can't keep asking forever.
    private static let callLimit = 4
    /// After this many notes that didn't fit, a lookup stops trying older ones.
    private static let missLimit = 3

    private let notes: [Note]
    private let now: Date
    private let calendar: Calendar
    private let budget: ContextBudget

    /// Every note handed to the model, in the order handed over.
    private(set) var given: [Note] = []
    /// True once a search has run, whether or not it found anything.
    private(set) var hasSearched = false
    private var matched: Set<Note.ID> = []
    private var calls = 0
    private var tokensUsed = 0

    /// - Parameter notes: every note, newest first.
    init(notes: [Note], now: Date, calendar: Calendar, budget: ContextBudget) {
        self.notes = notes
        self.now = now
        self.calendar = calendar
        self.budget = budget
    }

    /// How many matching notes didn't fit in the model's window.
    var omittedCount: Int {
        matched.subtracting(given.map(\.id)).count
    }

    /// What all the notes of one question may take together.
    private var allowance: Int { budget.contextSize / 3 }

    func read(_ arguments: NoteLookupTool.Arguments) async throws -> String {
        calls += 1
        guard calls <= Self.callLimit else {
            return "No more lookups. Answer from the notes already given."
        }

        let dates = DateRange(calendar: calendar, now: now)
        let range: Range<Date>
        if let period = arguments.period {
            range = dates.range(of: period)
        } else {
            guard let typed = dates.range(from: arguments.from, to: arguments.to) else {
                return "Dates must be written as yyyy-MM-dd. Look up again."
            }
            range = typed
        }
        let topic = Self.topic(arguments.tag)
        let found = notes.filter { note in
            range.contains(note.createdAt) && (topic.map { Self.note(note, isAbout: $0) } ?? true)
        }
        hasSearched = true
        matched.formUnion(found.map(\.id))

        var entries: [String] = []
        var left = 0
        for note in found where !isGiven(note) {
            // A shorter, older note may still fit, but don't count every one.
            guard left < Self.missLimit else {
                left += 1
                continue
            }
            let entry = try await entry(for: note)
            let tokens = try await budget.tokenCount(entry)
            // Another lookup may have handed it over while this one was counting.
            guard !isGiven(note) else { continue }
            // The first note always goes, so a lookup that found something shows it.
            guard given.isEmpty || tokensUsed + tokens <= allowance else {
                left += 1
                continue
            }
            tokensUsed += tokens
            given.append(note)
            entries.append(entry)
        }
        if found.isEmpty {
            return "No notes match."
        }
        if left > 0 {
            entries.append("\(left) more matching notes didn't fit. Say that the answer covers only some notes.")
        }
        return entries.isEmpty ? "Those notes are already above." : entries.joined(separator: "\n\n")
    }

    private func isGiven(_ note: Note) -> Bool {
        given.contains { $0.id == note.id }
    }

    /// One note as the model reads it. A long one is given as its summary, or cut.
    private func entry(for note: Note) async throws -> String {
        let cap = allowance / 3
        var body = note.text
        if try await budget.tokenCount(body) > cap {
            if let summary = note.summary {
                body = "(summary) \(summary)"
            }
            var length = body.count
            while try await budget.tokenCount(body) > cap, length > 1 {
                length /= 2
                body = "\(body.prefix(length))…"
            }
        }
        let tags = note.tags.isEmpty ? "" : "\nTags: \(note.tags.joined(separator: ", "))"
        let date = DateRange(calendar: calendar, now: now).written(note.createdAt)
        let kind = note.imageURL == nil ? "" : "\nThis is a photo note; use OCRTool on it when the question is about the image.\n"
        return "Note titled \"\(note.name)\"\(kind)\nWritten: \(date)\(tags)\n\(body)"
    }

    /// The subject asked for, or `nil` when the model filled the field with nothing.
    private static func topic(_ tag: String?) -> String? {
        let quoted = (tag ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
        // Only a leading "#" is decoration, as for tags: "C#" keeps its own.
        let trimmed = String(quoted.drop { $0 == "#" || $0.isWhitespace })
        return ["", "any", "all", "none", "null", "notes"].contains(trimmed.lowercased()) ? nil : trimmed
    }

    /// True when the note carries the tag, or mentions it in its words. The
    /// second finds notes that aren't enriched yet or were tagged differently.
    private static func note(_ note: Note, isAbout topic: String) -> Bool {
        if note.tags.contains(where: { Tags.isSame($0, topic) }) { return true }
        // Only a subject like "C#" or "C++" needs the symbols in the note kept;
        // for any other, "#hiring" is the word "hiring".
        let symbols = topic.contains { "#+".contains($0) }
        let wanted = words(topic, keepingSymbols: symbols)
        guard !wanted.isEmpty else { return false }
        return [note.title, note.summary, note.text].compactMap(\.self).contains { text in
            let words = words(text, keepingSymbols: symbols)
            guard words.count >= wanted.count else { return false }
            return (0...(words.count - wanted.count)).contains { start in
                zip(words[start...], wanted).allSatisfy { Tags.isSame($0, $1) }
            }
        }
    }

    private static func words(_ text: String, keepingSymbols: Bool) -> [String] {
        // Cutting at word boundaries drops symbols, which would turn "C#" into "C".
        if keepingSymbols {
            return text.split { !($0.isLetter || $0.isNumber || "#+".contains($0)) }.map(String.init)
        }
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
            if let word { words.append(word) }
        }
        return words
    }
}
