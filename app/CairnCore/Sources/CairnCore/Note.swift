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
    /// The original audio, for a voice note.
    public let audioURL: URL?
    /// Where a voice note's transcript is, or `nil` for other notes.
    public let transcription: TranscriptionStatus?
    /// The original image, for a photo or scanned note.
    public let imageURL: URL?
    /// Where a photo note's OCR is, or `nil` for other notes.
    public let ocr: OCRStatus?
    /// True once the person has corrected the text; transcription and OCR leave it alone.
    public let isTextEdited: Bool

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
        enrichment: EnrichmentStatus = .pending,
        audioURL: URL? = nil,
        transcription: TranscriptionStatus? = nil,
        imageURL: URL? = nil,
        ocr: OCRStatus? = nil,
        isTextEdited: Bool = false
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
        self.audioURL = audioURL
        self.transcription = transcription
        self.imageURL = imageURL
        self.ocr = ocr
        self.isTextEdited = isTextEdited
    }

    /// Whether Enrichment has something to work on and hasn't yet.
    var isReadyForEnrichment: Bool {
        enrichment == .pending && transcription != .pending && ocr != .pending && !text.isEmpty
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

/// Where a voice note is in transcription.
public enum TranscriptionStatus: String, Hashable, Sendable {
    /// Waiting for the transcriber, or being worked on.
    case pending
    case done
    /// The transcriber heard no words.
    case noSpeech
    case unsupportedLanguage
    /// This device can't transcribe.
    case unavailable
    case failed
}

/// Where a photo note is in text recognition.
public enum OCRStatus: String, Hashable, Sendable {
    /// Waiting for Vision, or being worked on.
    case pending
    case done
    /// Vision found no text.
    case noText
    case failed
}

/// Why a Capture was refused.
public enum CaptureError: Error, Equatable, Sendable {
    /// The text was empty once surrounding whitespace and newlines were removed.
    case emptyText
}