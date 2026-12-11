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
    @ObservationIgnored private let model: any LanguageModel
    @ObservationIgnored private let currentAvailability: @MainActor () -> ModelAvailability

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
    ///   - model: the language model behind the AI features.
    ///   - availability: reports whether that model can be used.
    public init(
        storage: Storage = .onDisk,
        now: @escaping () -> Date = Date.init,
        model: any LanguageModel = SystemLanguageModel.default,
        availability: @escaping @MainActor () -> ModelAvailability = { .system }
    ) throws {
        self.model = model
        self.currentAvailability = availability
        self.availability = availability()
        let schema = Schema(versionedSchema: SchemaV1.self)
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
    }

    /// Capture: saves a text note immediately and returns it.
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
        return note
    }

    /// Reads the model's availability again.
    public func refreshAvailability() {
        let latest = currentAvailability()
        // Assigning an equal value would still redraw every observer.
        if latest != availability {
            availability = latest
        }
    }

    /// Keeps `availability` current until the surrounding task is cancelled, so
    /// AI features turn on (or off) without a relaunch.
    public func monitorAvailability(every interval: Duration = .seconds(2)) async {
        while !Task.isCancelled {
            refreshAvailability()
            try? await Task.sleep(for: interval)
        }
    }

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
