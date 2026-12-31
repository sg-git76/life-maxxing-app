import Foundation

public enum MediaKind: String, Codable, Sendable {
    case photo, video
}

/// A photo or video kept beside the saved data. The file itself lives outside these rules.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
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

public struct ProgressEntry: Identifiable, Hashable, Codable, Sendable {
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

/// What you chose when the goal was behind, in your own words.
public struct GoalDecision: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let date: Date
    public let choice: RescueChoice
    public let note: String
    public let oldTarget: Double
    public let newTarget: Double
    public let daysBehind: Double

    public init(
        id: UUID = UUID(), date: Date, choice: RescueChoice, note: String,
        oldTarget: Double, newTarget: Double, daysBehind: Double
    ) {
        self.id = id
        self.date = date
        self.choice = choice
        self.note = note
        self.oldTarget = oldTarget
        self.newTarget = newTarget
        self.daysBehind = daysBehind
    }
}

public struct Goal: Identifiable, Hashable, Codable, Sendable {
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
    /// Oldest first.
    public private(set) var decisions: [GoalDecision]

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
            state: .active, entries: [], whys: [why], decisions: []
        )
    }

    /// A saved goal.
    public init(
        id: UUID, title: String, unit: String, horizon: GoalHorizon, startDate: Date, startValue: Double,
        originalTarget: Double, target: Double, deadline: Date, baselineDate: Date, baselineValue: Double,
        state: GoalState, entries: [ProgressEntry], whys: [MediaItem], decisions: [GoalDecision]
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
        self.decisions = decisions.sorted { $0.date < $1.date }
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

    /// Takes photos and videos off the goal. Progress keeps its numbers, and the current why always stays.
    public mutating func removeMedia(_ ids: Set<MediaItem.ID>) {
        let current = why?.id
        whys.removeAll { ids.contains($0.id) && $0.id != current }
        entries = entries.map { entry in
            guard let proof = entry.proof, ids.contains(proof.id) else { return entry }
            return ProgressEntry(id: entry.id, date: entry.date, total: entry.total, note: entry.note)
        }
    }

    public var rescueChoices: [RescueChoice] {
        GoalRescue.choices(earlierRecommits: decisions.filter { $0.choice == .recommit }.count)
    }

    /// Applies the choice and keeps a record of it. `newTarget` is only for shrinking.
    /// Returns false, changing nothing, when the new target is not allowed.
    public mutating func decide(
        _ choice: RescueChoice, note: String, newTarget: Double? = nil, at now: Date, clock: LocalClock
    ) -> Bool {
        let old = pace
        var new: GoalPace
        switch choice {
        case .recommit:
            new = GoalRescue.recommit(old, horizon: horizon, at: now, clock: clock)
        case .shrink:
            guard let newTarget, let smaller = GoalRescue.shrink(
                old, to: newTarget, horizon: horizon, at: now, clock: clock
            ) else { return false }
            new = smaller
        case .drop:
            new = GoalRescue.drop(old)
        }
        if new.deadline != old.deadline {
            // Like the first deadline, a new one includes its whole day.
            new.deadline = clock.date(clock.day(of: new.deadline), minute: 1_439)
        }
        decisions.append(GoalDecision(
            date: now, choice: choice, note: note, oldTarget: old.target, newTarget: new.target,
            daysBehind: report(at: now).daysBehind
        ))
        target = new.target
        deadline = new.deadline
        baselineDate = new.baselineDate
        baselineValue = new.baselineValue
        state = new.state
        return true
    }

    private mutating func settle() {
        guard state != .dropped else { return }
        let isReached = target > startValue ? currentValue >= target : currentValue <= target
        state = isReached ? .achieved : .active
    }
}
