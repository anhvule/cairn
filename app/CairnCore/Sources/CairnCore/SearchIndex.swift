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
    private var indexing: Task<Void, Never>?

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
        self.embedder = embedder
        deleteAllChunks()
        rows = []
        scheduleIndex(notes: notes)
    }

    func scheduleIndex(notes: [Note]) {
        indexing?.cancel()
        indexing = Task { [weak self] in
            await self?.index(notes: notes)
        }
    }

    func index(notes: [Note]) async {
        for note in notes where !note.text.isEmpty {
            await index(note: note)
        }
    }

    func index(note: Note) async {
        remove(noteID: note.id)
        let pieces = NoteChunker.chunks(in: note.text)
        guard let embedder, !note.text.isEmpty, !pieces.isEmpty else { return }
        do {
            let vectors = try await embedder.embed(pieces)
            // Meanwhile the embedder may have been switched, or another run may
            // have indexed this note.
            guard uses(embedder) else { return }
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