import Foundation

public enum MediaKind: String, Sendable {
    case photo, video
}

/// A photo or video kept beside the saved data. The file itself lives outside these rules.
public struct MediaItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let fileName: String
    public let kind: MediaKind
    public let addedAt: Date
    /// Nil for photos.
    public let seconds: Double?
    public let byteCount: Int

    public init(id: UUID, fileName: String, kind: MediaKind, addedAt: Date, seconds: Double?, byteCount: Int) {
        self.id = id
        self.fileName = fileName
        self.kind = kind
        self.addedAt = addedAt
        self.seconds = seconds
        self.byteCount = byteCount
    }
}

public struct ProgressEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    /// The new total, not the amount added.
    public let total: Double
    public let note: String
    public let proof: MediaItem?

    public init(id: UUID = UUID(), date: Date, total: Double, note: String = "", proof: MediaItem? = nil) {
        self.id = id
        self.date = date
        self.total = total
        self.note = note
        self.proof = proof
    }
}

public struct Goal: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    /// What is counted, such as "km". May be empty.
    public var unit: String
    public let horizon: GoalHorizon
    public let startDate: Date
    public let startValue: Double
    public let originalTarget: Double
    public var target: Double
    public var deadline: Date
    /// Where the expected line starts. See `GoalPace`.
    public var baselineDate: Date
    public var baselineValue: Double
    public private(set) var state: GoalState
    /// Oldest first.
    public private(set) var entries: [ProgressEntry]
    /// Every "why" video, oldest first. The last one is current.
    public private(set) var whys: [MediaItem]

    /// A new goal, with its line starting now.
    public init(
        id: UUID = UUID(), title: String, unit: String, horizon: GoalHorizon,
        startValue: Double, target: Double, startDate: Date, deadline: Date, why: MediaItem
    ) {
        self.init(
            id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            unit: unit.trimmingCharacters(in: .whitespacesAndNewlines), horizon: horizon,
            startDate: startDate, startValue: startValue, originalTarget: target, target: target,
            deadline: deadline, baselineDate: startDate, baselineValue: startValue,
            state: .active, entries: [], whys: [why]
        )
    }

    /// A saved goal.
    public init(
        id: UUID, title: String, unit: String, horizon: GoalHorizon, startDate: Date, startValue: Double,
        originalTarget: Double, target: Double, deadline: Date, baselineDate: Date, baselineValue: Double,
        state: GoalState, entries: [ProgressEntry], whys: [MediaItem]
    ) {
        self.id = id
        self.title = title
        self.unit = unit
        self.horizon = horizon
        self.startDate = startDate
        self.startValue = startValue
        self.originalTarget = originalTarget
        self.target = target
        self.deadline = deadline
        self.baselineDate = baselineDate
        self.baselineValue = baselineValue
        self.state = state
        self.entries = entries.sorted { $0.date < $1.date }
        self.whys = whys.sorted { $0.addedAt < $1.addedAt }
    }

    public var currentValue: Double { entries.last?.total ?? startValue }
    public var why: MediaItem? { whys.last }
    public var media: [MediaItem] { whys + entries.compactMap(\.proof) }

    public var pace: GoalPace {
        GoalPace(
            state: state, startValue: startValue, currentValue: currentValue, target: target,
            baselineDate: baselineDate, baselineValue: baselineValue, deadline: deadline
        )
    }

    public func report(at now: Date) -> PaceReport {
        PaceEngine.report(for: pace, at: now)
    }

    /// Reaching the target finishes the goal.
    public mutating func log(_ entry: ProgressEntry) {
        entries.append(entry)
        entries.sort { $0.date < $1.date }
        settle()
    }

    /// Taking back the entry that finished a goal opens it again.
    public mutating func removeEntry(_ id: ProgressEntry.ID) {
        entries.removeAll { $0.id == id }
        settle()
    }

    public mutating func addWhy(_ why: MediaItem) {
        whys.append(why)
    }

    private mutating func settle() {
        guard state != .dropped else { return }
        let isReached = target > startValue ? currentValue >= target : currentValue <= target
        state = isReached ? .achieved : .active
    }
}
