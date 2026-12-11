import FoundationModels

/// What the model is asked to produce for a note.
@Generable
struct NoteEnrichment {
    @Guide(description: "A short, descriptive title, at most eight words")
    var title: String
    @Guide(description: "A few topic tags, one or two words each", .maximumCount(3))
    var tags: [String]
    @Guide(description: "One or two sentences saying what the note says")
    var summary: String
}

/// Produces one note's Enrichment, however long the note is.
struct Enricher: Sendable {
    let model: any LanguageModel
    let budget: ContextBudget

    /// A text budget smaller than this can't hold anything worth summarizing.
    private static let smallestLimit = 8
    /// Rounds of summarizing summaries before giving up.
    private static let deepestReduction = 4

    private static let instructions = """
        You file a person's private note. Give it a title, topic tags and a summary of \
        one or two sentences, in the note's own language. Use only what the note says. \
        First work out what the note is about, and tag that. The existing tags come from \
        other notes: use one, written exactly as it is, only if it names a subject of \
        this note. It is normal for none of them to apply.
        """
    private static let partInstructions = """
        You summarize one part of a longer private note. Reply with only the summary, \
        in at most three sentences, in the note's own language. Use only what the part says.
        """

    /// The note's Enrichment, its tags spelled like `existingTags` where they
    /// match. A note that doesn't fit is summarized part by part
    /// and enriched from those summaries, so none of it is left out.
    ///
    /// When the model says a request overflowed anyway, the budget is halved and
    /// the note is started again.
    func enrich(_ text: String, existingTags: [String]) async throws -> NoteEnrichment {
        let tags = try await offered(existingTags)
        let fixed = try await budget.tokenCount(Self.instructions + prompt(for: "", tags: tags))
        // Half the window for the note; the rest for instructions, schema and reply.
        var limit = max(Self.smallestLimit, budget.contextSize / 2 - fixed)
        while true {
            do {
                var result = try await enrich(text, tags: tags, limit: limit)
                // Against every existing tag, not only those the prompt had room for.
                result.tags = Tags.reconcile(result.tags, with: existingTags)
                return result
            } catch LanguageModelError.contextSizeExceeded(let overflow) {
                guard limit / 2 >= Self.smallestLimit else {
                    throw LanguageModelError.contextSizeExceeded(overflow)
                }
                limit /= 2
            }
        }
    }

    private func enrich(_ text: String, tags: [String], limit: Int) async throws -> NoteEnrichment {
        var body = text
        var depth = 0
        var parts = try await TextSplitter.split(body, limit: limit, tokenCount: budget.tokenCount)
        while parts.count > 1 {
            // Better no Enrichment than one made from part of the note.
            guard depth < Self.deepestReduction else { throw SummaryError.tooLong }
            var summaries: [String] = []
            for part in parts {
                let session = LanguageModelSession(model: model, instructions: Self.partInstructions)
                let summary = try await session.respond(to: "Summarize this part:\n\n\(part)").content
                guard !summary.isEmpty else { throw SummaryError.failed }
                summaries.append(summary)
            }
            let shorter = summaries.joined(separator: "\n")
            // A round that doesn't shrink the text never will; stop asking.
            guard try await budget.tokenCount(shorter) < budget.tokenCount(body) else {
                throw SummaryError.tooLong
            }
            body = shorter
            depth += 1
            parts = try await TextSplitter.split(body, limit: limit, tokenCount: budget.tokenCount)
        }
        let session = LanguageModelSession(model: model, instructions: Self.instructions)
        return try await session.respond(
            to: prompt(for: body, tags: tags),
            generating: NoteEnrichment.self
        ).content
    }

    private func prompt(for body: String, tags: [String]) -> String {
        let existing = tags.isEmpty ? "none yet" : tags.joined(separator: ", ")
        return "Note:\n\(body)\n\nExisting tags, from other notes: \(existing)"
    }

    /// As many existing tags, most used first, as fit in a sixteenth of the window.
    private func offered(_ tags: [String]) async throws -> [String] {
        var offered: [String] = []
        var used = 0
        for tag in tags {
            used += try await budget.tokenCount(tag + ", ")
            guard used <= budget.contextSize / 16 else { break }
            offered.append(tag)
        }
        return offered
    }
}
