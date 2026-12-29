import Foundation
@testable import PlannerCore

let newYork = LocalClock(timeZone: TimeZone(identifier: "America/New_York")!)
let utc = LocalClock(timeZone: TimeZone(identifier: "UTC")!)
let epoch = Date(timeIntervalSince1970: 0)

func day(_ key: String) -> Day { Day(key: key)! }
func after(_ days: Double) -> Date { epoch.addingTimeInterval(days * 86_400) }

/// 0 to 100 over 30 days unless told otherwise.
func goal(
    start: Double = 0, current: Double = 0, target: Double = 100,
    baseline: Double = 0, baselineValue: Double? = nil, deadline: Double = 30
) -> GoalPace {
    GoalPace(
        startValue: start, currentValue: current, target: target,
        baselineDate: after(baseline), baselineValue: baselineValue ?? start, deadline: after(deadline)
    )
}
