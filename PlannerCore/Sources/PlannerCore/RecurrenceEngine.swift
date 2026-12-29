import Foundation

public enum RepeatRule: Hashable, Codable, Sendable {
    case never
    case daily
    case weekdays
    case weekly(on: Set<Weekday>)
}

public struct Recurrence: Hashable, Codable, Sendable {
    public var firstDay: Day
    public var rule: RepeatRule
    /// The last day it may occur, included. Nil means it never ends.
    public var lastDay: Day?

    public init(firstDay: Day, rule: RepeatRule, lastDay: Day? = nil) {
        self.firstDay = firstDay
        self.rule = rule
        self.lastDay = lastDay
    }
}

public enum RecurrenceEngine {
    public static func occurs(_ recurrence: Recurrence, on day: Day) -> Bool {
        guard day >= recurrence.firstDay else { return false }
        if let lastDay = recurrence.lastDay, day > lastDay { return false }
        switch recurrence.rule {
        case .never: return day == recurrence.firstDay
        case .daily: return true
        case .weekdays: return !day.weekday.isWeekend
        case .weekly(let weekdays): return weekdays.contains(day.weekday)
        }
    }

    public static func days(for recurrence: Recurrence, from start: Day, count: Int) -> [Day] {
        (0..<max(0, count)).map(start.adding).filter { occurs(recurrence, on: $0) }
    }

    /// Every repeat rule comes round within a week, so seven days are enough to look.
    public static func firstDay(for recurrence: Recurrence, onOrAfter day: Day) -> Day? {
        days(for: recurrence, from: max(day, recurrence.firstDay), count: 7).first
    }
}
