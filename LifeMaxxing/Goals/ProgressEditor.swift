import PlannerCore
import SwiftUI
import UIKit

struct ProgressEditor: View {
    let goal: Goal

    @Environment(PlannerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var total = ""
    @State private var note = ""
    @State private var proof: PendingMedia?
    @State private var problem: String?
    @State private var isUsingCamera = false
    @State private var isLoading = false
    @FocusState private var isTotalFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(goal.unit.isEmpty ? "New total" : "New total (\(goal.unit))") {
                        TextField(goal.currentValue.goalText, text: $total)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.semibold))
                            .focused($isTotalFocused)
                            .accessibilityLabel("New total")
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Last total: \(goal.amount(goal.currentValue)). Enter the whole total, not what you added.")
                        if let problem { Text(problem).foregroundStyle(.red) }
                    }
                }
                proofSection
                Section("Note") {
                    TextField("What did you do?", text: $note, axis: .vertical).lineLimit(3...8)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Log progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        proof?.discard()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(isLoading)
                }
            }
        }
        .interactiveDismissDisabled(!total.isEmpty || !note.isEmpty || proof != nil)
        .onAppear { isTotalFocused = true }
        .fullScreenCover(isPresented: $isUsingCamera) {
            ProofCamera { capture in
                isUsingCamera = false
                if let capture { use(capture) }
            }
            .ignoresSafeArea()
        }
    }

    private var proofSection: some View {
        Section("Proof") {
            if let proof {
                Group {
                    switch proof.kind {
                    case .photo: MediaThumbnail(url: proof.url, kind: .photo).accessibilityLabel("Chosen photo")
                    case .video: ClipPlayer(url: proof.url)
                    }
                }
                .frame(height: 240)
                .listRowInsets(EdgeInsets())
            }
            if ProofCamera.isAvailable {
                Button("Take a photo or video", systemImage: "camera") {
                    isTotalFocused = false
                    isUsingCamera = true
                }
            }
            LibraryPicker(
                title: "Choose from Photos", filter: .any(of: [.images, .videos]),
                onPick: replace, onError: { problem = $0 }
            )
            if isLoading { ProgressView() }
            if proof != nil {
                Button("Remove proof", role: .destructive) {
                    proof?.discard()
                    proof = nil
                }
            }
        }
    }

    private func use(_ capture: ProofCamera.Capture) {
        isLoading = true
        Task {
            do {
                switch capture {
                case .photo(let image):
                    guard let data = image.jpegData(compressionQuality: 0.95) else { throw MediaError.unreadable }
                    replace(try await MediaStore.photo(from: data))
                case .video(let url):
                    replace(try await MediaStore.video(at: url))
                }
            } catch {
                problem = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func replace(_ new: PendingMedia) {
        problem = nil
        proof?.discard()
        proof = new
    }

    private func save() {
        guard let value = Double(typed: total) else {
            problem = "Enter your new total."
            return
        }
        guard var latest = model.state.goals[goal.id] else { return }
        model.updateNow()
        let now = model.now
        // Work out the message first: the entry may finish the goal.
        var preview = latest
        preview.log(ProgressEntry(date: now, total: value))
        let message = preview.state == .achieved ? "Goal achieved. Well done." : "Progress saved"
        problem = model.saveGoal(message: message, adding: proof) { item in
            latest.log(ProgressEntry(
                date: now, total: value,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines), proof: item
            ))
            return latest
        }
        if problem == nil { dismiss() }
    }
}
