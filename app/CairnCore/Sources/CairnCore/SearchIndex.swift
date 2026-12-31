import Foundation
import SwiftData

@MainActor
final class SearchIndex {
    struct Row {
        let noteID: Note.ID
        let passage: String
        let vector: [Float]
    }

    private let context: ModelContext
    /// Nil when there is none to use; search then matches words only.
    private var embedder: (any Embedder)?
    private var rows: [Row] = []
    /// The one task working through `waiting`, if any.
    private var indexing: Task<Void, Never>?
    private var waiting: [Note] = []

    init(context: ModelContext, embedder: (any Embedder)?) throws {
        self.context = context
        self.embedder = embedder
        try loadFromStore()
    }

    private func uses(_ other: (any Embedder)?) -> Bool {
        other?.id == embedder?.id && other?.version == embedder?.version
    }

    /// Rebuilds every vector when the embedder identity changes.
    func replaceEmbedder(_ embedder: (any Embedder)?, notes: [Note]) {
        guard !uses(embedder) else { return }
        // The running task waits for the old embedder, which may take long.
        // What it still brings back is thrown away in `index(note:)`.
        indexing?.cancel()
        indexing = nil
        self.embedder = embedder
        deleteAllChunks()
        rows = []
        waiting = []
        scheduleIndex(notes: notes)
    }

    /// Queues notes behind those already waiting, so that a capture during a
    /// full re-index doesn't cut it short.
    func scheduleIndex(notes: [Note]) {
        // An older copy of the same note would be embedded for nothing.
        let ids = Set(notes.map(\.id))
        waiting.removeAll { ids.contains($0.id) }
        waiting += notes
        guard indexing == nil else { return }
        indexing = Task { [weak self] in
            while !Task.isCancelled, let note = self?.nextWaiting() { await self?.index(note: note) }
            // A cancelled task has been replaced: `indexing` is the newer one.
            if !Task.isCancelled { self?.indexing = nil }
        }
    }

    private func nextWaiting() -> Note? {
        waiting.isEmpty ? nil : waiting.removeFirst()
    }

    func index(notes: [Note]) async {
        for note in notes where !note.text.isEmpty {
            await index(note: note)
        }
    }

    func index(note: Note) async {
        let pieces = note.text.isEmpty ? [] : NoteChunker.chunks(in: note.text)
        // Vectors of words no longer in the note go now. The others stay until
        // there are new ones: there may be no embedder to make them, or it may fail.
        if Set(storedPassages(of: note.id)) != Set(pieces) { remove(noteID: note.id) }
        // The note may have been deleted while it was queued.
        guard let embedder, !pieces.isEmpty, isStored(note.id) else { return }
        do {
            let vectors = try await embedder.embed(pieces)
            // Meanwhile the embedder may have been switched, the note deleted, or
            // another run may have indexed it.
            guard uses(embedder), isStored(note.id) else { return }
            remove(noteID: note.id)
            for (passage, vector) in zip(pieces, vectors) {
                let record = ChunkRecord(
                    id: UUID(),
                    noteID: note.id,
                    passage: passage,
                    vector: EmbeddingData.encode(vector),
                    embedderID: embedder.id,
                    embedderVersion: embedder.version
                )
                context.insert(record)
                rows.append(Row(noteID: note.id, passage: passage, vector: vector))
            }
            try context.save()
        } catch {
            context.rollback()
        }
    }

    func remove(noteID: Note.ID) {
        rows.removeAll { $0.noteID == noteID }
        let descriptor = FetchDescriptor<ChunkRecord>(predicate: #Predicate { $0.noteID == noteID })
        if let stored = try? context.fetch(descriptor) {
            stored.forEach { context.delete($0) }
            try? context.save()
        }
    }

    private func storedPassages(of noteID: Note.ID) -> [String] {
        let descriptor = FetchDescriptor<ChunkRecord>(predicate: #Predicate { $0.noteID == noteID })
        return ((try? context.fetch(descriptor)) ?? []).map(\.passage)
    }

    private func isStored(_ id: Note.ID) -> Bool {
        let descriptor = FetchDescriptor<NoteRecord>(predicate: #Predicate { $0.id == id })
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    func search(
        _ query: String,
        notes: [Note],
        limit: Int
    ) async throws -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if let embedder, !rows.isEmpty {
            let vector = try await embedder.embed([trimmed]).first ?? []
            var hits: [(Note, String, Float)] = []
            let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
            for row in rows {
                guard let note = byID[row.noteID] else { continue }
                let score = VectorMath.cosine(vector, row.vector)
                guard score > 0 else { continue }
                if let index = hits.firstIndex(where: { $0.0.id == note.id }) {
                    if score > hits[index].2 { hits[index] = (note, row.passage, score) }
                } else {
                    hits.append((note, row.passage, score))
                }
            }
            if !hits.isEmpty {
                return hits.sorted { $0.2 > $1.2 }.prefix(limit).map {
                    SearchResult(note: $0.0, passage: $0.1, score: $0.2)
                }
            }
        }
        return KeywordSearch.rank(notes: notes, query: trimmed, limit: limit)
    }

    private func loadFromStore() throws {
        guard let embedder else { return }
        let descriptor = FetchDescriptor<ChunkRecord>()
        let stored = try context.fetch(descriptor)
        guard let first = stored.first else { return }
        guard first.embedderID == embedder.id, first.embedderVersion == embedder.version else {
            stored.forEach { context.delete($0) }
            try context.save()
            return
        }
        rows = stored.compactMap { record in
            guard let vector = EmbeddingData.decode(record.vector, dimension: embedder.dimension) else { return nil }
            return Row(noteID: record.noteID, passage: record.passage, vector: vector)
        }
    }

    private func deleteAllChunks() {
        let descriptor = FetchDescriptor<ChunkRecord>()
        if let stored = try? context.fetch(descriptor) {
            stored.forEach { context.delete($0) }
            try? context.save()
        }
    }
}