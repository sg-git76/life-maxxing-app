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
        let scheduler: ReminderScheduler
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var loaded: Result<Loaded, Error>

    init() {
        UNUserNotificationCenter.current().delegate = Self.notificationDelegate
        let result = Result { try Self.load() }
        // Set before launch finishes, so a button on a notification works with the app closed.
        Self.notificationDelegate.scheduler = try? result.get().scheduler
        _loaded = State(initialValue: result)
    }

    var body: some Scene {
        WindowGroup {
            switch loaded {
            case .success(let loaded):
                RootView()
                    .environment(loaded.model)
                    .environment(loaded.scheduler)
                    .modelContainer(loaded.container)
                    .onChange(of: scenePhase, initial: true) { _, phase in
                        if phase == .active { loaded.model.refreshReminders() }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                        loaded.model.refreshReminders()
                    }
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
            let model = try SampleData.model(container: container)
            return Loaded(container: container, model: model, scheduler: ReminderScheduler(model: model))
        }
        #endif
        // Before the store is opened, because opening it may change its format.
        SafetyCopy.prepareForUpdate()
        let container = try PlannerContainer.open()
        let model = try PlannerModel(repository: PlannerRepository(container: container))
        SafetyCopy.updateSucceeded()
        let scheduler = ReminderScheduler(model: model)
        model.refreshReminders = { Task { await scheduler.sync() } }
        return Loaded(container: container, model: model, scheduler: scheduler)
    }
}

struct RootView: View {
    private enum Page {
        case calendar, goals, settings
    }

    @Environment(PlannerModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = Page.calendar

    var body: some View {
        TabView(selection: $tab) {
            CalendarScreen()
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(Page.calendar)
            GoalsScreen()
                .tabItem { Label("Goals", systemImage: "flag") }
                .tag(Page.goals)
                .badge(model.goalsNeedingDecision.count)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Page.settings)
        }
        .onChange(of: model.requestedDay, initial: true) { _, day in
            if day != nil { tab = .calendar }
        }
        .onChange(of: model.requestedGoal, initial: true) { _, goal in
            if goal != nil { tab = .goals }
        }
        .onChange(of: model.requestsBackup, initial: true) { _, requested in
            if requested { tab = .settings }
        }
        .task(id: scenePhase) {
            while !Task.isCancelled, scenePhase == .active {
                model.updateNow()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }
}
