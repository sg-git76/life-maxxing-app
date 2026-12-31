import Foundation
import PlannerCore

/// Remembers when the last backup was made, so the app can say when the next one is due.
enum BackupLog {
    private static let lastKey = "lastBackup"
    private static let firstSeenKey = "backupFirstOffered"
    private static let daysBetween: TimeInterval = 14 * 86_400

    static var lastBackup: Date? {
        UserDefaults.standard.object(forKey: lastKey) as? Date
    }

    static func record(_ date: Date) {
        UserDefaults.standard.set(max(date, lastBackup ?? date), forKey: lastKey)
    }

    /// Two weeks after the last backup, or a day after there was first something to back up.
    static func dueDate(for state: PlannerState) -> Date? {
        guard !state.tasks.isEmpty || !state.goals.isEmpty else { return nil }
        if let lastBackup { return lastBackup.addingTimeInterval(daysBetween) }
        let defaults = UserDefaults.standard
        if let first = defaults.object(forKey: firstSeenKey) as? Date { return first.addingTimeInterval(86_400) }
        defaults.set(Date(), forKey: firstSeenKey)
        return Date().addingTimeInterval(86_400)
    }
}
