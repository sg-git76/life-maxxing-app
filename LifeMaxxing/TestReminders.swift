import Foundation
import UserNotifications

enum TestReminders {
    static let oneMinuteID = "proof.one-minute"
    static let afterExpiryID = "proof.after-expiry"

    enum Failure: LocalizedError {
        case notAllowed
        var errorDescription: String? {
            "Notifications are off. Turn them on in Settings › Apps › Life-Maxxing › Notifications."
        }
    }

    static func schedule(id: String, title: String, body: String, at date: Date) async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
            throw Failure.notAllowed
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let seconds = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        // Reusing an identifier replaces the earlier request.
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func pendingIDs() async -> Set<String> {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return Set(requests.map(\.identifier))
    }
}
