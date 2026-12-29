import PlannerStore
import SwiftData
import SwiftUI
import UserNotifications

@main
struct LifeMaxxingApp: App {
    private static let notificationDelegate = NotificationDelegate()

    private struct Loaded {
        let container: ModelContainer
        let model: PlannerModel
    }

    @State private var loaded: Result<Loaded, Error>

    init() {
        UNUserNotificationCenter.current().delegate = Self.notificationDelegate
        _loaded = State(initialValue: Result { try Self.load() })
    }

    var body: some Scene {
        WindowGroup {
            switch loaded {
            case .success(let loaded):
                RootView()
                    .environment(loaded.model)
                    .modelContainer(loaded.container)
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

    private static func load() throws -> Loaded {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-sampleData") {
            let container = try PlannerContainer.open(inMemory: true)
            return Loaded(container: container, model: try SampleData.model(container: container))
        }
        #endif
        let container = try PlannerContainer.open()
        return Loaded(container: container, model: try PlannerModel(repository: PlannerRepository(container: container)))
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            CalendarScreen()
                .tabItem { Label("Calendar", systemImage: "calendar") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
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
