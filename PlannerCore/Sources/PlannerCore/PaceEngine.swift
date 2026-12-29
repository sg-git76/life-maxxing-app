import Foundation

public enum GoalState: String, Codable, Sendable {
    case active, achieved, dropped
}

/// The numbers that decide whether a goal is on pace.
public struct GoalPace: Equatable, Sendable {
    public var state: GoalState
    public var startValue: Double
    public var currentValue: Double
    public var target: Double
    /// Where the expected line starts. Recommitting or shrinking moves it to today.
    public var baselineDate: Date
    public var baselineValue: Double
    public var deadline: Date

    public init(
        state: GoalState = .active, startValue: Double, currentValue: Double, target: Double,
        baselineDate: Date, baselineValue: Double, deadline: Date
    ) {
        self.state = state
        self.startValue = startValue
        self.currentValue = currentValue
        self.target = target
        self.baselineDate = baselineDate
        self.baselineValue = baselineValue
        self.deadline = deadline
    }
}

public enum PaceStatus: String, Sendable {
    case onTrack, slipping, behind, overdue, achieved, dropped

    public var needsDecision: Bool { self == .behind || self == .overdue }
}

public struct PaceReport: Equatable, Sendable {
    public let status: PaceStatus
    public let expectedValue: Double
    /// Progress from the original start to the target, from 0 to 1.
    public let completion: Double
    public let expectedCompletion: Double
    public let daysBehind: Double
    /// When the goal falls behind if nothing more is logged. Nil once finished.
    public let behindDate: Date?
    /// The total it is heading for at the current rate.
    public let projectedValue: Double
    public let daysLeft: Int
    public let neededPerWeek: Double
}

public enum PaceEngine {
    public static let behindFraction = 0.15
    public static let maximumDaysBehind = 21.0

    static let secondsPerDay = 86_400.0
    /// Absorbs rounding, so the status flips exactly at the limit.
    private static let tolerance = 1e-9

    public static func report(for goal: GoalPace, at now: Date) -> PaceReport {
        let period = max(goal.deadline.timeIntervalSince(goal.baselineDate), 1)
        let span = goal.target - goal.baselineValue
        let progress = span == 0 ? 1 : (goal.currentValue - goal.baselineValue) / span
        let elapsed = clamp(now.timeIntervalSince(goal.baselineDate) / period)
        let limit = min(behindFraction, maximumDaysBehind * secondsPerDay / period)
        let gap = elapsed - progress

        let expected = goal.baselineValue + span * elapsed
        let whole = goal.target - goal.startValue
        let secondsLeft = goal.deadline.timeIntervalSince(now)

        return PaceReport(
            status: status(goal, now: now, progress: progress, gap: gap, limit: limit),
            expectedValue: expected,
            completion: whole == 0 ? 1 : clamp((goal.currentValue - goal.startValue) / whole),
            expectedCompletion: whole == 0 ? 1 : clamp((expected - goal.startValue) / whole),
            daysBehind: max(0, gap * period / secondsPerDay),
            behindDate: goal.state != .active || progress >= 1 ? nil : min(
                goal.baselineDate.addingTimeInterval(max(0, progress + limit) * period), goal.deadline
            ),
            projectedValue: elapsed > 0
                ? goal.baselineValue + (goal.currentValue - goal.baselineValue) / elapsed
                : goal.currentValue,
            daysLeft: max(0, Int((secondsLeft / secondsPerDay).rounded(.up))),
            // In the last day, ask for what is left rather than a huge weekly rate.
            neededPerWeek: (goal.target - goal.currentValue) / max(secondsLeft / (7 * secondsPerDay), 1.0 / 7)
        )
    }

    private static func status(
        _ goal: GoalPace, now: Date, progress: Double, gap: Double, limit: Double
    ) -> PaceStatus {
        switch goal.state {
        case .achieved: return .achieved
        case .dropped: return .dropped
        case .active: break
        }
        if progress >= 1 { return .achieved }
        if now >= goal.deadline { return .overdue }
        if gap >= limit - tolerance { return .behind }
        if gap >= limit / 3 - tolerance { return .slipping }
        return .onTrack
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
