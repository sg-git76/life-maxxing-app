import PlannerCore
import SwiftUI

struct TaskColor {
    let name: String
    let fill: Color
    let ink: Color

    static let all = [
        TaskColor("Blue", fill: (0xCFE0FF, 0x274A92), ink: (0x0D316F, 0xE6EEFF)),
        TaskColor("Coral", fill: (0xFFD6CC, 0x853A29), ink: (0x742110, 0xFFE9E3)),
        TaskColor("Green", fill: (0xCDEBD7, 0x235C3D), ink: (0x0E4A2A, 0xE2F7EA)),
        TaskColor("Yellow", fill: (0xFFE59A, 0x6E5210), ink: (0x574000, 0xFFF1C9)),
        TaskColor("Pink", fill: (0xEED4EE, 0x653A68), ink: (0x592059, 0xFBE8FB)),
    ]

    static func at(_ index: Int) -> TaskColor {
        all.indices.contains(index) ? all[index] : all[0]
    }

    private init(_ name: String, fill: (UInt32, UInt32), ink: (UInt32, UInt32)) {
        self.name = name
        self.fill = Self.color(light: fill.0, dark: fill.1)
        self.ink = Self.color(light: ink.0, dark: ink.1)
    }

    private static func color(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1
            )
        })
    }
}

extension LocalClock {
    /// Formats a wall-clock time. Uses a day with no clock change, so 2:30 always shows as 2:30.
    func timeText(_ minute: Int) -> String {
        date(Self.plainDay, minute: minute).formatted(date: .omitted, time: .shortened)
    }

    static let plainDay = Day(year: 2026, month: 1, day: 15)!

    func text(_ day: Day, _ style: Date.FormatStyle) -> String {
        date(day, minute: 720).formatted(style)
    }
}

extension Weekday {
    static var first: Weekday { Weekday(rawValue: Calendar.current.firstWeekday - 1) ?? .sunday }
    static var inDisplayOrder: [Weekday] { (0..<7).map { first.adding($0) } }

    var letter: String { Calendar.current.veryShortStandaloneWeekdaySymbols[rawValue] }
    var name: String { Calendar.current.standaloneWeekdaySymbols[rawValue] }
}

extension EditScope {
    var label: String {
        switch self {
        case .onlyThisDay: return "Only this day"
        case .thisAndFollowing: return "This and following days"
        case .all: return "Every day in the series"
        }
    }
}
