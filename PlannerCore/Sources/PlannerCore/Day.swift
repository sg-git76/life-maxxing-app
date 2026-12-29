import Foundation

public enum Weekday: Int, CaseIterable, Codable, Sendable {
    case sunday, monday, tuesday, wednesday, thursday, friday, saturday

    public var isWeekend: Bool { self == .saturday || self == .sunday }

    public func adding(_ days: Int) -> Weekday {
        Weekday(rawValue: ((rawValue + days) % 7 + 7) % 7)!
    }
}

/// A calendar date with no time or time zone, so clock changes cannot shift it.
public struct Day: Hashable, Comparable, Sendable {
    /// Days since 1 January 1970.
    public let number: Int

    public init(number: Int) {
        self.number = number
    }

    /// Nil when the date does not exist, such as 30 February.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let candidate = Day(number: Self.number(year: year, month: month, day: day))
        guard candidate.parts == (year, month, day) else { return nil }
        self = candidate
    }

    /// Reads a stored key such as "2026-12-28".
    public init?(key: String) {
        let pieces = key.split(separator: "-", omittingEmptySubsequences: false)
        guard pieces.count == 3,
              let year = Int(pieces[0]), let month = Int(pieces[1]), let day = Int(pieces[2]),
              let value = Day(year: year, month: month, day: day),
              value.key == key else { return nil }
        self = value
    }

    public var key: String {
        let (year, month, day) = parts
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var weekday: Weekday {
        // 1 January 1970 was a Thursday.
        Weekday(rawValue: ((number + 4) % 7 + 7) % 7)!
    }

    public func adding(_ days: Int) -> Day {
        Day(number: number + days)
    }

    public func startOfWeek(firstWeekday: Weekday) -> Day {
        adding(-((weekday.rawValue - firstWeekday.rawValue + 7) % 7))
    }

    public static func < (lhs: Day, rhs: Day) -> Bool {
        lhs.number < rhs.number
    }

    // Gregorian conversion using 400-year eras of 146,097 days, with years that
    // start in March so the leap day falls last.
    private static func number(year: Int, month: Int, day: Int) -> Int {
        let shifted = month <= 2 ? year - 1 : year
        let era = (shifted >= 0 ? shifted : shifted - 399) / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    public var parts: (year: Int, month: Int, day: Int) {
        let shifted = number + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}

extension Day: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let key = try container.decode(String.self)
        guard let day = Day(key: key) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid day: \(key)")
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }
}

/// Converts between days, wall-clock minutes and real moments in one time zone.
/// Always Gregorian, whatever calendar the phone displays.
public struct LocalClock: Sendable {
    private let calendar: Calendar

    public init(timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
    }

    public func day(of date: Date) -> Day {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return Day(year: parts.year!, month: parts.month!, day: parts.day!)!
    }

    /// A time skipped by a clock change moves forward to one that exists.
    public func date(_ day: Day, minute: Int) -> Date {
        let (year, month, dayOfMonth) = day.parts
        return calendar.date(from: DateComponents(
            year: year, month: month, day: dayOfMonth, hour: minute / 60, minute: minute % 60
        ))!
    }

    /// Minutes after midnight on the wall clock.
    public func minute(of date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }

    func adding(_ component: Calendar.Component, _ value: Int, to date: Date) -> Date {
        calendar.date(byAdding: component, value: value, to: date)!
    }
}
