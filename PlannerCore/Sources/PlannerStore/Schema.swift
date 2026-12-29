import Foundation
import SwiftData

/// Milestone 0. Kept unchanged, because phones may still hold a store in this shape.
public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    public static var models: [any PersistentModel.Type] { [ProofNote.self] }

    @Model
    public final class ProofNote {
        public var text: String
        public var savedAt: Date

        public init(text: String, savedAt: Date) {
            self.text = text
            self.savedAt = savedAt
        }
    }
}

/// Adds the calendar.
public enum SchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        [SchemaV1.ProofNote.self, PlannerTask.self, TaskOccurrence.self]
    }

    /// Days are saved as keys such as "2026-12-28".
    @Model
    final class PlannerTask {
        @Attribute(.unique) var taskID: UUID
        var title: String
        var notes: String
        var colorIndex: Int
        var firstDay: String
        var lastDay: String?
        /// never, daily, weekdays or weekly
        var repeatKind: String
        /// One bit for each weekday, starting with Sunday. Used only by weekly.
        var weekdayBits: Int
        var startMinute: Int
        var durationMinutes: Int
        var leadMinutes: Int?
        var detachedFromID: UUID?

        init(taskID: UUID) {
            self.taskID = taskID
            title = ""
            notes = ""
            colorIndex = 0
            firstDay = ""
            repeatKind = ""
            weekdayBits = 0
            startMinute = 0
            durationMinutes = 0
        }
    }

    /// Saved only when one day differs from the repeat rule.
    @Model
    final class TaskOccurrence {
        @Attribute(.unique) var key: String
        var taskID: UUID
        var day: String
        /// done or skipped
        var mark: String

        init(key: String, taskID: UUID, day: String, mark: String) {
            self.key = key
            self.taskID = taskID
            self.day = day
            self.mark = mark
        }
    }
}

public typealias ProofNote = SchemaV1.ProofNote

enum MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}

public enum PlannerContainer {
    /// Nil uses the app's normal place, the one milestone 0 used.
    public static func open(at url: URL? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV2.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        return try ModelContainer(for: schema, migrationPlan: MigrationPlan.self, configurations: configuration)
    }
}
