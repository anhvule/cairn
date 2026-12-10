import Foundation
import SwiftData

/// Version 1 of the persisted schema. Later tickets add a new version and a
/// migration stage to `CairnMigrationPlan` instead of changing this one.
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

typealias NoteRecord = SchemaV1.NoteRecord

enum CairnMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

extension Note {
    init(_ record: NoteRecord) {
        self.init(id: record.id, text: record.text, createdAt: record.createdAt)
    }
}
