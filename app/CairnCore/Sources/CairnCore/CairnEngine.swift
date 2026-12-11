import Foundation
import FoundationModels
import Observation
import SwiftData

/// Cairn's core API. All of Cairn's behaviour is reached through this type;
/// the SwiftUI app only reads `notes` and calls operations.
@MainActor
@Observable
public final class CairnEngine {
    /// Every note, newest first.
    public private(set) var notes: [Note] = []

    /// Whether AI features can run. Capture and `notes` never depend on it.
    public private(set) var availability: ModelAvailability

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let contextBudget: ContextBudget
    @ObservationIgnored private let model: any LanguageModel
    @ObservationIgnored private let currentAvailability: @MainActor () -> ModelAvailability
    @ObservationIgnored private let enricher: Enricher
    @ObservationIgnored private let retryDelay: Duration
    /// The one task working through pending notes, if any.
    @ObservationIgnored private var enrichmentRun: Task<Void, Never>?
    /// When a run that left notes pending may be tried again unprompted.
    @ObservationIgnored private var retryAt: ContinuousClock.Instant?
    /// How often each note has met an error that may pass by itself.
    @ObservationIgnored private var attempts: [Note.ID: Int] = [:]

    /// A note that meets such an error this often is marked failed, so it can't
    /// hold up the notes behind it.
    private static let attemptLimit = 3

    /// Where `Storage.onDisk` keeps the store: Application Support/Cairn/Cairn.store.
    public nonisolated static var defaultStoreURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "Cairn", directoryHint: .isDirectory)
            .appending(path: "Cairn.store", directoryHint: .notDirectory)
    }

    /// Opens the note store.
    /// - Parameters:
    ///   - storage: where notes are kept. The app uses `.onDisk`.
    ///   - now: the clock used to timestamp captured notes.
    ///   - calendar: decides what "today" or "last week" mean in a question.
    ///   - model: the language model behind the AI features.
    ///   - availability: reports whether that model can be used.
    ///   - contextBudget: how much fits in one request to that model.
    ///   - retryDelay: how long to wait before retrying notes a busy model left pending.
    public init(
        storage: Storage = .onDisk,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .autoupdatingCurrent,
        model: any LanguageModel = SystemLanguageModel.default,
        availability: @escaping @MainActor () -> ModelAvailability = { .system },
        contextBudget: ContextBudget = .system,
        retryDelay: Duration = .seconds(30)
    ) throws {
        self.model = model
        self.calendar = calendar
        self.contextBudget = contextBudget
        self.currentAvailability = availability
        self.enricher = Enricher(model: model, budget: contextBudget)
        self.retryDelay = retryDelay
        self.availability = availability()
        let schema = Schema(versionedSchema: SchemaV2.self)
        let configuration: ModelConfiguration
        switch storage {
        case .inMemory:
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        case .onDisk:
            configuration = try Self.fileConfiguration(schema: schema, url: Self.defaultStoreURL)
        case .file(let url):
            configuration = try Self.fileConfiguration(schema: schema, url: url)
        }
        container = try ModelContainer(
            for: schema,
            migrationPlan: CairnMigrationPlan.self,
            configurations: configuration
        )
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.now = now
        try reloadNotes()
        scheduleEnrichment()
    }

    /// Capture: saves a text note immediately and returns it.
    ///
    /// Enrichment is scheduled and runs afterwards; the save never waits for it.
    ///
    /// The text is trimmed of surrounding whitespace and newlines. When the save
    /// fails, nothing is kept and the error is rethrown.
    @discardableResult
    public func capture(text: String) throws -> Note {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CaptureError.emptyText }

        let record = NoteRecord(id: UUID(), text: trimmed, createdAt: now())
        context.insert(record)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        let note = Note(record)
        // The note is saved. If the refetch fails, still show it rather than
        // reporting a failed save, which would invite a duplicate capture.
        do {
            try reloadNotes()
        } catch {
            notes.insert(note, at: 0)
        }
        scheduleEnrichment()
        return note
    }

    /// Reads the model's availability again.
    public func refreshAvailability() {
        let latest = currentAvailability()
        // Assigning an equal value would still redraw every observer.
        if latest != availability {
            availability = latest
            // Notes captured while AI was off catch up now.
            retryAt = nil
            scheduleEnrichment()
        }
    }

    /// Keeps `availability` current until the surrounding task is cancelled, so
    /// AI features turn on (or off) without a relaunch.
    public func monitorAvailability(every interval: Duration = .seconds(2)) async {
        while !Task.isCancelled {
            refreshAvailability()
            if retryAt != nil {
                scheduleEnrichment()
            }
            try? await Task.sleep(for: interval)
        }
    }

    // MARK: - Enrichment

    /// Enriches every pending note and returns when there is nothing left it
    /// can do for now.
    public func enrichPending() async {
        retryAt = nil
        scheduleEnrichment()
        await enrichmentRun?.value
    }

    /// Runs Enrichment on a note again, for example after it failed. Fields the
    /// person has edited stay as they are. While the model is busy, it waits its
    /// turn like any other pending note.
    public func retryEnrichment(of id: Note.ID) throws {
        attempts[id] = nil
        try update(id) { $0.status = EnrichmentStatus.pending.rawValue }
        scheduleEnrichment()
    }

    /// Sets the person's own title. An empty one removes it.
    public func setTitle(_ title: String, of id: Note.ID) throws {
        try update(id) {
            $0.title = Self.nonEmpty(title)
            $0.titleEdited = true
        }
    }

    /// Sets the person's own summary. An empty one removes it.
    public func setSummary(_ summary: String, of id: Note.ID) throws {
        try update(id) {
            $0.summary = Self.nonEmpty(summary)
            $0.summaryEdited = true
        }
    }

    /// Sets the person's own tags.
    public func setTags(_ tags: [String], of id: Note.ID) throws {
        let existing = existingTags(besides: id)
        try update(id) {
            $0.tags = Tags.edited(tags, with: existing)
            $0.tagsEdited = true
        }
    }

    /// Every tag in use, most used first.
    public var tags: [String] {
        Tags.byUse(notes.map(\.tags))
    }

    /// The notes carrying `tag`, newest first.
    public func notes(tagged tag: String) -> [Note] {
        notes.filter { $0.tags.contains(tag) }
    }

    private func scheduleEnrichment() {
        // A capture mustn't cut short the wait after a busy model.
        if let retryAt, ContinuousClock.now < retryAt { return }
        guard enrichmentRun == nil, availability == .available,
              notes.contains(where: { $0.enrichment == .pending })
        else { return }
        retryAt = nil
        enrichmentRun = Task { [weak self] in
            while await self?.enrichNextPending() == true {}
            self?.enrichmentRun = nil
        }
    }

    /// Enriches the oldest pending note. False when the run should stop.
    private func enrichNextPending() async -> Bool {
        refreshAvailability()
        guard availability == .available,
              let note = notes.last(where: { $0.enrichment == .pending })
        else { return false }

        let existing = existingTags(besides: note.id)
        do {
            let result = try await enricher.enrich(note.text, existingTags: existing)
            // Read the record afresh: the person may have edited it meanwhile.
            try update(note.id) { record in
                if !record.titleEdited {
                    record.title = Self.nonEmpty(result.title)
                }
                if !record.summaryEdited {
                    record.summary = Self.nonEmpty(result.summary)
                }
                if !record.tagsEdited {
                    record.tags = Tags.reconcile(result.tags, with: existing)
                }
                record.status = EnrichmentStatus.done.rawValue
            }
            attempts[note.id] = nil
            return true
        } catch {
            switch SummaryError(error) {
            case .unavailable:
                return stopAndRetryLater()
            // An unrecognised error can be a one-off, such as the model's first
            // request failing while its parts load, so it gets the same tries.
            case .busy, .failed:
                attempts[note.id, default: 0] += 1
                guard attempts[note.id, default: 0] >= Self.attemptLimit else {
                    return stopAndRetryLater()
                }
                return markFailed(note.id)
            case .tooLong, .refused, .unsupportedLanguage:
                return markFailed(note.id)
            }
        }
    }

    private func stopAndRetryLater() -> Bool {
        retryAt = .now + retryDelay
        return false
    }

    /// False when even that couldn't be saved, which would repeat forever.
    private func markFailed(_ id: Note.ID) -> Bool {
        do {
            try update(id) { $0.status = EnrichmentStatus.failed.rawValue }
            return true
        } catch {
            return stopAndRetryLater()
        }
    }

    /// Tags on other notes, most used first.
    private func existingTags(besides id: Note.ID) -> [String] {
        Tags.byUse(notes.filter { $0.id != id }.map(\.tags))
    }

    /// Applies `change` to the stored note, saves, and publishes the new value.
    private func update(_ id: Note.ID, _ change: (NoteRecord) -> Void) throws {
        var descriptor = FetchDescriptor<NoteRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let record = try context.fetch(descriptor).first else { return }
        change(record)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        if let index = notes.firstIndex(where: { $0.id == id }) {
            notes[index] = Note(record)
        }
    }

    private static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Summary

    /// Streams a summary of `note`: each element is the whole summary so far.
    /// The summary is not saved.
    ///
    /// The stream throws a `SummaryError`; it throws `.unavailable` straight
    /// away when AI features are off.
    public func summary(of note: Note) -> AsyncThrowingStream<String, any Error> {
        refreshAvailability()
        guard availability == .available else {
            let reason = availability
            return AsyncThrowingStream { $0.finish(throwing: SummaryError.unavailable(reason)) }
        }
        return summaryStream(of: note.text, using: model)
    }

    // MARK: - Ask

    /// Streams an answer to a question about the person's notes: each element is
    /// the whole answer so far. Each question stands alone.
    ///
    /// The stream throws a `SummaryError`, whose `askMessage` says what to show;
    /// it throws `.unavailable` straight away when AI features are off.
    public func ask(_ question: String) -> AsyncThrowingStream<Answer, any Error> {
        refreshAvailability()
        guard availability == .available else {
            let reason = availability
            return AsyncThrowingStream { $0.finish(throwing: SummaryError.unavailable(reason)) }
        }
        let date = now()
        let lookup = NoteLookup(notes: notes, now: date, calendar: calendar, budget: contextBudget)
        let today = DateRange(calendar: calendar, now: date).written(date)
        let budget = contextBudget
        let allTags = tags
        return answerStream(
            to: question,
            instructions: {
                let offered = try await budget.offeredTags(allTags)
                let tags = offered.isEmpty ? "none yet" : offered.joined(separator: ", ")
                return """
                    You answer a person's question about their own private notes. First call \
                    lookUpNotes to read them. Then answer in a few sentences, using only what \
                    those notes say, and name the title of each note you used. If they don't \
                    answer the question, say so. Answer in the language of the question.

                    Today is \(today).
                    Tags in use: \(tags)
                    """
            },
            lookup: lookup,
            using: model
        )
    }

    private func reloadNotes() throws {
        let descriptor = FetchDescriptor<NoteRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        notes = try context.fetch(descriptor).map(Note.init)
    }

    private static func fileConfiguration(schema: Schema, url: URL) throws -> ModelConfiguration {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        return ModelConfiguration(schema: schema, url: url)
    }
}
