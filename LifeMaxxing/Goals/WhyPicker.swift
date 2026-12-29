import PlannerCore
import SwiftUI

/// Form rows to record a "why" video or choose one from Photos.
struct WhyPicker: View {
    @Binding var clip: PendingMedia?

    @State private var isRecording = false
    @State private var problem: String?

    var body: some View {
        Section {
            if let clip {
                ClipPlayer(url: clip.url)
                    .frame(height: 360)
                    .listRowInsets(EdgeInsets())
            }
            Button(clip == nil ? "Record now" : "Record again", systemImage: "video") {
                problem = nil
                isRecording = true
            }
            LibraryPicker(title: "Choose a video", filter: .videos, onPick: replace, onError: { problem = $0 })
        } header: {
            Text("Why does this matter?")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Talk to the version of you who wants to quit. What changes if you do this? Recordings can be up to 90 seconds.")
                if let problem { Text(problem).foregroundStyle(.red) }
            }
        }
        .fullScreenCover(isPresented: $isRecording) {
            WhyRecorder { url in
                Task {
                    do {
                        replace(try await MediaStore.video(at: url))
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            }
        }
    }

    private func replace(_ new: PendingMedia) {
        problem = nil
        clip?.discard()
        clip = new
    }
}

/// Records a new why for an existing goal. The old ones stay in its history.
struct NewWhySheet: View {
    let goal: Goal

    @Environment(PlannerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var clip: PendingMedia?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                WhyPicker(clip: $clip)
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle("New why")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        clip?.discard()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(clip == nil)
                }
            }
        }
        .interactiveDismissDisabled(clip != nil)
    }

    private func save() {
        guard let clip, var latest = model.state.goals[goal.id] else { return }
        problem = model.saveGoal(message: "New why saved", adding: clip) { item in
            if let item { latest.addWhy(item) }
            return latest
        }
        if problem == nil { dismiss() }
    }
}
