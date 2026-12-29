import SwiftData
import SwiftUI
import UserNotifications

@main
struct LifeMaxxingApp: App {
    private static let notificationDelegate = NotificationDelegate()
    private let store: Result<ModelContainer, Error>

    init() {
        UNUserNotificationCenter.current().delegate = Self.notificationDelegate
        store = Result {
            try ModelContainer(
                for: Schema(versionedSchema: SchemaV1.self),
                migrationPlan: AppMigrationPlan.self
            )
        }
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                InstallProofView()
                    .modelContainer(container)
            case .failure(let error):
                // Never delete the store here: it may still be recoverable.
                ContentUnavailableView(
                    "Your data could not be opened",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Nothing was deleted. Do not remove the app.\n\n\(String(describing: error))")
                )
            }
        }
    }
}

/// Shows reminders as banners even while the app is open.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
