import Foundation
import Observation
import PlannerCore
import UIKit
import UserNotifications

/// Keeps the reminders waiting in iOS in step with the planner.
@MainActor
@Observable
final class ReminderScheduler {
    static let taskCategory = "task"
    static let goalCategory = "goal"
    static let whyAction = "why"
    static let doneAction = "done"
    static let snoozeAction = "snooze"
    private static let snoozeSeconds: TimeInterval = 600
    /// Requests with other names, such as the install test's, are left alone.
    private static let managedPrefixes = ["task.", "snooze.", "goal.", "upkeep."]

    private(set) var plan: ReminderPlan?
    private(set) var authorization: UNAuthorizationStatus?
    private(set) var errorMessage: String?

    private let model: PlannerModel
    private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var needsSync = false
    @ObservationIgnored private var running: Task<Void, Never>?

    init(model: PlannerModel) {
        self.model = model
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.taskCategory,
                actions: [
                    UNNotificationAction(identifier: Self.doneAction, title: "Done"),
                    UNNotificationAction(identifier: Self.snoozeAction, title: "Snooze 10 min"),
                ],
                intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: Self.goalCategory,
                actions: [
                    UNNotificationAction(identifier: Self.whyAction, title: "Watch my why", options: [.foreground]),
                ],
                intentIdentifiers: []
            ),
        ])
    }

    var isAllowed: Bool {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    /// Returns once iOS has the latest plan. Calls that overlap share one pass at a time.
    func sync() async {
        needsSync = true
        if let running {
            await running.value
            return
        }
        let task = Task {
            while needsSync {
                needsSync = false
                await syncOnce()
            }
            running = nil
        }
        running = task
        await task.value
    }

    private func syncOnce() async {
        authorization = await center.notificationSettings().authorizationStatus
        let pending = await center.pendingNotificationRequests()

        let state = model.state
        let clock = model.clock
        let plan = ReminderPlanner.plan(
            tasks: state.tasks.values.map {
                TaskReminderInput(
                    id: $0.id, title: $0.title, recurrence: $0.recurrence,
                    startMinute: $0.startMinute, leadMinutes: $0.leadMinutes
                )
            },
            finishedOrSkipped: Set(state.marks.keys),
            snoozes: pending.compactMap { snooze(from: $0, state: state) },
            goals: state.goals.values.filter { $0.state == .active }.map {
                GoalReminderInput(id: $0.id, title: $0.title, pace: $0.pace)
            },
            signatureEnds: SigningInfo.expirationDate(),
            backupDue: BackupLog.dueDate(for: state),
            now: Date(),
            clock: clock
        )
        self.plan = plan

        if authorization == .notDetermined {
            // Ask only once there is something to remind about, and only while the app is on screen.
            let hasReminder = state.tasks.values.contains { $0.leadMinutes != nil }
                || state.goals.values.contains { $0.state == .active }
            guard hasReminder, UIApplication.shared.applicationState == .active else { return }
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                needsSync = true
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }
        guard isAllowed else { return }

        let wanted = plan.reminders.map { request(for: $0, state: state, clock: clock) }
        let wantedIDs = Set(wanted.map(\.identifier))
        let managed = pending.filter { request in
            Self.managedPrefixes.contains { request.identifier.hasPrefix($0) }
        }
        // Remove first, so the total never passes the limit.
        center.removePendingNotificationRequests(
            withIdentifiers: managed.map(\.identifier).filter { !wantedIDs.contains($0) }
        )
        let existing = Dictionary(managed.map { ($0.identifier, $0) }, uniquingKeysWith: { _, last in last })
        var failure: String?
        for request in wanted {
            if let old = existing[request.identifier], Self.isSame(old, request) { continue }
            do {
                try await center.add(request)
            } catch {
                failure = error.localizedDescription
            }
        }
        errorMessage = failure

        // A finished or moved task, or a goal back on pace, should not keep its old notification on screen.
        let settled = await center.deliveredNotifications().filter { notification in
            let content = notification.request.content
            if let key = Self.occurrence(in: content) { return state.marks[key] != nil }
            if let id = Self.goal(in: content) {
                return state.goals[id]?.report(at: Date()).status.needsDecision != true
            }
            return false
        }
        center.removeDeliveredNotifications(withIdentifiers: settled.map(\.request.identifier))
    }

    // MARK: Buttons on the notification

    func handle(_ response: UNNotificationResponse) async {
        let content = response.notification.request.content
        if response.notification.request.identifier == "upkeep.backup" {
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier { model.requestsBackup = true }
            return
        }
        if let id = Self.goal(in: content) {
            if response.actionIdentifier != UNNotificationDismissActionIdentifier { model.requestedGoal = id }
            return
        }
        guard let key = Self.occurrence(in: content) else { return }
        switch response.actionIdentifier {
        case Self.doneAction:
            model.markDone(key)
            await sync()
        case Self.snoozeAction:
            let snoozed = PlannedReminder(
                kind: .snooze(key), fireDate: Date().addingTimeInterval(Self.snoozeSeconds), title: content.title
            )
            do {
                try await center.add(request(for: snoozed, state: model.state, clock: model.clock))
            } catch {
                errorMessage = error.localizedDescription
            }
            await sync()
        case UNNotificationDefaultActionIdentifier:
            model.requestedDay = key.day
        default:
            break
        }
    }

    /// Sends one goal alert soon, to try it without waiting for the evening.
    func sendTestAlert(for goal: Goal, after seconds: TimeInterval) async throws {
        let reminder = PlannedReminder(
            kind: .goal(goal.id), fireDate: Date().addingTimeInterval(seconds), title: goal.title
        )
        let request = self.request(for: reminder, state: model.state, clock: model.clock)
        try await center.add(UNNotificationRequest(
            identifier: "proof.goal", content: request.content, trigger: request.trigger
        ))
    }

    // MARK: Requests

    private func request(for reminder: PlannedReminder, state: PlannerState, clock: LocalClock) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.title = reminder.title
        var info: [String: Any] = ["fire": reminder.fireDate.timeIntervalSince1970]

        // Task times follow the wall clock, so 7:00 stays 7:00 after a flight. The rest are exact moments.
        var followsWallClock = false
        switch reminder.kind {
        case .task(let key):
            let task = state.tasks[key.taskID]
            let start = clock.timeText(task?.startMinute ?? 0)
            content.body = task?.leadMinutes == 0 ? "Starting now, \(start)" : "Starts at \(start)"
            content.categoryIdentifier = Self.taskCategory
            info["task"] = key.taskID.uuidString
            info["day"] = key.day.key
            followsWallClock = true
        case .snooze(let key):
            content.body = "Snoozed. Planned for \(clock.timeText(state.tasks[key.taskID]?.startMinute ?? 0))"
            content.categoryIdentifier = Self.taskCategory
            info["task"] = key.taskID.uuidString
            info["day"] = key.day.key
        case .goal(let id):
            content.title = "\(reminder.title) needs a decision"
            content.body = "It is behind pace. You left yourself a message for this moment."
            content.categoryIdentifier = Self.goalCategory
            info["goal"] = id.uuidString
        case .signatureEnding:
            content.title = "Re-sign Life-Maxxing by tomorrow"
            content.body = "Install it again over itself with Sideloadly. Do not delete the app."
        case .remindersRunningOut:
            content.title = "Open Life-Maxxing"
            content.body = "Your scheduled reminders are about to run out. Opening the app schedules more."
        case .backupDue:
            content.title = "Back up Life-Maxxing"
            content.body = "Export a new backup, so deleting the app cannot erase your goals and videos."
        }
        content.userInfo = info
        return UNNotificationRequest(
            identifier: reminder.identifier, content: content,
            trigger: trigger(at: reminder.fireDate, followsWallClock: followsWallClock)
        )
    }

    private func trigger(at date: Date, followsWallClock: Bool) -> UNNotificationTrigger {
        if followsWallClock, Calendar.current.identifier == .gregorian {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        }
        return UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
    }

    private static func isSame(_ old: UNNotificationRequest, _ new: UNNotificationRequest) -> Bool {
        old.content.title == new.content.title && old.content.body == new.content.body
            && old.content.userInfo["fire"] as? Double == new.content.userInfo["fire"] as? Double
    }

    private static func goal(in content: UNNotificationContent) -> Goal.ID? {
        (content.userInfo["goal"] as? String).flatMap(UUID.init(uuidString:))
    }

    private static func occurrence(in content: UNNotificationContent) -> OccurrenceKey? {
        guard let id = (content.userInfo["task"] as? String).flatMap(UUID.init(uuidString:)),
              let day = (content.userInfo["day"] as? String).flatMap(Day.init(key:)) else { return nil }
        return OccurrenceKey(taskID: id, day: day)
    }

    /// Snoozes live only in iOS. One whose task is gone or no longer falls on that day is dropped.
    private func snooze(from request: UNNotificationRequest, state: PlannerState) -> Snooze? {
        guard request.identifier.hasPrefix("snooze."),
              let key = Self.occurrence(in: request.content),
              let fire = request.content.userInfo["fire"] as? Double,
              let task = state.tasks[key.taskID],
              RecurrenceEngine.occurs(task.recurrence, on: key.day) else { return nil }
        return Snooze(occurrence: key, title: task.title, fireDate: Date(timeIntervalSince1970: fire))
    }
}

/// Receives taps on notifications, including when they start the app in the background.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    @MainActor var scheduler: ReminderScheduler?

    /// Shows reminders as banners even while the app is open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            await scheduler?.handle(response)
            completionHandler()
        }
    }
}
