import Foundation

public enum GoalHorizon: String, Codable, Sendable {
    case month, year
}

public enum RescueChoice: String, Codable, Sendable {
    case recommit, shrink, drop
}

/// What happens to a goal when you recommit to it, shrink it or drop it.
public enum GoalRescue {
    public static func choices(earlierRecommits: Int) -> [RescueChoice] {
        earlierRecommits >= 2 ? [.shrink, .recommit, .drop] : [.recommit, .shrink, .drop]
    }

    /// Same target, with a new line from today. An overdue goal gets one more period.
    public static func recommit(
        _ goal: GoalPace, horizon: GoalHorizon, at now: Date, clock: LocalClock
    ) -> GoalPace {
        rebaselined(goal, horizon: horizon, at: now, clock: clock)
    }

    /// Nil when the target is not between today's total and the current target.
    /// Shrinking to exactly today's total finishes the goal.
    public static func shrink(
        _ goal: GoalPace, to target: Double, horizon: GoalHorizon, at now: Date, clock: LocalClock
    ) -> GoalPace? {
        guard isValidShrink(goal, to: target) else { return nil }
        var result = goal
        result.target = target
        if target == goal.currentValue {
            result.state = .achieved
            return result
        }
        return rebaselined(result, horizon: horizon, at: now, clock: clock)
    }

    public static func drop(_ goal: GoalPace) -> GoalPace {
        var result = goal
        result.state = .dropped
        return result
    }

    /// The total you are heading for, or a small step past today's total.
    /// Nil when no smaller target makes sense.
    public static func suggestedTarget(for goal: GoalPace, at now: Date) -> Double? {
        let direction: Double = goal.target > goal.startValue ? 1 : -1
        let current = goal.currentValue
        let projected = PaceEngine.report(for: goal, at: now).projectedValue.rounded()
        let step = max(1, abs(goal.target - current) * 0.1)
        let candidates = [projected, ((current + direction * step) * 10).rounded() / 10]
        return candidates.first { $0 != current && isValidShrink(goal, to: $0) }
    }

    private static func isValidShrink(_ goal: GoalPace, to target: Double) -> Bool {
        guard target.isFinite, target != goal.startValue else { return false }
        return goal.target > goal.startValue
            ? target < goal.target && target >= goal.currentValue
            : target > goal.target && target <= goal.currentValue
    }

    private static func rebaselined(
        _ goal: GoalPace, horizon: GoalHorizon, at now: Date, clock: LocalClock
    ) -> GoalPace {
        var result = goal
        if now >= goal.deadline {
            result.deadline = clock.adding(horizon == .month ? .month : .year, 1, to: now)
        }
        result.baselineDate = now
        result.baselineValue = goal.currentValue
        return result
    }
}
