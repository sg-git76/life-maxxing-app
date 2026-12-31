import PlannerCore
import PlannerStore
import SwiftData
import SwiftUI
import UIKit

/// The install test from milestone 0 stays until the 7-day test is finished.
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlannerModel.self) private var model
    @Query(sort: \ProofNote.savedAt, order: .reverse) private var notes: [ProofNote]

    @State private var draft = ""
    @State private var pending: Set<String> = []
    @State private var message: String?

    private let expiry = SigningInfo.expirationDate()

    var body: some View {
        NavigationStack {
            Form {
                backupSection
                ReminderStatusSection()
                FocusGuideSection()
                noteSection
                reminderSection
                expirySection
                FallingBehindTestSection()
                detailsSection
            }
            .navigationTitle("Settings")
            .navigationDestination(isPresented: showingBackup) { BackupScreen() }
            .alert("Life-Maxxing", isPresented: showingMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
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

    private var noteSection: some View {
        Section {
            TextField("Write anything", text: $draft)
            Button("Save note", action: saveNote)
                .disabled(trimmedDraft.isEmpty)
            ForEach(notes) { note in
                VStack(alignment: .leading) {
                    Text(note.text)
                    Text(note.savedAt, format: .dateTime.day().month().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Install test 1: saved data")
        } footer: {
            Text("Save a note, then install this app again over itself. The note should still be here.")
        }
    }

    private var reminderSection: some View {
        Section {
            Button("Remind me in 1 minute") {
                schedule(
                    id: TestReminders.oneMinuteID,
                    title: "Reminders work",
                    body: "This arrived with no server and no paid account.",
                    at: .now.addingTimeInterval(60)
                )
            }
            if pending.contains(TestReminders.oneMinuteID) {
                Text("Scheduled. Close the app and lock your phone.")
            }
        } header: {
            Text("Install test 2: reminder")
        }
    }

    private var expirySection: some View {
        Section {
            if let expiry {
                LabeledContent("Signature ends") {
                    Text(expiry, format: .dateTime.weekday().day().month().hour().minute())
                }
                Button("Remind me 1 hour after it ends") {
                    schedule(
                        id: TestReminders.afterExpiryID,
                        title: "Reminders survive expiry",
                        body: "This arrived after the signature ended.",
                        at: expiry.addingTimeInterval(3600)
                    )
                }
                if pending.contains(TestReminders.afterExpiryID) {
                    Text("Scheduled. Leave automatic refresh off in Sideloadly for this test.")
                }
            } else {
                Text("No signature found in this build.")
            }
        } header: {
            Text("Install test 3: after 7 days")
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "Unknown")
            LabeledContent("Build", value: buildNumber)
            LabeledContent("iOS", value: UIDevice.current.systemVersion)
        }
        .textSelection(.enabled)
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var showingMessage: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    private func saveNote() {
        let note = ProofNote(text: trimmedDraft, savedAt: .now)
        context.insert(note)
        do {
            try context.save()
            draft = ""
        } catch {
            context.delete(note)
            message = "The note was not saved. \(error.localizedDescription)"
        }
    }

    private func schedule(id: String, title: String, body: String, at date: Date) {
        Task {
            do {
                try await TestReminders.schedule(id: id, title: title, body: body, at: date)
            } catch {
                message = error.localizedDescription
            }
            await refresh()
        }
    }

    private func refresh() async {
        pending = await TestReminders.pendingIDs()
    }
}

/// Lets you try the alert and the three choices without waiting days for a goal to slip.
private struct FallingBehindTestSection: View {
    @Environment(PlannerModel.self) private var model
    @Environment(ReminderScheduler.self) private var scheduler
    @State private var message: String?

    /// The newest goal with a video lends it to the test goal.
    private var source: Goal? {
        model.state.goals.values.filter { $0.why != nil }.max { $0.startDate < $1.startDate }
    }

    var body: some View {
        Section {
            Button("Add a test goal that is behind", action: addGoal).disabled(source == nil)
            if let message { Text(message) }
        } header: {
            Text("Test: falling behind")
        } footer: {
            Text(source == nil
                ? "Set a goal with a why video first. The test goal uses a copy of that video."
                : "Its alert arrives after 1 minute. Delete the test goal when you are done.")
        }
    }

    private func addGoal() {
        guard let why = source?.why else { return }
        model.updateNow()
        let day: TimeInterval = 86_400
        let start = model.now.addingTimeInterval(-18 * day)
        do {
            let copy = try MediaStore.duplicate(why, at: start)
            var goal = Goal(
                title: "Test: run 60 km", unit: "km", horizon: .month, startValue: 0, target: 60,
                startDate: start, deadline: start.addingTimeInterval(30 * day), why: copy
            )
            goal.log(ProgressEntry(date: start.addingTimeInterval(6 * day), total: 22, note: "Test entry"))
            guard model.saveGoal(goal, message: "Test goal added") else {
                MediaStore.delete([copy])
                message = model.errorMessage
                model.errorMessage = nil
                return
            }
            message = "Added to Goals. Lock your phone and wait for the alert."
            Task {
                do {
                    try await scheduler.sendTestAlert(for: goal, after: 60)
                } catch {
                    message = "The goal was added, but its alert was not scheduled. \(error.localizedDescription)"
                }
            }
        } catch {
            message = error.localizedDescription
        }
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
