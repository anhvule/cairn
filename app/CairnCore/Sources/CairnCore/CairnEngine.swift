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
    @ObservationIgnored private var contextBudget: ContextBudget
    @ObservationIgnored private var model: any LanguageModel
    /// Make the two above again. The open model can only be made once its
    /// weights are there, which may be after the engine was.
    @ObservationIgnored private var makeModel: @MainActor () -> any LanguageModel
    @ObservationIgnored private var makeContextBudget: @MainActor () -> ContextBudget
    @ObservationIgnored private var currentAvailability: @MainActor () -> ModelAvailability
    @ObservationIgnored private var enricher: Enricher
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

    /// Turns an audio file into the words spoken in it.
    public typealias Transcriber = @Sendable (URL) async throws -> String

    @ObservationIgnored private let transcribe: Transcriber
    /// Where voice notes' audio is kept, beside the store.
    @ObservationIgnored private let audioDirectory: URL
    /// The one task working through pending transcriptions, if any.
    @ObservationIgnored private var transcriptionRun: Task<Void, Never>?
    @ObservationIgnored private var transcriptionRetryAt: ContinuousClock.Instant?

    @ObservationIgnored private var searchIndex: SearchIndex
    @ObservationIgnored private let embedderFactory: () -> (any Embedder)?
    @ObservationIgnored private let spotlight: SpotlightIndex?

    /// Ask retrieval experiment: Cairn's index (default) or Spotlight search tool.
    public var askRetrievalBackend: AskRetrievalBackend = .cairnIndex

    /// Turns an image file into the text visible in it.
    public typealias Recognizer = @Sendable (URL) async throws -> String

    @ObservationIgnored private let recognize: Recognizer
    /// Where photo notes' images are kept, beside the store.
    @ObservationIgnored private let imageDirectory: URL
    @ObservationIgnored private var ocrRun: Task<Void, Never>?
    @ObservationIgnored private var ocrRetryAt: ContinuousClock.Instant?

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
    ///   - model: the language model behind the AI features. Evaluated again
    ///     each time `availability` turns to `.available`.
    ///   - availability: reports whether that model can be used.
    ///   - contextBudget: how much fits in one request to that model. Evaluated
    ///     again together with `model`.
    ///   - retryDelay: how long to wait before retrying notes a busy model left pending.
    ///   - transcribe: turns a voice note's audio into text. The app uses the
    ///     on-device transcriber.
    ///   - embedder: builds the chosen semantic search embedder, or nil when it
    ///     can't be used. Called again when the choice changes. Tests inject a fake.
    ///   - recognize: reads text from a photo note's image. The app uses Vision.
    ///   - spotlight: where notes are also indexed. When nil, only `.onDisk` notes
    ///     are, so that a test's notes don't end up in the device's Spotlight.
    public init(
        storage: Storage = .onDisk,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .autoupdatingCurrent,
        model: @autoclosure @escaping @MainActor () -> any LanguageModel = SystemLanguageModel.default,
        availability: @escaping @MainActor () -> ModelAvailability = { .system },
        contextBudget: @autoclosure @escaping @MainActor () -> ContextBudget = .system,
        retryDelay: Duration = .seconds(30),
        transcribe: @escaping Transcriber = Transcription.onDevice,
        embedder: @escaping () -> (any Embedder)? = { EmbedderChoice.makeEmbedder() },
        recognize: @escaping Recognizer = OCR.onDevice,
        spotlight: SpotlightIndex? = nil
    ) throws {
        self.transcribe = transcribe
        embedderFactory = embedder
        self.recognize = recognize
        makeModel = model
        makeContextBudget = contextBudget
        let model = model()
        let contextBudget = contextBudget()
        self.model = model
        self.calendar = calendar
        self.contextBudget = contextBudget
        self.currentAvailability = availability
        self.enricher = Enricher(model: model, budget: contextBudget)
        self.retryDelay = retryDelay
        self.availability = availability()
        var spotlight = spotlight
        let schema = Schema(versionedSchema: SchemaV4.self)
        let configuration: ModelConfiguration
        switch storage {
        case .inMemory:
            audioDirectory = FileManager.default.temporaryDirectory
                .appending(path: "CairnAudio-\(UUID().uuidString)", directoryHint: .isDirectory)
            imageDirectory = FileManager.default.temporaryDirectory
                .appending(path: "CairnImages-\(UUID().uuidString)", directoryHint: .isDirectory)
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        case .onDisk:
            audioDirectory = Self.audioDirectory(beside: Self.defaultStoreURL)
            imageDirectory = Self.imageDirectory(beside: Self.defaultStoreURL)
            configuration = try Self.fileConfiguration(schema: schema, url: Self.defaultStoreURL)
            spotlight = spotlight ?? SpotlightIndex()
        case .file(let url):
            audioDirectory = Self.audioDirectory(beside: url)
            imageDirectory = Self.imageDirectory(beside: url)
            configuration = try Self.fileConfiguration(schema: schema, url: url)
        }
        self.spotlight = spotlight
        container = try ModelContainer(
            for: schema,
            migrationPlan: CairnMigrationPlan.self,
            configurations: configuration
        )
        context = ModelContext(container)
        context.autosaveEnabled = false
        searchIndex = try SearchIndex(context: context, embedder: embedder())
        self.now = now
        try reloadNotes()
        searchIndex.scheduleIndex(notes: notes)
        spotlight?.rebuild { [weak self] in self?.notes ?? [] }
        scheduleTranscription()
        scheduleRecognition()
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

        let note = try insert(NoteRecord(id: UUID(), text: trimmed, createdAt: now()))
        searchIndex.scheduleIndex(notes: [note])
        spotlight?.index([note])
        scheduleEnrichment()
        return note
    }

    /// Capture: saves a voice note from an audio file and returns it at once.
    ///
    /// The file is copied into the store, so the caller may delete or move the
    /// original. Transcription runs afterwards; the note's text is empty until
    /// it finishes. When the copy or the save fails, nothing is kept and the
    /// error is rethrown.
    @discardableResult
    public func capture(audio source: URL) throws -> Note {
        let id = UUID()
        let type = source.pathExtension
        let name = type.isEmpty ? id.uuidString : "\(id.uuidString).\(type)"
        try FileManager.default.createDirectory(
            at: audioDirectory, withIntermediateDirectories: true)
        let copy = audioDirectory.appending(path: name, directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: source, to: copy)

        let record = NoteRecord(id: id, text: "", createdAt: now())
        record.audioFile = name
        record.transcriptionStatus = TranscriptionStatus.pending.rawValue
        let note: Note
        do {
            note = try insert(record)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        scheduleTranscription()
        return note
    }

    /// Capture: saves a photo or scanned note from an image file and returns it
    /// at once.
    @discardableResult
    public func capture(image source: URL) throws -> Note {
        let id = UUID()
        let type = source.pathExtension
        let name = type.isEmpty ? "\(id.uuidString).jpg" : "\(id.uuidString).\(type)"
        try FileManager.default.createDirectory(
            at: imageDirectory, withIntermediateDirectories: true)
        let copy = imageDirectory.appending(path: name, directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: source, to: copy)

        let record = NoteRecord(id: id, text: "", createdAt: now())
        record.imageFile = name
        record.ocrStatus = OCRStatus.pending.rawValue
        let note: Note
        do {
            note = try insert(record)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        scheduleRecognition()
        return note
    }

    /// Removes a note from the store, search and enrichment queues.
    public func delete(_ id: Note.ID) throws {
        guard let existing = notes.first(where: { $0.id == id }) else { return }
        if let audio = existing.audioURL {
            try? FileManager.default.removeItem(at: audio)
        }
        if let image = existing.imageURL {
            try? FileManager.default.removeItem(at: image)
        }
        searchIndex.remove(noteID: id)
        spotlight?.remove(id)
        var descriptor = FetchDescriptor<NoteRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let record = try context.fetch(descriptor).first else { return }
        context.delete(record)
        try context.save()
        notes.removeAll { $0.id == id }
    }

    /// Saves a new note and publishes it.
    private func insert(_ record: NoteRecord) throws -> Note {
        context.insert(record)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        let note = Note(record, audioDirectory: audioDirectory, imageDirectory: imageDirectory)
        // The note is saved. If the refetch fails, still show it rather than
        // reporting a failed save, which would invite a duplicate capture.
        do {
            try reloadNotes()
        } catch {
            notes.insert(note, at: 0)
        }
        return note
    }

    // MARK: - Transcription

    /// Transcribes every pending voice note and returns when there is nothing
    /// left it can do for now.
    public func transcribePending() async {
        transcriptionRetryAt = nil
        scheduleTranscription()
        await transcriptionRun?.value
    }

    /// Transcribes a voice note again after it failed. A transcript the person
    /// has corrected is left alone.
    public func retryTranscription(of id: Note.ID) throws {
        try update(id) {
            guard $0.audioFile != nil, !$0.textEdited else { return }
            $0.transcriptionStatus = TranscriptionStatus.pending.rawValue
        }
        transcriptionRetryAt = nil
        scheduleTranscription()
    }

    // MARK: - OCR

    public func recognizePending() async {
        ocrRetryAt = nil
        scheduleRecognition()
        await ocrRun?.value
    }

    public func retryOCR(of id: Note.ID) throws {
        try update(id) {
            guard $0.imageFile != nil, !$0.textEdited else { return }
            $0.ocrStatus = OCRStatus.pending.rawValue
        }
        ocrRetryAt = nil
        scheduleRecognition()
    }

    /// Corrects a note's text, which is what everything else reads from then on.
    /// Enrichment runs again, keeping the fields the person has edited.
    ///
    /// A voice note's text may be emptied; other notes' may not.
    public func setText(_ text: String, of id: Note.ID) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let note = notes.first(where: { $0.id == id }), trimmed != note.text else { return }
        guard !trimmed.isEmpty || note.audioURL != nil || note.imageURL != nil else {
            throw CaptureError.emptyText
        }
        try update(id) {
            $0.text = trimmed
            $0.textEdited = true
            if $0.transcriptionStatus != nil {
                $0.transcriptionStatus = TranscriptionStatus.done.rawValue
            }
            if $0.ocrStatus != nil {
                $0.ocrStatus = OCRStatus.done.rawValue
            }
            $0.status = EnrichmentStatus.pending.rawValue
            // What was made from words that are all gone describes nothing.
            if trimmed.isEmpty {
                if !$0.titleEdited { $0.title = nil }
                if !$0.summaryEdited { $0.summary = nil }
                if !$0.tagsEdited { $0.tags = [] }
            }
        }
        attempts[id] = nil
        if let updated = notes.first(where: { $0.id == id }) {
            searchIndex.scheduleIndex(notes: [updated])
        }
        scheduleEnrichment()
    }

    private func scheduleTranscription() {
        if let transcriptionRetryAt, ContinuousClock.now < transcriptionRetryAt { return }
        guard transcriptionRun == nil,
              notes.contains(where: { $0.transcription == .pending })
        else { return }
        transcriptionRetryAt = nil
        transcriptionRun = Task { [weak self] in
            while await self?.transcribeNextPending() == true {}
            self?.transcriptionRun = nil
        }
    }

    /// Transcribes the oldest pending voice note. False when the run should stop.
    private func transcribeNextPending() async -> Bool {
        guard let note = notes.last(where: { $0.transcription == .pending }),
              let audio = note.audioURL
        else { return false }

        var text: String?
        let status: TranscriptionStatus
        do {
            let heard = try await transcribe(audio)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            text = heard
            status = heard.isEmpty ? .noSpeech : .done
        } catch TranscriptionError.notReady {
            transcriptionRetryAt = .now + retryDelay
            return false
        } catch TranscriptionError.unavailable {
            status = .unavailable
        } catch TranscriptionError.unsupportedLanguage {
            status = .unsupportedLanguage
        } catch {
            status = .failed
        }
        do {
            try update(note.id) {
                // The person may have written the text themselves meanwhile.
                guard $0.transcriptionStatus == TranscriptionStatus.pending.rawValue else { return }
                if let text { $0.text = text }
                $0.transcriptionStatus = status.rawValue
            }
        } catch {
            // Without this, a failing save would transcribe the same note forever.
            transcriptionRetryAt = .now + retryDelay
            return false
        }
        if let updated = notes.first(where: { $0.id == note.id }), !updated.text.isEmpty {
            searchIndex.scheduleIndex(notes: [updated])
        }
        scheduleEnrichment()
        return true
    }

    private func scheduleRecognition() {
        if let ocrRetryAt, ContinuousClock.now < ocrRetryAt { return }
        guard ocrRun == nil, notes.contains(where: { $0.ocr == .pending }) else { return }
        ocrRetryAt = nil
        ocrRun = Task { [weak self] in
            while await self?.recognizeNextPending() == true {}
            self?.ocrRun = nil
        }
    }

    private func recognizeNextPending() async -> Bool {
        guard let note = notes.last(where: { $0.ocr == .pending }),
              let image = note.imageURL
        else { return false }

        var text: String?
        let status: OCRStatus
        do {
            let read = try await recognize(image)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            text = read
            status = read.isEmpty ? .noText : .done
        } catch OCRError.unreadableImage {
            status = .failed
        } catch {
            status = .failed
        }
        do {
            try update(note.id) {
                guard $0.ocrStatus == OCRStatus.pending.rawValue else { return }
                if let text { $0.text = text }
                $0.ocrStatus = status.rawValue
            }
        } catch {
            ocrRetryAt = .now + retryDelay
            return false
        }
        if let updated = notes.first(where: { $0.id == note.id }), !updated.text.isEmpty {
            searchIndex.scheduleIndex(notes: [updated])
        }
        scheduleEnrichment()
        return true
    }

    // MARK: - Search

    /// Waits until every note that can be indexed has been.
    public func indexPending() async {
        await searchIndex.index(notes: notes)
    }

    /// Switches the semantic embedder and rebuilds the index ([#17](https://github.com/anhvule/cairn/issues/17)).
    public func setEmbedderChoice(_ choice: EmbedderChoice) {
        EmbedderChoice.stored = choice
        searchIndex.replaceEmbedder(embedderFactory(), notes: notes)
    }

    /// Ranks notes that match `query`, with the best passage in each.
    public func search(_ query: String, limit: Int = 20) async throws -> [SearchResult] {
        try await searchIndex.search(query, notes: notes, limit: limit)
    }

    /// Switches Ask and Enrichment to the chosen backend and remembers it. Also
    /// call it when the open model's weights have changed.
    public func setLanguageModelBackend(_ backend: LanguageModelBackend) {
        LanguageModelBackend.stored = backend
        MLXLanguageModelLoader.shared.refresh()
        if backend != .mlx {
            MLXLanguageModelLoader.shared.unload()
        }
        setLanguageModel(
            LanguageModelBackend.makeModel(backend),
            availability: { .current(for: backend) },
            contextBudget: LanguageModelBackend.contextBudget(for: backend))
    }

    /// Switches the model. An answer or note already in progress finishes on the
    /// old one, and notes still pending go to the new one.
    func setLanguageModel(
        _ model: @autoclosure @escaping @MainActor () -> any LanguageModel,
        availability: @escaping @MainActor () -> ModelAvailability,
        contextBudget: @autoclosure @escaping @MainActor () -> ContextBudget
    ) {
        makeModel = model
        makeContextBudget = contextBudget
        currentAvailability = availability
        remakeModel()
        // Errors from the old model say nothing about the new one.
        attempts = [:]
        retryAt = nil
        refreshAvailability()
        scheduleEnrichment()
    }

    private func remakeModel() {
        model = makeModel()
        contextBudget = makeContextBudget()
        enricher = Enricher(model: model, budget: contextBudget)
    }

    /// Reads the model's availability again.
    public func refreshAvailability() {
        let latest = currentAvailability()
        // Assigning an equal value would still redraw every observer.
        if latest != availability {
            availability = latest
            if latest == .available { remakeModel() }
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
            if transcriptionRetryAt != nil {
                scheduleTranscription()
            }
            if ocrRetryAt != nil {
                scheduleRecognition()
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
              notes.contains(where: \.isReadyForEnrichment)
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
              let note = notes.last(where: \.isReadyForEnrichment)
        else { return false }

        let existing = existingTags(besides: note.id)
        do {
            let result = try await enricher.enrich(note.text, existingTags: existing)
            // Read the record afresh: the person may have edited it meanwhile.
            try update(note.id) { record in
                // Made from words that have since been corrected; it runs again.
                guard record.text == note.text else { return }
                if !record.titleEdited {
                    record.title = Self.nonEmpty(result.title)
                }
                if !record.summaryEdited {
                    record.summary = Self.nonEmpty(result.summary)
                }
                if !record.tagsEdited {
                    record.tags = result.tags
                }
                record.status = EnrichmentStatus.done.rawValue
            }
            attempts[note.id] = nil
            return true
        } catch {
            // An error about words that have since been corrected says nothing.
            if notes.first(where: { $0.id == note.id })?.text != note.text { return true }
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
            let old = notes[index]
            notes[index] = Note(record, audioDirectory: audioDirectory, imageDirectory: imageDirectory)
            spotlight?.update(from: old, to: notes[index])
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
    /// the whole answer so far. Pass the same `conversation` across follow-ups.
    ///
    /// The stream throws a `SummaryError`, whose `askMessage` says what to show;
    /// it throws `.unavailable` straight away when AI features are off.
    public func ask(
        _ question: String,
        conversation: AskConversationBox
    ) -> AsyncThrowingStream<Answer, any Error> {
        refreshAvailability()
        guard availability == .available else {
            let reason = availability
            return AsyncThrowingStream { $0.finish(throwing: SummaryError.unavailable(reason)) }
        }
        let date = now()
        let today = DateRange(calendar: calendar, now: date).written(date)
        // Taken together: a switch while this waits must not mix two models.
        let model = model
        let budget = contextBudget
        let allTags = tags
        let noteSnapshot = notes
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    if askRetrievalBackend == .spotlightTool {
                        for try await answer in spotlightAnswerStream(
                            to: question,
                            conversation: conversation.value,
                            notes: noteSnapshot,
                            today: today,
                            using: model,
                            recordTurn: { turn in conversation.value.append(turn) }
                        ) {
                            continuation.yield(answer)
                        }
                        continuation.finish()
                        return
                    }
                    let offered = try await budget.offeredTags(allTags)
                    let tagLine = offered.isEmpty ? "none yet" : offered.joined(separator: ", ")
                    let pack = try await AskRetrieval.pack(
                        question: question,
                        notes: noteSnapshot,
                        now: date,
                        calendar: calendar,
                        budget: budget,
                        search: { try await self.search($0) }
                    )
                    let trimmed = try await conversation.value.trimmed(
                        fitting: pack.context, budget: budget, answerReserve: budget.contextSize / 4)
                    for try await answer in answerStream(
                        to: question,
                        conversation: trimmed,
                        notes: noteSnapshot,
                        pack: pack,
                        today: today,
                        tagLine: tagLine,
                        budget: budget,
                        recognize: recognize,
                        using: model,
                        recordTurn: { turn in conversation.value.append(turn) }
                    ) {
                        continuation.yield(answer)
                    }
                    continuation.finish()
                } catch {
                    if error is CancellationError || Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func reloadNotes() throws {
        let descriptor = FetchDescriptor<NoteRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        notes = try context.fetch(descriptor).map {
            Note($0, audioDirectory: audioDirectory, imageDirectory: imageDirectory)
        }
    }

    private static func audioDirectory(beside store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "Audio", directoryHint: .isDirectory)
    }

    private static func imageDirectory(beside store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "Images", directoryHint: .isDirectory)
    }

    private static func fileConfiguration(schema: Schema, url: URL) throws -> ModelConfiguration {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        return ModelConfiguration(schema: schema, url: url)
    }
}
