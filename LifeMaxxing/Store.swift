import Foundation
import SwiftData

/// Versioned from the first build so later versions can migrate saved data.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [ProofNote.self] }

    @Model
    final class ProofNote {
        var text: String
        var savedAt: Date

        init(text: String, savedAt: Date) {
            self.text = text
            self.savedAt = savedAt
        }
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

typealias ProofNote = SchemaV1.ProofNote
