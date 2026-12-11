import Foundation
import SwiftData

/// Version 1 of the persisted schema, as shipped. Never change it: add a new
/// version and a migration stage to `CairnMigrationPlan` instead.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [NoteRecord.self] }

    @Model
    final class NoteRecord {
        @Attribute(.unique) var id: UUID
        var text: String
        var createdAt: Date

        init(id: UUID, text: String, createdAt: Date) {
            self.id = id
            self.text = text
            self.createdAt = createdAt
        }
    }
}

/// Version 2 adds Enrichment. Every new attribute has a default, so notes from
/// version 1 migrate unchanged and arrive waiting to be enriched.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [NoteRecord.self] }

    @Model
    final class NoteRecord {
        @Attribute(.unique) var id: UUID
        var text: String
        var createdAt: Date
        var title: String?
        var summary: String?
        var tags: [String] = []
        var titleEdited: Bool = false
        var tagsEdited: Bool = false
        var summaryEdited: Bool = false
        /// An `EnrichmentStatus` raw value.
        var status: String = "pending"

        init(id: UUID, text: String, createdAt: Date) {
            self.id = id
            self.text = text
            self.createdAt = createdAt
        }
    }
}

typealias NoteRecord = SchemaV2.NoteRecord

enum CairnMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}

extension Note {
    init(_ record: NoteRecord) {
        self.init(
            id: record.id,
            text: record.text,
            createdAt: record.createdAt,
            title: record.title,
            summary: record.summary,
            tags: record.tags,
            isTitleEdited: record.titleEdited,
            isSummaryEdited: record.summaryEdited,
            areTagsEdited: record.tagsEdited,
            enrichment: EnrichmentStatus(rawValue: record.status) ?? .pending
        )
    }
}
