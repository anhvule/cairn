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

/// Version 3 adds voice notes. Notes from version 2 migrate unchanged, as
/// notes without audio.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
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
        /// The audio's name in the store's audio directory. Not a full path:
        /// the app's container moves between installs.
        var audioFile: String?
        /// A `TranscriptionStatus` raw value.
        var transcriptionStatus: String?
        var textEdited: Bool = false

        init(id: UUID, text: String, createdAt: Date) {
            self.id = id
            self.text = text
            self.createdAt = createdAt
        }
    }
}

/// Version 4 adds semantic-search chunks and photo notes. Notes from version 3
/// migrate unchanged, without chunks or an image until they are indexed or captured.
enum SchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] { [NoteRecord.self, ChunkRecord.self] }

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
        var audioFile: String?
        var transcriptionStatus: String?
        /// The image's name in the store's image directory.
        var imageFile: String?
        /// An `OCRStatus` raw value.
        var ocrStatus: String?
        var textEdited: Bool = false

        init(id: UUID, text: String, createdAt: Date) {
            self.id = id
            self.text = text
            self.createdAt = createdAt
        }
    }

    @Model
    final class ChunkRecord {
        @Attribute(.unique) var id: UUID
        var noteID: UUID
        var passage: String
        var vector: Data
        var embedderID: String
        var embedderVersion: String

        init(
            id: UUID,
            noteID: UUID,
            passage: String,
            vector: Data,
            embedderID: String,
            embedderVersion: String
        ) {
            self.id = id
            self.noteID = noteID
            self.passage = passage
            self.vector = vector
            self.embedderID = embedderID
            self.embedderVersion = embedderVersion
        }
    }
}

typealias NoteRecord = SchemaV4.NoteRecord
typealias ChunkRecord = SchemaV4.ChunkRecord

enum CairnMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self]
    }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        ]
    }
}

extension Note {
    init(_ record: NoteRecord, audioDirectory: URL, imageDirectory: URL) {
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
            enrichment: EnrichmentStatus(rawValue: record.status) ?? .pending,
            audioURL: record.audioFile.map {
                audioDirectory.appending(path: $0, directoryHint: .notDirectory)
            },
            transcription: record.transcriptionStatus.flatMap(TranscriptionStatus.init),
            imageURL: record.imageFile.map {
                imageDirectory.appending(path: $0, directoryHint: .notDirectory)
            },
            ocr: record.ocrStatus.flatMap(OCRStatus.init),
            isTextEdited: record.textEdited
        )
    }
}