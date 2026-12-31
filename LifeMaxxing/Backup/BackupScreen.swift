import PlannerCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct BackupScreen: View {
    private struct Work {
        let title: String
        /// Nil when the length is not known.
        var progress: Double?
    }

    @Environment(PlannerModel.self) private var model

    @State private var work: Work?
    @State private var export: FinishedExport?
    @State private var isSaving = false
    @State private var isPicking = false
    @State private var candidate: RestoreCandidate?
    @State private var lastBackup = BackupLog.lastBackup
    @State private var safetyCopy = SafetyCopy.info
    @State private var message: String?

    var body: some View {
        Form {
            exportSection
            importSection
            safetySection
        }
        .disabled(work != nil)
        .overlay { if let work { progressCard(work) } }
        .overlay(alignment: .bottom) { ToastView() }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        // Leaving would lose track of the work.
        .navigationBarBackButtonHidden(work != nil)
        .fileMover(isPresented: $isSaving, file: export?.url, onCompletion: saved, onCancellation: discardExport)
        // On a view of its own, because one view may only present one file window.
        .background {
            Color.clear.fileImporter(isPresented: $isPicking, allowedContentTypes: [.data], onCompletion: picked)
        }
        .sheet(item: $candidate, onDismiss: BackupWork.clear) { candidate in
            RestoreSheet(candidate: candidate) { restore(candidate) }
        }
        .alert("Backup", isPresented: isShowingMessage) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private var exportSection: some View {
        Section {
            LabeledContent("Last backup") {
                if let lastBackup {
                    Text(lastBackup, format: .dateTime.weekday().day().month().hour().minute())
                } else {
                    Text("Never")
                }
            }
            Button("Export backup", systemImage: "square.and.arrow.up", action: startExport)
        } footer: {
            Text("One file with your tasks, goals, history, photos and videos. Save it in iCloud Drive, so it is safe even if you delete the app or lose the phone. Anyone with the file can see what is in it.")
        }
    }

    private var importSection: some View {
        Section {
            Button("Import backup", systemImage: "square.and.arrow.down") { isPicking = true }
        } footer: {
            Text("You will see what is in the file before anything is replaced.")
        }
    }

    private var safetySection: some View {
        Section {
            if let safetyCopy {
                LabeledContent("Made") {
                    Text(safetyCopy.createdAt, format: .dateTime.weekday().day().month().hour().minute())
                }
                Button("Go back to this copy", systemImage: "clock.arrow.circlepath", action: openSafetyCopy)
            } else {
                Text("None yet. The next app update makes one.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Safety copy")
        } footer: {
            Text(safetyCopy?.reason == .restore
                ? "What you had before you last restored a backup. It is inside the app, so deleting the app deletes it."
                : "Made automatically before each app update. It is inside the app, so deleting the app deletes it.")
        }
    }

    private func progressCard(_ work: Work) -> some View {
        VStack(spacing: 12) {
            Text(work.title).font(.headline)
            if let progress = work.progress {
                ProgressView(value: progress)
            } else {
                ProgressView()
            }
            Text("Keep the app open.").font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: 280)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var isShowingMessage: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    // MARK: Export

    private func startExport() {
        run("Making the backup") { progress in
            export = try await BackupWork.export(
                model.state, at: Date(), day: model.clock.day(of: Date()), progress: progress
            )
            isSaving = true
        }
    }

    private func saved(_ result: Result<URL, Error>) {
        guard let export else { return }
        self.export = nil
        switch result {
        case .success:
            BackupLog.record(export.createdAt)
            lastBackup = BackupLog.lastBackup
            model.refreshReminders()
            var text = "Backup saved. If you chose iCloud Drive, give it time to upload before you delete anything."
            if export.missingCount > 0 {
                text += " \(count(export.missingCount, "photo or video", "photos or videos")) could not be included, because the app no longer has the file."
            }
            message = text
        case .failure(let error):
            message = "The backup was not saved. \(error.localizedDescription)"
        }
        BackupWork.clear()
    }

    private func discardExport() {
        export = nil
        BackupWork.clear()
    }

    // MARK: Restore

    private func picked(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            run("Checking the backup") { candidate = try await BackupWork.open(url, progress: $0) }
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    private func openSafetyCopy() {
        do {
            candidate = try SafetyCopy.open(in: BackupWork.freshFolder())
        } catch {
            message = "The safety copy could not be opened. \(error.localizedDescription)"
        }
    }

    /// Returns what went wrong, or nil.
    private func restore(_ candidate: RestoreCandidate) -> String? {
        do {
            try SafetyCopy.make(.restore)
        } catch {
            return "Nothing was changed, because a safety copy could not be made first. \(error.localizedDescription)"
        }
        safetyCopy = SafetyCopy.info
        if let failure = model.replaceEverything(with: candidate.state, mediaFolder: candidate.mediaFolder) {
            return failure
        }
        if candidate.isBackupFile {
            BackupLog.record(candidate.createdAt)
            lastBackup = BackupLog.lastBackup
            model.refreshReminders()
        }
        return nil
    }

    private func run(_ title: String, _ action: @escaping @MainActor (@escaping @Sendable (Double) -> Void) async throws -> Void) {
        work = Work(title: title)
        UIApplication.shared.isIdleTimerDisabled = true
        Task { @MainActor in
            defer {
                work = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                try await action { value in
                    Task { @MainActor in
                        work?.progress = value
                    }
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

private func count(_ number: Int, _ one: String, _ many: String) -> String {
    "\(number) \(number == 1 ? one : many)"
}

/// Shows what would change, then replaces everything.
private struct RestoreSheet: View {
    let candidate: RestoreCandidate
    /// Returns what went wrong, or nil.
    let onRestore: () -> String?

    @Environment(PlannerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Made") {
                        Text(candidate.createdAt, format: .dateTime.day().month().year().hour().minute())
                    }
                    row("Tasks", now: model.state.tasks.count, after: candidate.state.tasks.count)
                    row("Goals", now: model.state.goals.count, after: candidate.state.goals.count)
                    row("Photos and videos", now: model.state.media.count, after: candidate.state.media.count)
                } footer: {
                    if candidate.missingCount > 0 {
                        Text("\(count(candidate.missingCount, "photo or video is", "photos or videos are")) missing from this copy.")
                    }
                }
                Section {
                    Button("Replace everything", role: .destructive) {
                        error = onRestore()
                        if error == nil { dismiss() }
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                } footer: {
                    Text("Everything in the app now is replaced, not combined. A safety copy of it is made first, so you can go back.")
                }
            }
            .navigationTitle(candidate.isBackupFile ? "Restore this backup?" : "Go back to this copy?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func row(_ title: String, now: Int, after: Int) -> some View {
        LabeledContent(title) { Text("\(now) now, \(after) after") }
    }
}
