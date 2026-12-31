@testable import CairnCore
import Foundation
import SwiftData
import Testing

/// Reaches inside CairnCore on purpose: the public API can't write an old store.
@MainActor
@Suite("Schema migration")
struct MigrationTests {
    @Test("Notes saved by version 1 survive, waiting to be enriched")
    func v1ToV2() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Cairn.store")
        let id = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            context.insert(SchemaV1.NoteRecord(id: id, text: "Old note", createdAt: createdAt))
            try context.save()
        }

        let engine = try CairnEngine(
            storage: .file(url),
            model: ScriptedModel(.text([])),
            availability: { .appleIntelligenceOff },
            contextBudget: .words(4096)
        )

        #expect(engine.notes == [Note(id: id, text: "Old note", createdAt: createdAt)])
    }

    @Test("Notes saved by version 2 keep their Enrichment, as notes without audio")
    func v2ToV4() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Cairn.store")
        let id = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let record = SchemaV2.NoteRecord(id: id, text: "Old note", createdAt: createdAt)
            record.title = "Mine"
            record.titleEdited = true
            record.tags = ["work"]
            record.status = "done"
            context.insert(record)
            try context.save()
        }

        let engine = try CairnEngine(
            storage: .file(url),
            model: ScriptedModel(.text([])),
            availability: { .appleIntelligenceOff },
            contextBudget: .words(4096)
        )

        #expect(engine.notes == [Note(
            id: id, text: "Old note", createdAt: createdAt, title: "Mine", tags: ["work"],
            isTitleEdited: true, enrichment: .done)])
    }

    @Test("Notes saved by version 3 open under version 4 with chunk storage and no image")
    func v3ToV4() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Cairn.store")
        let id = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_950_000_000)
        do {
            let schema = Schema(versionedSchema: SchemaV3.self)
            let container = try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let record = SchemaV3.NoteRecord(id: id, text: "Heard words", createdAt: createdAt)
            record.audioFile = "clip.m4a"
            record.transcriptionStatus = "done"
            record.status = "done"
            context.insert(record)
            try context.save()
        }

        let engine = try CairnEngine(
            storage: .file(url),
            model: ScriptedModel(.text([])),
            availability: { .appleIntelligenceOff },
            contextBudget: .words(4096),
            embedder: { FakeEmbedder() }
        )

        #expect(engine.notes.count == 1)
        #expect(engine.notes.first?.id == id)
        #expect(engine.notes.first?.text == "Heard words")
        #expect(engine.notes.first?.imageURL == nil)
        #expect(engine.notes.first?.audioURL != nil)
        #expect(engine.notes.first?.enrichment == .done)
    }
}