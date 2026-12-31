import PlannerCore
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(PlannerModel.self) private var model

    private let expiry = SigningInfo.expirationDate()

    var body: some View {
        NavigationStack {
            Form {
                backupSection
                ReminderStatusSection()
                FocusGuideSection()
                detailsSection
            }
            .navigationTitle("Settings")
            .navigationDestination(isPresented: showingBackup) { BackupScreen() }
        }
    }

    private var backupSection: some View {
        Section("Your data") {
            Button { model.requestsBackup = true } label: {
                LabeledContent {
                    HStack(spacing: 6) {
                        if let last = BackupLog.lastBackup {
                            Text(last, format: .dateTime.day().month())
                        } else {
                            Text("Never")
                        }
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                    }
                } label: {
                    Text("Backup").foregroundStyle(Color.primary)
                }
            }
            NavigationLink("Storage") { StorageScreen() }
        }
    }

    private var showingBackup: Binding<Bool> {
        Binding(get: { model.requestsBackup }, set: { model.requestsBackup = $0 })
    }

    private var detailsSection: some View {
        Section {
            if let expiry {
                LabeledContent("Install again by") {
                    Text(expiry, format: .dateTime.weekday().day().month().hour().minute())
                }
            }
            LabeledContent("Build", value: buildNumber)
            NavigationLink("Tests") { TestsScreen() }
        } header: {
            Text("App")
        } footer: {
            if expiry != nil {
                Text("After that date the app will not open until you install it again over itself. Do not delete it.")
            }
        }
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
    }
}

private struct ReminderStatusSection: View {
    @Environment(ReminderScheduler.self) private var scheduler
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if scheduler.authorization == .denied {
                Text("Notifications are off, so no reminders will arrive.").foregroundStyle(.red)
                Button("Turn on notifications") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            } else if scheduler.authorization == .notDetermined {
                Text("Add a task with a reminder, and iOS will ask to allow notifications.")
            } else if let plan = scheduler.plan, scheduler.isAllowed {
                LabeledContent("Scheduled", value: "\(plan.reminders.count) of \(ReminderPlanner.maximumReminders)")
                LabeledContent("Covered until") {
                    Text(plan.coveredUntil, format: .dateTime.weekday().day().month())
                }
                if plan.waitingCount > 0 {
                    LabeledContent("Waiting for a slot", value: String(plan.waitingCount))
                }
                ForEach(plan.reminders.prefix(3), id: \.identifier) { reminder in
                    LabeledContent(title(reminder)) {
                        Text(reminder.fireDate, format: .dateTime.weekday().hour().minute())
                    }
                    .foregroundStyle(.secondary)
                }
            }
            if let error = scheduler.errorMessage {
                Text("Some reminders could not be scheduled. \(error)").foregroundStyle(.red)
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text("The soonest reminders are scheduled first. Opening the app schedules more.")
        }
    }

    private func title(_ reminder: PlannedReminder) -> String {
        switch reminder.kind {
        case .signatureEnding: return "Re-sign the app"
        case .remindersRunningOut: return "Open the app"
        case .backupDue: return "Back up the app"
        default: return reminder.title
        }
    }
}

private struct FocusGuideSection: View {
    var body: some View {
        Section {
            DisclosureGroup("Get reminders during a Focus") {
                Text("A Focus such as Sleep or Work silences this app unless you allow it. Do this once for each Focus you use:")
                Text("1. Open the iPhone\u{2019}s Settings, then Focus.")
                Text("2. Choose the Focus, then Apps.")
                Text("3. Allow notifications from Life-Maxxing.")
            }
        }
    }
}
