import PlannerCore
import SwiftUI

/// A form to record a "why" video or choose one from Photos.
struct WhyForm: View {
    @Binding var clip: PendingMedia?
    let saveProblem: String?

    @State private var isRecording = false
    @State private var problem: String?

    var body: some View {
        Form {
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
                    if let problem = problem ?? saveProblem { Text(problem).foregroundStyle(.red) }
                }
            }
        }
        .camera(.why, isRequested: $isRecording, onPick: replace, onError: { problem = $0 })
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
    @State private var isAskingDiscard = false

    var body: some View {
        NavigationStack {
            WhyForm(clip: $clip, saveProblem: problem)
                .navigationTitle("New why")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            if clip == nil { dismiss() } else { isAskingDiscard = true }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save).disabled(clip == nil)
                    }
                }
        }
        .interactiveDismissDisabled(clip != nil)
        .alert("Discard this video?", isPresented: $isAskingDiscard) {
            Button("Discard", role: .destructive) {
                clip?.discard()
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        }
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
