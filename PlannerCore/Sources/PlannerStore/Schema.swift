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

/// Adds goals. Entries and media point to their goal by id.
public enum SchemaV3: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    public static var models: [any PersistentModel.Type] {
        SchemaV2.models + [GoalRecord.self, ProgressRecord.self, MediaRecord.self]
    }

    @Model
    final class GoalRecord {
        @Attribute(.unique) var goalID: UUID
        var title: String
        var unit: String
        /// month or year
        var horizon: String
        var startDate: Date
        var startValue: Double
        var originalTarget: Double
        var target: Double
        var deadline: Date
        var baselineDate: Date
        var baselineValue: Double
        /// active, achieved or dropped
        var state: String

        init(goalID: UUID) {
            self.goalID = goalID
            title = ""
            unit = ""
            horizon = ""
            startDate = .distantPast
            startValue = 0
            originalTarget = 0
            target = 0
            deadline = .distantPast
            baselineDate = .distantPast
            baselineValue = 0
            state = ""
        }
    }

    @Model
    final class ProgressRecord {
        @Attribute(.unique) var entryID: UUID
        var goalID: UUID
        var date: Date
        var total: Double
        var note: String

        init(entryID: UUID, goalID: UUID, date: Date, total: Double, note: String) {
            self.entryID = entryID
            self.goalID = goalID
            self.date = date
            self.total = total
            self.note = note
        }
    }

    /// The file itself is in the app's media folder.
    @Model
    final class MediaRecord {
        @Attribute(.unique) var mediaID: UUID
        var goalID: UUID
        /// The entry it proves. Nil for a why video.
        var entryID: UUID?
        var fileName: String
        /// photo or video
        var kind: String
        var addedAt: Date
        var seconds: Double?
        var byteCount: Int

        init(
            mediaID: UUID, goalID: UUID, entryID: UUID?, fileName: String, kind: String,
            addedAt: Date, seconds: Double?, byteCount: Int
        ) {
            self.mediaID = mediaID
            self.goalID = goalID
            self.entryID = entryID
            self.fileName = fileName
            self.kind = kind
            self.addedAt = addedAt
            self.seconds = seconds
            self.byteCount = byteCount
        }
    }
}

/// Adds what you decided when a goal was behind.
public enum SchemaV4: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    public static var models: [any PersistentModel.Type] { SchemaV3.models + [DecisionRecord.self] }

    @Model
    final class DecisionRecord {
        @Attribute(.unique) var decisionID: UUID
        var goalID: UUID
        var date: Date
        /// recommit, shrink or drop
        var choice: String
        var note: String
        var oldTarget: Double
        var newTarget: Double
        var daysBehind: Double

        init(
            decisionID: UUID, goalID: UUID, date: Date, choice: String, note: String,
            oldTarget: Double, newTarget: Double, daysBehind: Double
        ) {
            self.decisionID = decisionID
            self.goalID = goalID
            self.date = date
            self.choice = choice
            self.note = note
            self.oldTarget = oldTarget
            self.newTarget = newTarget
            self.daysBehind = daysBehind
        }
    }
}

public typealias ProofNote = SchemaV1.ProofNote

enum MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        ]
    }
}

public enum PlannerContainer {
    /// Where SwiftData keeps the app's own store.
    public static var storeURL: URL { URL.applicationSupportDirectory.appending(path: "default.store") }

    /// Nil uses the app's normal place, the one milestone 0 used.
    public static func open(at url: URL? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV4.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        return try ModelContainer(for: schema, migrationPlan: MigrationPlan.self, configurations: configuration)
    }
}
