import Foundation

/// One captured item, its text and its Enrichment.
public struct Note: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let text: String
    public let createdAt: Date
    /// A short title, or `nil` before Enrichment or when the person removed it.
    public let title: String?
    /// One or two sentences, or `nil` like `title`.
    public let summary: String?
    public let tags: [String]
    /// True once the person has edited or removed the field; Enrichment then leaves it alone.
    public let isTitleEdited: Bool
    public let isSummaryEdited: Bool
    public let areTagsEdited: Bool
    public let enrichment: EnrichmentStatus

    /// What to call the note: its title, or the start of its text.
    public var name: String {
        if let title { return title }
        let line = text.prefix { !$0.isNewline }
        return line.count > 40 ? "\(line.prefix(40))…" : String(line)
    }

    public init(
        id: UUID,
        text: String,
        createdAt: Date,
        title: String? = nil,
        summary: String? = nil,
        tags: [String] = [],
        isTitleEdited: Bool = false,
        isSummaryEdited: Bool = false,
        areTagsEdited: Bool = false,
        enrichment: EnrichmentStatus = .pending
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.title = title
        self.summary = summary
        self.tags = tags
        self.isTitleEdited = isTitleEdited
        self.isSummaryEdited = isSummaryEdited
        self.areTagsEdited = areTagsEdited
        self.enrichment = enrichment
    }
}

/// Where a note is in Enrichment.
public enum EnrichmentStatus: String, Hashable, Sendable {
    /// Waiting for the model, or being worked on.
    case pending
    case done
    /// The model couldn't enrich this note. It can be retried by hand.
    case failed
}

/// Why a Capture was refused.
public enum CaptureError: Error, Equatable, Sendable {
    /// The text was empty once surrounding whitespace and newlines were removed.
    case emptyText
}
